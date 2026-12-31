import pytest
from httpx import AsyncClient

from tests.conftest import register_and_auth


@pytest.mark.asyncio
async def test_a04_playlist_preflight_blocks_invalid_items(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    normal = (
        await client.post(
            "/api/v1/items",
            json={
                "title": "正常题",
                "stem": "实践是检验真理的唯一标准吗？",
                "options": ["A. 是", "B. 否"],
                "question_type": "judge",
                "confirmed_answer": "A",
                "explanation": "是的。",
                "review_state": "ready",
            },
            headers=h,
        )
    ).json()
    no_ans = (
        await client.post(
            "/api/v1/items",
            json={
                "title": "缺答案题",
                "stem": "未确认答案的题目",
                "question_type": "single",
                "review_state": "ready",
            },
            headers=h,
        )
    ).json()
    visual = (
        await client.post(
            "/api/v1/items",
            json={
                "title": "纯图题",
                "stem": "图中二叉树遍历结果？",
                "question_type": "single",
                "confirmed_answer": "B",
                "needs_visual": True,
                "review_state": "ready",
            },
            headers=h,
        )
    ).json()
    pending_rev = (
        await client.post(
            "/api/v1/items",
            json={
                "title": "待校对题",
                "stem": "待校对内容",
                "question_type": "judge",
                "confirmed_answer": "A",
                "review_state": "needs_review",
            },
            headers=h,
        )
    ).json()

    pl = (
        await client.post(
            "/api/v1/playlists",
            json={
                "name": "睡前马原听单",
                "default_mode": "pause_qa",
                "default_pause_sec": 8,
                "study_item_ids": [normal["id"], no_ans["id"], visual["id"], pending_rev["id"]],
            },
            headers=h,
        )
    ).json()

    pf = (await client.post(f"/api/v1/playlists/{pl['id']}/preflight", headers=h)).json()
    assert pf["playable_count"] == 1
    assert pf["blocked_count"] == 3
    reasons = {b["reason_code"] for b in pf["blocked"]}
    assert reasons == {"missing_confirmed_answer", "needs_visual", "needs_review"}


@pytest.mark.asyncio
async def test_a11_stale_audio_detection_and_failure_isolation(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    good = (
        await client.post(
            "/api/v1/items",
            json={
                "title": "正常播报",
                "stem": "真理具有客观性。",
                "question_type": "judge",
                "confirmed_answer": "A",
                "review_state": "ready",
            },
            headers=h,
        )
    ).json()
    bad_tts = (
        await client.post(
            "/api/v1/items",
            json={
                "title": "模拟失败条目",
                "stem": "包含 __MOCK_TTS_FAIL__ 标记。",
                "question_type": "judge",
                "confirmed_answer": "A",
                "review_state": "ready",
            },
            headers=h,
        )
    ).json()

    pl = (
        await client.post(
            "/api/v1/playlists",
            json={
                "name": "过期检测听单",
                "default_mode": "pause_qa",
                "study_item_ids": [good["id"], bad_tts["id"]],
            },
            headers=h,
        )
    ).json()

    synth = (await client.post(f"/api/v1/playlists/{pl['id']}/synthesize", headers=h)).json()
    assert len(synth["generated_or_cached"]) >= 2
    assert len(synth["failed"]) == 1  # Failure isolated, did NOT block good item

    # Now edit the answer of `good` -> audio must become stale
    await client.patch(
        f"/api/v1/items/{good['id']}",
        json={"confirmed_answer": "B"},
        headers=h,
    )
    pf = (await client.post(f"/api/v1/playlists/{pl['id']}/preflight", headers=h)).json()
    good_pf = next(p for p in pf["playable"] if p["study_item_id"] == good["id"])
    assert good_pf["has_stale_audio"] is True

    # Confirm playback/TTS created ZERO attempt records
    mistakes = (await client.get("/api/v1/mistakes", headers=h)).json()["mistakes"]
    assert len(mistakes) == 0
