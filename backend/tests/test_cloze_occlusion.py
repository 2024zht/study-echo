import io
import re

from PIL import Image
import pytest

from app.services.cloze_service import auto_generate_cloze_text
from tests.conftest import register_and_auth

CLOZE_TOKEN_RE = re.compile(r"\{\{c1::([^{}]+?)\}\}")


def test_auto_generate_cloze_preserves_latex_and_wraps_key_phrases():
    stem = (
        r"设函数 $f(x) = \int_0^x e^{-t^2} dt$ 在区间 $[0, 1]$ 上连续，"
        r"由**微积分基本定理**可知其导数为 $f'(x) = e^{-x^2}$，"
        r"结合“牛顿-莱布尼茨公式”和《高等数学》核心结论：原函数存在定理，可求定积分。"
    )
    out = auto_generate_cloze_text(stem, subject="数学")

    # Every LaTeX formula must remain 100% intact.
    assert r"$f(x) = \int_0^x e^{-t^2} dt$" in out
    assert r"$[0, 1]$" in out
    assert r"$f'(x) = e^{-x^2}$" in out

    # Key phrases should become {{c1::...}} blanks (3-8 blanks).
    blanks = CLOZE_TOKEN_RE.findall(out)
    assert 3 <= len(blanks) <= 8, f"Expected 3..8 blanks, got {len(blanks)}: {out}"
    assert "微积分基本定理" in blanks
    assert "牛顿-莱布尼茨公式" in blanks
    assert "高等数学" in blanks
    # Ensure no cloze blank contains a raw $ symbol.
    assert all("$" not in b for b in blanks)


def test_auto_generate_cloze_chinese_politics_colon_and_years():
    stem = (
        "改革开放以来，我们党深刻把握：世情/国情/党情的深刻变化，"
        "1978年《实践是检验真理的唯一标准》奠定了**实事求是**的思想路线。"
    )
    out = auto_generate_cloze_text(stem, subject="毛概")
    blanks = CLOZE_TOKEN_RE.findall(out)
    assert 3 <= len(blanks) <= 8, f"Expected 3..8 blanks, got {len(blanks)}: {out}"
    assert "实事求是" in blanks
    assert {"世情", "国情", "党情"}.issubset(set(blanks))
    assert "1978年" in blanks
    assert not any(b.startswith("的") for b in blanks)

    # Re-running on already-clozed text never nests {{c1::...}} and remains deterministic.
    out_again = auto_generate_cloze_text(out, subject="毛概")
    assert "{{c1::{{c1::" not in out_again
    assert 3 <= len(CLOZE_TOKEN_RE.findall(out_again)) <= 8
    assert auto_generate_cloze_text(stem, subject="毛概") == out


def test_auto_generate_cloze_english_and_cs_terms():
    stem = (
        "TCP uses three-way handshake for connection establishment, "
        "applies **sliding window** for flow control, and tracks congestion via "
        "SlowStart, CongestionAvoidance, and FastRecovery with $O(n \\log n)$ complexity."
    )
    out = auto_generate_cloze_text(stem, subject="408")
    assert r"$O(n \log n)$" in out
    blanks = CLOZE_TOKEN_RE.findall(out)
    assert 3 <= len(blanks) <= 8, f"Expected 3..8 blanks, got {len(blanks)}: {out}"
    assert "sliding window" in blanks
    assert "TCP" in blanks


def test_auto_generate_cloze_keeps_headings_and_colon_cues_blanks_right_side():
    stem = (
        "**一、持之以恒推进全面从严治党**\n\n"
        "**1. 新问题（由外及内）**\n"
        "*   **世情**：维护国家主权、安全、发展利益的任务变得更加艰巨\n"
        "*   **国情**：推动改革发展，维护社会和谐稳定\n"
        "*   **党情**：党保持先进性、纯洁性的任务变得更加艰巨\n\n"
        "**2. 新挑战（由事及人）**\n"
        "*   **内容**：对党的执政能力、领导水平、队伍素质、拒腐防变带来新挑战\n"
        "*   **本质**：执政质变\n\n"
        "**3. 新要求（由内到外）**\n"
        "*   ① 是保持党的先进性和纯洁性，巩固党的执政地位的必然要求"
    )
    out = auto_generate_cloze_text(stem, subject="毛概")
    blanks = CLOZE_TOKEN_RE.findall(out)
    # Headings and colon-left cue labels must remain VISIBLE (not blanked)!
    assert "世情" not in blanks
    assert "国情" not in blanks
    assert "党情" not in blanks
    assert "本质" not in blanks
    assert "**1. 新问题（由外及内）**" in out
    assert "**世情**：" in out
    # Colon-right memorization answers MUST be blanked!
    assert "执政质变" in blanks
    assert any("维护国家主权" in b for b in blanks)
    assert any("推动改革发展" in b for b in blanks)


@pytest.mark.asyncio
async def test_cloze_endpoints_auto_manual_and_image_occlusion(client):
    auth = await register_and_auth(client, email="cloze_user@example.com")
    headers = auth["headers"]

    # Create a study item with LaTeX and key terms.
    create_resp = await client.post(
        "/api/v1/items",
        json={
            "item_type": "knowledge_card",
            "title": "实事求是与微积分",
            "stem": (
                r"核心路线：**实事求是**，要求立足“世情、国情、党情”，"
                r"同时记住欧拉公式 $e^{i\pi} + 1 = 0$ 与《实践论》结论。"
            ),
            "subject": "毛概",
        },
        headers=headers,
    )
    assert create_resp.status_code == 201, create_resp.text
    item_id = create_resp.json()["id"]

    # 1. Initial GET returns defaults with has_source_image=False.
    get_resp = await client.get(f"/api/v1/cloze/{item_id}", headers=headers)
    assert get_resp.status_code == 200, get_resp.text
    data = get_resp.json()
    assert data["study_item_id"] == item_id
    assert data["cloze_text"] is None
    assert data["occlusion_rects"] == []
    assert data["has_source_image"] is False

    # 2. POST auto-generate generates & persists {{c1::...}} without breaking LaTeX.
    gen_resp = await client.post(
        f"/api/v1/cloze/{item_id}/auto-generate", headers=headers
    )
    assert gen_resp.status_code == 200, gen_resp.text
    gen_data = gen_resp.json()
    assert gen_data["cloze_text"] is not None
    assert r"$e^{i\pi} + 1 = 0$" in gen_data["cloze_text"]
    gen_blanks = CLOZE_TOKEN_RE.findall(gen_data["cloze_text"])
    assert 3 <= len(gen_blanks) <= 8
    assert "实事求是" in gen_blanks

    # 3. PUT manual cloze_text updates and persists.
    manual_text = "党的思想路线是{{c1::实事求是}}，公式为 $e^{i\\pi} + 1 = 0$。"
    put_text_resp = await client.put(
        f"/api/v1/cloze/{item_id}",
        json={"cloze_text": manual_text},
        headers=headers,
    )
    assert put_text_resp.status_code == 200, put_text_resp.text
    assert put_text_resp.json()["cloze_text"] == manual_text

    # 4. PUT occlusion_rects validates 0..1 bounds and preserves cloze_text!
    rects = [
        {"id": "r1", "x": 0.1, "y": 0.2, "w": 0.3, "h": 0.15, "label": "左节点"},
        {"id": "r2", "x": 0.55, "y": 0.4, "w": 0.25, "h": 0.2},
    ]
    put_rect_resp = await client.put(
        f"/api/v1/cloze/{item_id}",
        json={"occlusion_rects": rects},
        headers=headers,
    )
    assert put_rect_resp.status_code == 200, put_rect_resp.text
    saved = put_rect_resp.json()
    assert saved["cloze_text"] == manual_text
    assert len(saved["occlusion_rects"]) == 2
    assert saved["occlusion_rects"][0]["id"] == "r1"
    assert saved["occlusion_rects"][0]["label"] == "左节点"
    assert saved["occlusion_rects"][1]["x"] == pytest.approx(0.55)

    # Verify persistence via GET.
    get_after = await client.get(f"/api/v1/cloze/{item_id}", headers=headers)
    assert get_after.status_code == 200
    assert get_after.json()["cloze_text"] == manual_text
    assert len(get_after.json()["occlusion_rects"]) == 2

    # 5. Reject invalid normalized coordinates (x + w > 1.0, negative x, zero w).
    for bad_rect in (
        {"id": "bad1", "x": 0.8, "y": 0.1, "w": 0.3, "h": 0.2},
        {"id": "bad2", "x": -0.05, "y": 0.1, "w": 0.2, "h": 0.2},
        {"id": "bad3", "x": 0.1, "y": 0.1, "w": 0.0, "h": 0.2},
    ):
        bad_resp = await client.put(
            f"/api/v1/cloze/{item_id}",
            json={"occlusion_rects": [bad_rect]},
            headers=headers,
        )
        assert bad_resp.status_code == 422, f"Expected 422 for {bad_rect}, got {bad_resp.status_code}"

    # 6. Clearing rects with empty list persists [] without wiping cloze_text.
    clear_resp = await client.put(
        f"/api/v1/cloze/{item_id}",
        json={"occlusion_rects": []},
        headers=headers,
    )
    assert clear_resp.status_code == 200
    assert clear_resp.json()["occlusion_rects"] == []
    assert clear_resp.json()["cloze_text"] == manual_text

    # 7. User isolation: another user gets 404.
    other = await register_and_auth(client, email="other_cloze@example.com")
    other_resp = await client.get(f"/api/v1/cloze/{item_id}", headers=other["headers"])
    assert other_resp.status_code == 404


@pytest.mark.asyncio
async def test_cloze_reports_has_source_image_for_uploaded_photo_item(client):
    auth = await register_and_auth(client, email="img_cloze@example.com")
    headers = auth["headers"]

    buf = io.BytesIO()
    Image.new("RGB", (120, 80), color=(245, 240, 230)).save(buf, format="JPEG")
    buf.seek(0)

    up_resp = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("diagram.jpg", buf.getvalue(), "image/jpeg")},
        headers=headers,
    )
    assert up_resp.status_code in (200, 201), up_resp.text
    asset_id = up_resp.json()["asset"]["id"]

    ocr_resp = await client.post(
        f"/api/v1/assets/{asset_id}/ocr/retry",
        headers=headers,
    )
    assert ocr_resp.status_code == 200, ocr_resp.text
    items = ocr_resp.json()["items"]
    assert len(items) >= 1
    item_id = items[0]["id"]

    cloze_resp = await client.get(f"/api/v1/cloze/{item_id}", headers=headers)
    assert cloze_resp.status_code == 200, cloze_resp.text
    assert cloze_resp.json()["has_source_image"] is True
