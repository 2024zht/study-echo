import pytest
from httpx import AsyncClient

from tests.conftest import register_and_auth


@pytest.mark.asyncio
async def test_a01_multi_question_image_split_and_source_link(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    # Upload 2-question screenshot
    upload = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("mayuan_two_questions.png", b"\x89PNG\r\n\x1a\nfakeimg", "image/png")},
        headers=h,
    )
    assert upload.status_code == 200
    body = upload.json()
    assert body["duplicate_detected"] is False
    assert body["message"] == "原图已保存"
    asset_id = body["asset"]["id"]
    assert body["asset"]["ocr_status"] == "pending_ocr"

    # Run OCR
    ocr = await client.post(f"/api/v1/assets/{asset_id}/ocr/retry", headers=h)
    assert ocr.status_code == 200
    items = ocr.json()["items"]
    assert len(items) == 2
    for it in items:
        assert it["source_asset_id"] == asset_id
        # Strict guard: AI suggestion must NOT populate confirmed_answer
        assert it["confirmed_answer"] is None
        assert it["ai_suggested_answer"] is not None

    # Original image still downloadable
    img_resp = await client.get(f"/api/v1/assets/{asset_id}/file", headers=h)
    assert img_resp.status_code == 200
    assert img_resp.content.startswith(b"\x89PNG")

    # Duplicate upload detection
    dup = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("mayuan_two_questions.png", b"\x89PNG\r\n\x1a\nfakeimg", "image/png")},
        headers=h,
    )
    assert dup.status_code == 200
    assert dup.json()["duplicate_detected"] is True
    assert len(dup.json()["existing_items"]) == 2


@pytest.mark.asyncio
async def test_a02_ocr_failure_retry_idempotent_and_preserves_user_edits(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    # Upload an image that initially fails OCR
    upload = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("sample_fail.png", b"__MOCK_OCR_FAIL__data", "image/png")},
        headers=h,
    )
    asset_id = upload.json()["asset"]["id"]
    fail_res = await client.post(f"/api/v1/assets/{asset_id}/ocr/retry", headers=h)
    assert fail_res.status_code == 200
    assert fail_res.json()["asset"]["ocr_status"] == "failed"

    # Retry multiple times idempotently on a valid image after user edits stem
    ok_upload = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("mayuan_ok.png", b"valid-image-bytes", "image/png")},
        headers=h,
    )
    ok_asset_id = ok_upload.json()["asset"]["id"]
    first = await client.post(f"/api/v1/assets/{ok_asset_id}/ocr/retry", headers=h)
    items = first.json()["items"]
    assert len(items) == 2

    target_id = items[0]["id"]
    custom_stem = "用户手动修改后的题干（重试不得覆盖）"
    edit = await client.patch(f"/api/v1/items/{target_id}", json={"stem": custom_stem}, headers=h)
    assert edit.status_code == 200
    assert "stem" in edit.json()["user_edited_fields"]

    # Retry OCR twice more — must NOT duplicate items and must NOT overwrite custom_stem
    await client.post(f"/api/v1/assets/{ok_asset_id}/ocr/retry", headers=h)
    await client.post(f"/api/v1/assets/{ok_asset_id}/ocr/retry", headers=h)

    listed = await client.get(f"/api/v1/items?source_asset_id={ok_asset_id}", headers=h)
    assert len(listed.json()["items"]) == 2
    refreshed = await client.get(f"/api/v1/items/{target_id}", headers=h)
    assert refreshed.json()["stem"] == custom_stem


@pytest.mark.asyncio
async def test_link_only_capture_never_marked_recognized(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]
    resp = await client.post(
        "/api/v1/assets/capture",
        json={"asset_type": "link", "raw_url": "https://v.douyin.com/example"},
        headers=h,
    )
    assert resp.status_code == 200
    assert resp.json()["asset"]["ocr_status"] == "needs_screenshot"
    assert resp.json()["item"] is None
