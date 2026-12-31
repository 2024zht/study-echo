from datetime import date, timedelta

import pytest
from httpx import AsyncClient

from tests.conftest import register_and_auth


@pytest.mark.asyncio
async def test_a03_mistake_aggregation_skip_and_two_day_mastery(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    # Create objective question with confirmed answer
    item_resp = await client.post(
        "/api/v1/items",
        json={
            "item_type": "question",
            "title": "马原真理题",
            "stem": "只要多数人赞同就是真理。",
            "options": ["A. 正确", "B. 错误"],
            "question_type": "judge",
            "confirmed_answer": "B",
            "explanation": "实践是检验真理的唯一标准。",
            "subject": "马原",
            "review_state": "ready",
        },
        headers=h,
    )
    item_id = item_resp.json()["id"]

    # Wrong attempt #1
    a1 = await client.post(
        "/api/v1/mistakes/attempts",
        json={"study_item_id": item_id, "user_answer": "A", "mistake_reasons": ["概念混淆"]},
        headers=h,
    )
    assert a1.status_code == 201
    assert a1.json()["attempt"]["is_correct"] is False
    assert a1.json()["mistake_entry"]["error_count"] == 1

    # Wrong attempt #2
    a2 = await client.post(
        "/api/v1/mistakes/attempts",
        json={"study_item_id": item_id, "user_answer": "A"},
        headers=h,
    )
    assert a2.json()["mistake_entry"]["error_count"] == 2

    # Skip must NOT count as error
    sk = await client.post(
        "/api/v1/mistakes/attempts",
        json={"study_item_id": item_id, "is_skipped": True},
        headers=h,
    )
    assert sk.json()["attempt"]["is_skipped"] is True
    assert sk.json()["mistake_entry"]["error_count"] == 2

    # Only ONE entry in mistake book
    book = await client.get("/api/v1/mistakes", headers=h)
    mistakes = book.json()["mistakes"]
    assert len(mistakes) == 1
    assert mistakes[0]["error_count"] == 2
    mistake_id = mistakes[0]["id"]

    # Complete correction -> to_consolidate
    corr = await client.patch(
        f"/api/v1/mistakes/{mistake_id}",
        json={"complete_correction": True},
        headers=h,
    )
    assert corr.json()["mastery_status"] == "to_consolidate"

    # Independent correct on 2 DISTINCT calendar dates -> suggested_mastered = True
    d1 = date.today().isoformat()
    d2 = (date.today() + timedelta(days=1)).isoformat()
    c1 = await client.post(
        "/api/v1/mistakes/attempts",
        json={"study_item_id": item_id, "user_answer": "B", "attempt_date": d1},
        headers=h,
    )
    assert c1.json()["mistake_entry"]["suggested_mastered"] is False
    c2 = await client.post(
        "/api/v1/mistakes/attempts",
        json={"study_item_id": item_id, "user_answer": "B", "attempt_date": d2},
        headers=h,
    )
    assert c2.json()["mistake_entry"]["suggested_mastered"] is True


@pytest.mark.asyncio
async def test_unconfirmed_ai_answer_blocked_from_auto_grading(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    upload = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("mayuan.png", b"img-unconfirmed", "image/png")},
        headers=h,
    )
    ocr = await client.post(f"/api/v1/assets/{upload.json()['asset']['id']}/ocr/retry", headers=h)
    item_id = ocr.json()["items"][0]["id"]

    resp = await client.post(
        "/api/v1/mistakes/attempts",
        json={"study_item_id": item_id, "user_answer": "B"},
        headers=h,
    )
    assert resp.status_code == 400


@pytest.mark.asyncio
async def test_a06_today_queue_deduplicates_tomorrow_and_to_correct(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]

    item = (
        await client.post(
            "/api/v1/items",
            json={
                "stem": "测试去重题目",
                "options": ["A. 正确", "B. 错误"],
                "question_type": "judge",
                "confirmed_answer": "B",
                "review_state": "ready",
            },
            headers=h,
        )
    ).json()
    item_id = item["id"]

    # Wrong -> enters to_correct
    await client.post(
        "/api/v1/mistakes/attempts",
        json={"study_item_id": item_id, "user_answer": "A"},
        headers=h,
    )
    # Mark tomorrow practice due today
    today_str = date.today().isoformat()
    await client.post(
        "/api/v1/today/tomorrow-practice",
        json={"study_item_id": item_id, "target_date": today_str},
        headers=h,
    )
    q = (await client.get(f"/api/v1/today?today_date={today_str}", headers=h)).json()
    # Same item appears ONLY ONCE (in due_tomorrow, deduplicated from to_correct)
    assert len(q["due_tomorrow"]) == 1
    assert len(q["to_correct"]) == 0
