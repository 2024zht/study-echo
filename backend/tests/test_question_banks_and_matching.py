import io
import json
import zipfile

import pymupdf as fitz
import pytest

from tests.conftest import register_and_auth


def _build_simple_pdf() -> bytes:
    doc = fitz.open()
    page = doc.new_page(width=595, height=842)
    page.insert_text(
        (50, 180),
        "1938年毛泽东在党的六届六中全会上作《论新阶段》报告，首次提出马克思主义的中国化。",
        fontsize=12,
        fontname="china-s",
    )
    data = doc.tobytes()
    doc.close()
    return data


@pytest.mark.asyncio
async def test_question_bank_import_zip_and_hybrid_match(client):
    auth = await register_and_auth(client, "bank@example.com", grant_cloud_consent=False)
    headers = auth["headers"]

    # 1. Build a ZIP matching xinghuo-maogai-exam-studio schema
    sample_bank = [
        {
            "id": "intro-s01",
            "chapter": "intro",
            "type": "single",
            "stem": "1938年，毛泽东在党的六届六中全会上作了题为（ ）的政治报告，第一次明确提出“马克思主义的中国化”这一命题。",
            "options": ["《论新阶段》", "《新民主主义论》", "《改造我们的学习》", "《反对本本主义》"],
            "answer": [0],
            "explanation": "1938年党的六届六中全会上，毛泽东作《论新阶段》政治报告。",
            "source": "导论 · 命题提出",
            "tag": "马克思主义中国化",
        },
        {
            "id": "m1-m01",
            "chapter": "m1",
            "type": "multi",
            "stem": "毛泽东思想活的灵魂包括（ ）。",
            "options": ["实事求是", "群众路线", "独立自主", "照搬本本"],
            "answer": [0, 1, 2],
            "explanation": "活的灵魂是实事求是、群众路线、独立自主。",
            "source": "第一章 · 活的灵魂",
            "tag": "活的灵魂",
        },
        {
            "id": "ch6-s99",
            "chapter": "ch6",
            "type": "single",
            "stem": "社会主义初级阶段基本经济制度的核心是（ ）。",
            "options": ["公有制为主体", "纯市场经济", "完全私有化", "计划经济"],
            "answer": [0],
            "explanation": "公有制为主体、多种所有制经济共同发展。",
            "source": "第六章",
            "tag": "基本经济制度",
        },
    ]
    zbuf = io.BytesIO()
    with zipfile.ZipFile(zbuf, "w") as zf:
        zf.writestr("01-intro.json", json.dumps(sample_bank, ensure_ascii=False).encode("utf-8"))

    imp = await client.post(
        "/api/v1/question-banks/import",
        headers=headers,
        files={"file": ("maogai_bank.zip", zbuf.getvalue(), "application/zip")},
        data={"name": "毛概全量题库", "subject": "毛概"},
    )
    assert imp.status_code == 201, imp.text
    assert imp.json()["imported_count"] == 3

    banks_res = await client.get("/api/v1/question-banks", headers=headers)
    assert banks_res.status_code == 200
    assert banks_res.json()["total_questions"] == 3

    # 2. Import PDF, run hit-test, verify matched_rects returned
    tb_res = await client.post(
        "/api/v1/textbooks/import",
        headers=headers,
        files={"file": ("maogai.pdf", _build_simple_pdf(), "application/pdf")},
        data={"title": "毛概教材", "subject": "毛概"},
    )
    assert tb_res.status_code == 201
    tb_id = tb_res.json()["id"]

    ht = await client.post(
        f"/api/v1/textbooks/{tb_id}/hit-test",
        headers=headers,
        json={"page_index": 0, "norm_rect": [0.05, 0.16, 0.95, 0.28]},
    )
    assert ht.status_code == 200
    ht_body = ht.json()
    assert ht_body["empty_hit"] is False
    assert len(ht_body["matched_rects"]) >= 1

    ann = await client.post(
        f"/api/v1/textbooks/{tb_id}/annotations",
        headers=headers,
        json={
            "page_index": 0,
            "kind": "highlight",
            "norm_rects": ht_body["matched_rects"],
            "extracted_text": "1938年毛泽东在党的六届六中全会上作《论新阶段》报告，首次提出马克思主义的中国化。",
        },
    )
    assert ann.status_code == 201
    ann_id = ann.json()["id"]

    # 3. Pure `bank` mode works WITHOUT cloud AI consent and retrieves intro-s01 first!
    bank_gen = await client.post(
        f"/api/v1/textbooks/{tb_id}/generate-questions",
        headers=headers,
        json={
            "annotation_ids": [ann_id],
            "question_types": ["single", "multi"],
            "requested_count": 2,
            "source_mode": "bank",
        },
    )
    assert bank_gen.status_code == 200, bank_gen.text
    bbody = bank_gen.json()
    assert bbody["bank_matched_count"] >= 1
    assert bbody["ai_generated_count"] == 0
    assert "六届六中全会" in bbody["questions"][0]["stem"]
    assert bbody["questions"][0]["confirmed_answer"] == "A"
    assert bbody["questions"][0]["source_anchor"]["origin"] == "bank"

    # 4. Hybrid mode (with consent) combines bank hits + AI generated fill
    await client.post("/api/v1/privacy/consent", headers=headers, json={"cloud_ai_consent": True})
    hyb = await client.post(
        f"/api/v1/textbooks/{tb_id}/generate-questions",
        headers=headers,
        json={
            "annotation_ids": [ann_id],
            "question_types": ["single", "multi", "judge"],
            "requested_count": 4,
            "source_mode": "hybrid",
        },
    )
    assert hyb.status_code == 200, hyb.text
    hbody = hyb.json()
    assert hbody["bank_matched_count"] >= 1
    assert hbody["ai_generated_count"] >= 1

    # 5. Answering a multi-choice bank question wrongly MUST create a MistakeEntry!
    multi_items = [q for q in hbody["questions"] if q["question_type"] == "multi" and q.get("confirmed_answer")]
    if not multi_items:
        # Match multi explicitly
        m_gen = await client.post(
            f"/api/v1/textbooks/{tb_id}/generate-questions",
            headers=headers,
            json={
                "annotation_ids": [ann_id],
                "question_types": ["multi"],
                "requested_count": 2,
                "source_mode": "bank",
            },
        )
        multi_items = m_gen.json()["questions"]
    if multi_items:
        mq = multi_items[0]
        att = await client.post(
            "/api/v1/mistakes/attempts",
            headers=headers,
            json={"study_item_id": mq["id"], "user_answer": "A", "source_origin": "textbook_quiz"},
        )
        assert att.status_code == 201, att.text
        assert att.json()["attempt"]["is_correct"] is False
        mlist = await client.get("/api/v1/mistakes", headers=headers)
        assert any(m["study_item_id"] == mq["id"] for m in mlist.json()["mistakes"])

    # 6. Verify persisted annotations + per-highlight historical questions + soft delete!
    anns_after = await client.get(f"/api/v1/textbooks/{tb_id}/annotations", headers=headers)
    assert anns_after.status_code == 200
    ann_rows = anns_after.json()["annotations"]
    assert len(ann_rows) == 1
    assert ann_rows[0]["question_count"] >= 1

    hist_all = await client.get(f"/api/v1/textbooks/{tb_id}/questions", headers=headers)
    assert hist_all.status_code == 200
    assert hist_all.json()["count"] >= 1

    hist_one = await client.get(
        f"/api/v1/textbooks/{tb_id}/questions",
        headers=headers,
        params={"annotation_id": ann_id},
    )
    assert hist_one.status_code == 200
    assert hist_one.json()["count"] >= 1

    del_res = await client.delete(f"/api/v1/textbooks/annotations/{ann_id}", headers=headers)
    assert del_res.status_code == 200
    anns_empty = await client.get(f"/api/v1/textbooks/{tb_id}/annotations", headers=headers)
    assert len(anns_empty.json()["annotations"]) == 0
