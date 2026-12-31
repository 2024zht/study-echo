import time

import pytest
from httpx import AsyncClient

from tests.conftest import register_and_auth


@pytest.mark.asyncio
async def test_a07_concurrent_offline_edit_creates_dual_version_conflict(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    # Create base item at version 1
    push1 = await client.post(
        "/api/v1/sync/push",
        json={
            "device_id": "phone-1",
            "mutations": [
                {
                    "client_mutation_id": "m-init-1",
                    "entity_type": "study_item",
                    "entity_id": "item-conflict-1",
                    "operation": "upsert",
                    "payload": {
                        "item_type": "knowledge_card",
                        "title": "毛概笔记",
                        "stem": "初始正文",
                        "personal_note": "初始笔记",
                    },
                }
            ],
        },
        headers=h,
    )
    assert push1.json()["acks"][0]["version"] == 1

    # Phone online edits note -> version 2
    push_phone = await client.post(
        "/api/v1/sync/push",
        json={
            "device_id": "phone-1",
            "mutations": [
                {
                    "client_mutation_id": "m-phone-2",
                    "entity_type": "study_item",
                    "entity_id": "item-conflict-1",
                    "base_version": 1,
                    "operation": "upsert",
                    "payload": {"personal_note": "手机在线修订版"},
                }
            ],
        },
        headers=h,
    )
    assert push_phone.json()["acks"][0]["version"] == 2

    # Tablet was offline, edits from stale base_version=1 -> conflict retained!
    push_tablet = await client.post(
        "/api/v1/sync/push",
        json={
            "device_id": "tablet-1",
            "mutations": [
                {
                    "client_mutation_id": "m-tablet-2",
                    "entity_type": "study_item",
                    "entity_id": "item-conflict-1",
                    "base_version": 1,
                    "operation": "upsert",
                    "payload": {"personal_note": "平板离线修订版"},
                }
            ],
        },
        headers=h,
    )
    confs = push_tablet.json()["conflicts"]
    assert len(confs) == 1
    assert confs[0]["local_payload"]["personal_note"] == "平板离线修订版"
    assert confs[0]["server_payload"]["personal_note"] == "手机在线修订版"

    # Resolve choosing keep_local -> both devices align via pull
    cid = confs[0]["conflict_id"]
    resolved = await client.post(
        f"/api/v1/sync/conflicts/{cid}/resolve",
        json={"choice": "keep_local", "device_id": "tablet-1"},
        headers=h,
    )
    assert resolved.status_code == 200
    item_now = (await client.get("/api/v1/items/item-conflict-1", headers=h)).json()
    assert item_now["personal_note"] == "平板离线修订版"


@pytest.mark.asyncio
async def test_a12_account_isolation(client: AsyncClient):
    auth_a = await register_and_auth(client, email="usera@example.com", name="用户A")
    auth_b = await register_and_auth(client, email="userb@example.com", name="用户B")

    created = (
        await client.post(
            "/api/v1/items",
            json={"stem": "用户A私密错题", "review_state": "ready"},
            headers=auth_a["headers"],
        )
    ).json()

    b_list = (await client.get("/api/v1/items", headers=auth_b["headers"])).json()
    assert len(b_list["items"]) == 0
    b_get = await client.get(f"/api/v1/items/{created['id']}", headers=auth_b["headers"])
    assert b_get.status_code == 404


@pytest.mark.asyncio
async def test_sync_100_iterations_p95_under_5s(client: AsyncClient):
    """PRD Section 5 benchmark: 100 single-text edits synced across 2 devices, >=95 under 5s."""
    auth = await register_and_auth(client, email="perf@example.com")
    h = auth["headers"]
    seq = 0
    latencies_ms: list[float] = []

    for i in range(100):
        t0 = time.perf_counter()
        p = await client.post(
            "/api/v1/sync/push",
            json={
                "device_id": "phone-1",
                "mutations": [
                    {
                        "client_mutation_id": f"perf-{i}",
                        "entity_type": "study_item",
                        "entity_id": f"perf-item-{i}",
                        "operation": "upsert",
                        "payload": {"stem": f"同步基准测试条目 {i}"},
                    }
                ],
            },
            headers=h,
        )
        assert p.status_code == 200
        pull = await client.get(f"/api/v1/sync/pull?since_seq={seq}", headers=h)
        assert pull.status_code == 200
        seq = pull.json()["latest_seq"]
        latencies_ms.append((time.perf_counter() - t0) * 1000.0)

    latencies_ms.sort()
    p95 = latencies_ms[94]
    assert p95 < 5000.0, f"P95 sync latency {p95:.2f}ms exceeded 5000ms"
