import pytest

from app.providers.openai_compat import (
    _parse_json_loose,
    _strip_duplicate_options_from_stem,
    normalize_latex_text,
)
from tests.conftest import register_and_auth


def test_normalize_latex_and_strip_duplicate_options():
    raw = r"若 $P\{X>D(X)\}$ 则 $\\(\\lambda = \\frac{1}{3}$ 且 $f(x,y)$ 在 $(0,0)$ 处连续，矩阵 $\begin{pmatrix} 1 & 0 \\ p & 1-p \end{pmatrix}$"
    cleaned = normalize_latex_text(raw)
    assert r"\lambda" in cleaned
    assert r"\\lambda" not in cleaned
    assert r"\frac{1}{3}" in cleaned
    assert r"\\frac" not in cleaned
    assert r"$f(x,y)$" in cleaned
    assert r"$(0,0)$" in cleaned
    assert r"1 & 0 \\ p & 1-p" in cleaned  # matrix row break preserved!

    # Rescue unescaped JSON control chars (\begin, \text, \frac, \notin, \right)
    raw_bad_json = '{"stem": "设总体 $X$ 服从 $\\begin{pmatrix} 1 & 0 \\\\ p & 1-p \\end{pmatrix}$ 且 $p \\notin (0,1)$, $P(\\overline{A})$ = \\frac{1}{4}"}'
    parsed = _parse_json_loose(raw_bad_json)
    fixed = normalize_latex_text(parsed["stem"])
    assert r"\begin{pmatrix}" in fixed
    assert r"\notin" in fixed
    assert r"\overline{A}" in fixed
    assert r"\frac{1}{4}" in fixed

    # Rescue legacy mangled `extoverlineA` & `\_\_\_\_`
    mangled = "则 $P(\textoverlineA\textoverlineB\textoverlineC)$ 最小值为\\_\\_\\_\\_."
    repaired = normalize_latex_text(mangled)
    assert r"\overline{A}" in repaired
    assert r"\overline{B}" in repaired
    assert "____" in repaired
    assert r"\_" not in repaired

    stem_with_dup = "计算结果是：\nA. 1\nB. 2\nC. 3\nD. 4"
    stripped = _strip_duplicate_options_from_stem(
        stem_with_dup, ["A. 1", "B. 2", "C. 3", "D. 4"]
    )
    assert stripped == "计算结果是："


@pytest.mark.asyncio
async def test_ai_edit_formula_preview_and_apply(client):
    auth = await register_and_auth(client, "formula@example.com")
    headers = auth["headers"]

    create_res = await client.post(
        "/api/v1/items",
        json={
            "item_type": "question",
            "title": "定积分公式测试",
            "stem": r"计算定积分 $\int_0^1 x^2 dx$ 的值。",
            "options": [r"A. $\frac{1}{2}$", r"B. $\frac{1}{3}$"],
            "question_type": "single",
            "subject": "高等数学",
        },
        headers=headers,
    )
    assert create_res.status_code == 201, create_res.text
    item_id = create_res.json()["id"]

    # 1. Preview mode (apply=False) does not mutate DB
    prev_res = await client.post(
        f"/api/v1/items/{item_id}/ai-edit-formula",
        json={
            "field": "stem",
            "target_formula": r"$\int_0^1 x^2 dx$",
            "instruction": r"把被积函数改成 \int_0^1 x^3 dx",
            "apply": False,
        },
        headers=headers,
    )
    assert prev_res.status_code == 200, prev_res.text
    prev_body = prev_res.json()
    assert prev_body["applied"] is False
    assert r"\int_0^1 x^3 dx" in prev_body["revised_text"]
    assert "计算定积分" in prev_body["revised_text"]

    # DB still has old stem
    get_res = await client.get(f"/api/v1/items/{item_id}", headers=headers)
    assert r"x^2" in get_res.json()["stem"]

    # 2. Apply mode (apply=True) on option index 0 persists and bumps version
    apply_res = await client.post(
        f"/api/v1/items/{item_id}/ai-edit-formula",
        json={
            "field": "options",
            "option_index": 0,
            "target_formula": r"$\frac{1}{2}$",
            "instruction": r"改成 \frac{1}{4}",
            "apply": True,
        },
        headers=headers,
    )
    assert apply_res.status_code == 200, apply_res.text
    apply_body = apply_res.json()
    assert apply_body["applied"] is True
    assert r"\frac{1}{4}" in apply_body["item"]["options"][0]
    assert apply_body["item"]["content_version"] >= 2


@pytest.mark.asyncio
async def test_ocr_custom_prompt_and_ai_tags_user_calibration(client):
    auth = await register_and_auth(client, "prompt_tags@example.com")
    headers = auth["headers"]

    up = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("exam.jpg", b"fake-jpeg-bytes-for-custom-prompt", "image/jpeg")},
        headers=headers,
    )
    assert up.status_code == 200, up.text
    asset_id = up.json()["asset"]["id"]

    # OCR with custom prompt selecting only Q2
    ocr = await client.post(
        f"/api/v1/assets/{asset_id}/ocr/retry",
        json={"custom_prompt": "只识别第2题"},
        headers=headers,
    )
    assert ocr.status_code == 200, ocr.text
    items = ocr.json()["items"]
    assert len(items) == 1
    assert "第2题" in (items[0]["title"] or "")
    assert items[0]["subject"] == "马原"
    assert len(items[0]["tags"]) >= 1

    # User calibrates subject & tags manually
    patch = await client.patch(
        f"/api/v1/items/{items[0]['id']}",
        json={
            "subject": "高等数学",
            "tags": ["函数极限", "等价无穷小"],
            "review_state": "ready",
        },
        headers=headers,
    )
    assert patch.status_code == 200, patch.text
    body = patch.json()
    assert body["subject"] == "高等数学"
    assert body["tags"] == ["函数极限", "等价无穷小"]
    assert body["review_state"] == "ready"

    # Delete item removes it from list & detail
    del_res = await client.delete(f"/api/v1/items/{items[0]['id']}", headers=headers)
    assert del_res.status_code == 200, del_res.text
    assert del_res.json()["deleted"] is True
    after_get = await client.get(f"/api/v1/items/{items[0]['id']}", headers=headers)
    assert after_get.status_code == 404


@pytest.mark.asyncio
async def test_item_crop_image_and_batch_delete(client):
    import io
    from PIL import Image

    auth = await register_and_auth(client, "crop_batch@example.com")
    headers = auth["headers"]

    # Create a real 400x600 JPEG so Pillow cropping runs end-to-end
    buf = io.BytesIO()
    Image.new("RGB", (400, 600), color=(245, 245, 240)).save(buf, format="JPEG")
    img_bytes = buf.getvalue()

    up = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("sheet.jpg", img_bytes, "image/jpeg")},
        headers=headers,
    )
    assert up.status_code == 200, up.text
    asset_id = up.json()["asset"]["id"]

    # Run mock OCR -> returns 2 items with crop_rect [0.04, 0.05, 0.96, 0.48] and [0.04, 0.51, 0.96, 0.94]
    ocr = await client.post(f"/api/v1/assets/{asset_id}/ocr/retry", headers=headers)
    assert ocr.status_code == 200, ocr.text
    items = ocr.json()["items"]
    assert len(items) == 2

    # Cropped image should be strictly shorter than full 600px height!
    crop_res = await client.get(f"/api/v1/items/{items[0]['id']}/crop-image", headers=headers)
    assert crop_res.status_code == 200
    assert crop_res.headers["content-type"].startswith("image/jpeg")
    with Image.open(io.BytesIO(crop_res.content)) as cropped:
        assert cropped.size[1] < 400

    # Full image returns original 600px height
    full_res = await client.get(
        f"/api/v1/items/{items[0]['id']}/crop-image?full=true", headers=headers
    )
    assert full_res.status_code == 200
    with Image.open(io.BytesIO(full_res.content)) as full_im:
        assert full_im.size == (400, 600)

    # Batch delete both items at once
    bd = await client.post(
        "/api/v1/items/batch-delete",
        json={"item_ids": [items[0]["id"], items[1]["id"]]},
        headers=headers,
    )
    assert bd.status_code == 200, bd.text
    assert bd.json()["deleted_count"] == 2
    list_after = await client.get("/api/v1/items", headers=headers)
    assert list_after.json()["items"] == []

    # Re-uploading the exact same image AFTER deleting all its items must NOT trigger duplicate popup
    reup = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("sheet.jpg", img_bytes, "image/jpeg")},
        headers=headers,
    )
    assert reup.status_code == 200, reup.text
    assert reup.json()["duplicate_detected"] is False


@pytest.mark.asyncio
async def test_batch_delete_mistakes_keep_or_delete_items(client):
    auth = await register_and_auth(client, "mistakes_bd@example.com")
    headers = auth["headers"]

    ids = []
    mistake_ids = []
    for idx in range(2):
        r = await client.post(
            "/api/v1/items",
            json={
                "item_type": "question",
                "title": f"错题批量删除测试 {idx}",
                "stem": f"测试题干 {idx}",
                "subject": "高等数学",
            },
            headers=headers,
        )
        assert r.status_code == 201
        item_id = r.json()["id"]
        ids.append(item_id)
        m = await client.post(
            "/api/v1/mistakes/manual",
            json={"study_item_id": item_id},
            headers=headers,
        )
        assert m.status_code == 201
        mistake_ids.append(m.json()["id"])

    # 1. Remove first mistake from mistake book while keeping item in library
    bd1 = await client.post(
        "/api/v1/mistakes/batch-delete",
        json={"mistake_ids": [mistake_ids[0]], "delete_items": False},
        headers=headers,
    )
    assert bd1.status_code == 200
    assert bd1.json()["deleted_count"] == 1
    it0 = await client.get(f"/api/v1/items/{ids[0]}", headers=headers)
    assert it0.status_code == 200

    # 2. Remove second mistake AND delete underlying study item
    bd2 = await client.post(
        "/api/v1/mistakes/batch-delete",
        json={"mistake_ids": [mistake_ids[1]], "delete_items": True},
        headers=headers,
    )
    assert bd2.status_code == 200
    assert bd2.json()["deleted_count"] == 1
    it1 = await client.get(f"/api/v1/items/{ids[1]}", headers=headers)
    assert it1.status_code == 404
    m_after = await client.get("/api/v1/mistakes", headers=headers)
    assert m_after.json()["mistakes"] == []


@pytest.mark.asyncio
async def test_byok_personal_api_key_save_clear_and_isolation(client):
    u1 = await register_and_auth(client, "byok1@example.com")
    u2 = await register_and_auth(client, "byok2@example.com")

    # Save personal key for u1 only
    save_res = await client.post(
        "/api/v1/voices/config",
        json={"dashscope_api_key": "sk-user1-secret-key-123456"},
        headers=u1["headers"],
    )
    assert save_res.status_code == 200
    assert save_res.json()["has_personal_key"] is True

    # u1 sees personal key; u2 does NOT see u1's key
    v1 = await client.get("/api/v1/voices", headers=u1["headers"])
    assert v1.json()["has_personal_key"] is True
    assert v1.json()["dashscope_key_masked"] == "sk-use...3456"

    v2 = await client.get("/api/v1/voices", headers=u2["headers"])
    assert v2.json()["has_personal_key"] is False

    # Clear personal key for u1
    del_res = await client.delete("/api/v1/voices/config", headers=u1["headers"])
    assert del_res.status_code == 200
    assert del_res.json()["has_personal_key"] is False



