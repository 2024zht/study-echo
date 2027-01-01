from pathlib import Path

import fitz
import pytest
from httpx import AsyncClient

from tests.conftest import register_and_auth


def _build_dual_col_pdf_bytes() -> bytes:
    doc = fitz.open()
    p1 = doc.new_page(width=595, height=842)
    p1.insert_textbox(fitz.Rect(40, 18, 555, 50), "Header Title Ignore", fontsize=10)
    p1.insert_textbox(
        fitz.Rect(40, 100, 275, 420),
        "LEFT_COL_MARKER: Practice is the sole criterion for testing truth. "
        "Objective social practice verifies human knowledge.",
        fontsize=11,
    )
    p1.insert_textbox(
        fitz.Rect(315, 100, 555, 420),
        "RIGHT_COL_UNSELECTED_MARKER: Urban and rural modernization requires coordinated planning.",
        fontsize=11,
    )
    p1.insert_textbox(fitz.Rect(40, 795, 555, 825), "Footer Notice Ignore", fontsize=9)

    p2 = doc.new_page(width=595, height=842)
    p2.insert_textbox(
        fitz.Rect(40, 120, 480, 190),
        "Truth is the faithful reflection of objective laws.",
        fontsize=12,
    )
    data = doc.tobytes()
    doc.close()
    return data


@pytest.mark.asyncio
async def test_a09_dual_column_hit_test_and_no_full_page_fallback(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    pdf_bytes = _build_dual_col_pdf_bytes()
    imp = await client.post(
        "/api/v1/textbooks/import",
        files={"file": ("maogai.pdf", pdf_bytes, "application/pdf")},
        data={"title": "毛概教材样张", "subject": "毛概"},
        headers=h,
    )
    assert imp.status_code == 201, imp.text
    tb_id = imp.json()["id"]
    assert imp.json()["page_count"] == 2

    # Select ONLY left column (including top header region vertically to test auto-exclude)
    hit = await client.post(
        f"/api/v1/textbooks/{tb_id}/hit-test",
        json={"page_index": 0, "norm_rect": [0.05, 0.0, 0.46, 0.6]},
        headers=h,
    )
    assert hit.status_code == 200
    body = hit.json()
    assert body["empty_hit"] is False
    assert "LEFT_COL_MARKER" in body["extracted_text"]
    assert "RIGHT_COL_UNSELECTED_MARKER" not in body["extracted_text"]
    assert "Header Title Ignore" not in body["extracted_text"]

    # Empty whitespace hit must NEVER fall back to full page
    empty = await client.post(
        f"/api/v1/textbooks/{tb_id}/hit-test",
        json={"page_index": 0, "norm_rect": [0.47, 0.65, 0.52, 0.72]},
        headers=h,
    )
    assert empty.json()["empty_hit"] is True
    assert empty.json()["extracted_text"] == ""


@pytest.mark.asyncio
async def test_a10_short_definition_honest_shortfall_and_source_lifecycle(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    pdf_bytes = _build_dual_col_pdf_bytes()
    tb_id = (
        await client.post(
            "/api/v1/textbooks/import",
            files={"file": ("maogai.pdf", pdf_bytes, "application/pdf")},
            data={"title": "毛概教材"},
            headers=h,
        )
    ).json()["id"]

    # Create short definition annotation on page 2
    ann = (
        await client.post(
            f"/api/v1/textbooks/{tb_id}/annotations",
            json={
                "page_index": 1,
                "kind": "lasso",
                "norm_rects": [[0.06, 0.14, 0.80, 0.22]],
                "extracted_text": "Truth is the faithful reflection of objective laws.",
            },
            headers=h,
        )
    ).json()

    # Request 10 questions from a 1-sentence definition -> must honestly generate fewer
    gen = await client.post(
        f"/api/v1/textbooks/{tb_id}/generate-questions",
        json={
            "annotation_ids": [ann["id"]],
            "question_types": ["single", "judge", "short_answer"],
            "requested_count": 10,
            "difficulty": "medium",
        },
        headers=h,
    )
    assert gen.status_code == 200
    g_body = gen.json()
    assert g_body["generated_count"] < 10
    assert g_body["shortfall_reason"] is not None
    q0 = g_body["questions"][0]
    assert q0["source_anchor"]["page_index"] == 1
    assert q0["source_anchor"]["annotation_id"] == ann["id"]

    # Editing annotation flags linked questions as source_modified
    upd = await client.patch(
        f"/api/v1/textbooks/annotations/{ann['id']}",
        json={"extracted_text": "Updated truth definition with new wording."},
        headers=h,
    )
    assert upd.json()["flagged_question_count"] >= 1
    refreshed_q = (await client.get(f"/api/v1/items/{q0['id']}", headers=h)).json()
    assert refreshed_q["source_status"] == "source_modified"

    # Delete impact preview & delete keeping derived questions
    impact = (await client.get(f"/api/v1/textbooks/{tb_id}/delete-impact", headers=h)).json()
    assert impact["linked_question_count"] >= 1
    del_res = await client.delete(f"/api/v1/textbooks/{tb_id}?keep_derived=true", headers=h)
    assert del_res.status_code == 200
    after_del = (await client.get(f"/api/v1/items/{q0['id']}", headers=h)).json()
    assert after_del["source_status"] == "source_deleted"


@pytest.mark.asyncio
async def test_corrupt_pdf_rejected_clearly(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]
    resp = await client.post(
        "/api/v1/textbooks/import",
        files={"file": ("broken.pdf", b"not-a-pdf-at-all", "application/pdf")},
        headers=h,
    )
    assert resp.status_code == 400
    assert "损坏" in resp.json()["detail"] or "格式" in resp.json()["detail"]


@pytest.mark.asyncio
async def test_char_level_single_sentence_hit_test_inside_paragraph(client: AsyncClient):
    """Verify highlighting just ONE line inside a multi-line paragraph extracts ONLY that line."""
    auth = await register_and_auth(client)
    h = auth["headers"]

    doc = fitz.open()
    page = doc.new_page(width=595, height=842)
    page.insert_text((60, 180), "SENTENCE_ONE_ONLY_THIS_LINE", fontsize=12)
    page.insert_text((60, 210), "SENTENCE_TWO_MUST_NOT_APPEAR", fontsize=12)
    pdf_bytes = doc.tobytes()
    doc.close()

    tb_id = (
        await client.post(
            "/api/v1/textbooks/import",
            files={"file": ("lines.pdf", pdf_bytes, "application/pdf")},
            headers=h,
        )
    ).json()["id"]

    hit = await client.post(
        f"/api/v1/textbooks/{tb_id}/hit-test",
        json={"page_index": 0, "norm_rect": [0.08, 0.195, 0.70, 0.224]},
        headers=h,
    )
    assert hit.status_code == 200
    txt = hit.json()["extracted_text"]
    assert "SENTENCE_ONE_ONLY_THIS_LINE" in txt
    assert "SENTENCE_TWO_MUST_NOT_APPEAR" not in txt

