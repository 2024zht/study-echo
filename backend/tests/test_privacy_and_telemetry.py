import pytest
from httpx import AsyncClient

from tests.conftest import register_and_auth


@pytest.mark.asyncio
async def test_cloud_consent_gate_export_and_account_delete(client: AsyncClient):
    auth = await register_and_auth(client, grant_cloud_consent=False)
    h = auth["headers"]

    upload = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("mayuan.png", b"privacy-test-bytes", "image/png")},
        headers=h,
    )
    asset_id = upload.json()["asset"]["id"]

    # Cloud OCR blocked without explicit user consent
    blocked = await client.post(f"/api/v1/assets/{asset_id}/ocr/retry", headers=h)
    assert blocked.status_code == 403

    # Manual entry still works offline/without consent
    manual = await client.post(
        "/api/v1/items",
        json={"stem": "手动记录不依赖云端 AI", "personal_note": "我的笔记"},
        headers=h,
    )
    assert manual.status_code == 201

    # Export Markdown
    exp = await client.get("/api/v1/privacy/export?fmt=markdown", headers=h)
    assert exp.status_code == 200
    assert "手动记录不依赖云端 AI" in exp.json()["content"]

    # Delete preview & permanent account delete
    prev = (await client.get("/api/v1/privacy/delete-preview", headers=h)).json()
    assert prev["study_items"] == 1
    assert prev["source_assets"] == 1

    del_resp = await client.delete("/api/v1/privacy/account", headers=h)
    assert del_resp.status_code == 200
    me_after = await client.get("/api/v1/auth/me", headers=h)
    assert me_after.status_code == 401


@pytest.mark.asyncio
async def test_telemetry_rejects_raw_text_fields(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    ok = await client.post(
        "/api/v1/telemetry/events",
        json={
            "event_name": "item_captured",
            "item_id_hash": "abc123",
            "device_platform": "android",
            "duration_ms": 420,
        },
        headers=h,
    )
    assert ok.status_code == 201

    # Must reject ANY extra text field (e.g. stem, personal_note, excerpt)
    bad = await client.post(
        "/api/v1/telemetry/events",
        json={
            "event_name": "item_captured",
            "stem": "泄露的原题正文",
        },
        headers=h,
    )
    assert bad.status_code == 422
