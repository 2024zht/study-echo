from datetime import date, datetime, timedelta, timezone

import pytest
from httpx import AsyncClient

from app.db.fsrs_models import FsrsCard, UserStudyGoal
from app.services.fsrs_service import (
    compute_review_transition,
    next_interval,
    preview_intervals,
    retrievability,
)
from tests.conftest import register_and_auth


# ---------------------------------------------------------------------------
# Unit tests: FSRS-5 DSR Math & Exam Countdown Sprint Compression
# ---------------------------------------------------------------------------


def test_fsrs5_forgetting_curve_and_monotonic_intervals():
    now = datetime(2027, 5, 1, 9, 0, tzinfo=timezone.utc)

    # At t = S, retrievability must equal target retention 0.9
    assert abs(retrievability(10.0, 10.0) - 0.9) < 1e-9
    assert next_interval(10.0, target_retention=0.9) == 10

    # Brand new card: Easy > Good > Hard > Again
    new_card = FsrsCard(
        user_id="u1",
        study_item_id="i1",
        stability=0.0,
        difficulty=0.0,
        elapsed_days=0.0,
        scheduled_days=0,
        reps=0,
        lapses=0,
        state="new",
        last_review_at=None,
        due_at=now,
    )
    previews = preview_intervals(new_card, goal=None, now=now)
    assert previews["4"] > previews["3"] > previews["2"] > previews["1"]
    assert previews["1"] == 0

    # Apply Good (3) -> card moves to review state
    tr_good = compute_review_transition(new_card, rating=3, goal=None, now=now)
    assert tr_good.state == "review"
    assert tr_good.reps == 1
    assert tr_good.lapses == 0
    assert tr_good.scheduled_days == previews["3"]
    assert tr_good.stability > 3.0

    # Simulate 3 days later: Good > Hard > Again still holds, and Again increments lapses
    review_card = FsrsCard(
        user_id="u1",
        study_item_id="i1",
        stability=tr_good.stability,
        difficulty=tr_good.difficulty,
        elapsed_days=0.0,
        scheduled_days=tr_good.scheduled_days,
        reps=tr_good.reps,
        lapses=tr_good.lapses,
        state=tr_good.state,
        last_review_at=tr_good.last_review_at,
        due_at=tr_good.due_at,
    )
    later = now + timedelta(days=tr_good.scheduled_days)
    tr_again = compute_review_transition(review_card, rating=1, goal=None, now=later)
    tr_hard = compute_review_transition(review_card, rating=2, goal=None, now=later)
    tr_good2 = compute_review_transition(review_card, rating=3, goal=None, now=later)
    tr_easy = compute_review_transition(review_card, rating=4, goal=None, now=later)

    assert tr_easy.scheduled_days > tr_good2.scheduled_days > tr_hard.scheduled_days > tr_again.scheduled_days
    assert tr_again.lapses == 1
    assert tr_again.state == "relearning"
    assert tr_again.stability <= review_card.stability
    assert tr_good2.stability > review_card.stability


def test_exam_countdown_sprint_compression_caps_before_exam():
    now = datetime(2027, 11, 20, 10, 0, tzinfo=timezone.utc)
    exam_date = date(2027, 12, 10)  # 20 days remaining (<= 60)

    mature_card = FsrsCard(
        user_id="u1",
        study_item_id="i2",
        stability=25.0,
        difficulty=4.5,
        elapsed_days=25.0,
        scheduled_days=25,
        reps=4,
        lapses=0,
        state="review",
        last_review_at=now - timedelta(days=25),
        due_at=now,
    )

    goal_sprint = UserStudyGoal(
        user_id="u1",
        exam_name="考研冲刺",
        exam_target_date=exam_date,
        daily_review_cap=30,
        sprint_mode=True,
    )
    goal_normal = UserStudyGoal(
        user_id="u1",
        exam_name="考研冲刺",
        exam_target_date=exam_date,
        daily_review_cap=30,
        sprint_mode=False,
    )

    tr_normal = compute_review_transition(mature_card, rating=3, goal=goal_normal, now=now)
    tr_sprint = compute_review_transition(mature_card, rating=3, goal=goal_sprint, now=now)

    # Uncompressed mature card schedules far beyond exam_date
    assert tr_normal.scheduled_days > 20
    # Sprint compression caps so card is reviewed >= 2x before exam and never past exam - 1 day
    assert tr_sprint.sprint_compressed is True
    assert tr_sprint.scheduled_days <= (20 - 1) // 2
    assert tr_sprint.due_at.date() <= exam_date - timedelta(days=1)

    # Check preview_intervals matches actual transition for every rating
    previews = preview_intervals(mature_card, goal=goal_sprint, now=now)
    for r in (1, 2, 3, 4):
        tr = compute_review_transition(mature_card, rating=r, goal=goal_sprint, now=now)
        assert previews[str(r)] == tr.scheduled_days
        assert tr.due_at.date() <= exam_date - timedelta(days=1)

    # Edge case: exam is tomorrow (days_remaining == 1) -> never schedules on or past exam day
    goal_tomorrow = UserStudyGoal(
        user_id="u1",
        exam_name="明天考试",
        exam_target_date=now.date() + timedelta(days=1),
        daily_review_cap=30,
        sprint_mode=True,
    )
    tr_eve = compute_review_transition(mature_card, rating=4, goal=goal_tomorrow, now=now)
    assert tr_eve.due_at.date() <= now.date()
    assert tr_eve.scheduled_days == 0


# ---------------------------------------------------------------------------
# End-to-End API Flow Tests
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_fsrs_full_api_flow_enroll_goal_and_review(client: AsyncClient):
    auth = await register_and_auth(client, email="fsrs_user@example.com")
    h = auth["headers"]

    # 1. Create a ready knowledge card (should auto-enroll)
    kc_resp = await client.post(
        "/api/v1/items",
        json={
            "item_type": "knowledge_card",
            "title": "梯度下降收敛条件",
            "stem": r"当步长满足 $0 < \eta < \frac{2}{L}$ 时，光滑凸函数梯度下降收敛。",
            "confirmed_answer": r"$\eta < 2/L$",
            "explanation": "由 L-光滑不等式可直接推导。",
            "subject": "数学一",
            "review_state": "ready",
        },
        headers=h,
    )
    assert kc_resp.status_code == 201, kc_resp.text
    kc_id = kc_resp.json()["id"]

    # 2. Create a question and mark it wrong so it becomes an active mistake (should auto-enroll)
    q_resp = await client.post(
        "/api/v1/items",
        json={
            "item_type": "question",
            "title": "马原认识论判断题",
            "stem": "实践是检验真理的唯一标准。",
            "options": ["A. 正确", "B. 错误"],
            "question_type": "judge",
            "confirmed_answer": "A",
            "explanation": "马克思主义认识论核心命题。",
            "subject": "马原",
            "review_state": "ready",
        },
        headers=h,
    )
    assert q_resp.status_code == 201, q_resp.text
    q_id = q_resp.json()["id"]

    att_resp = await client.post(
        "/api/v1/mistakes/attempts",
        json={"study_item_id": q_id, "user_answer": "B"},
        headers=h,
    )
    assert att_resp.status_code == 201

    # 3. Create a needs_review knowledge card (should NOT auto-enroll yet)
    draft_resp = await client.post(
        "/api/v1/items",
        json={
            "item_type": "knowledge_card",
            "title": "未校对草稿",
            "stem": "草稿内容",
            "review_state": "needs_review",
        },
        headers=h,
    )
    assert draft_resp.status_code == 201

    # 4. PUT /api/v1/fsrs/goal with target date 20 days from now
    target_date = date.today() + timedelta(days=20)
    goal_resp = await client.put(
        "/api/v1/fsrs/goal",
        json={
            "exam_name": "2027 考研冲刺",
            "exam_target_date": target_date.isoformat(),
            "daily_review_cap": 25,
            "sprint_mode": True,
        },
        headers=h,
    )
    assert goal_resp.status_code == 200, goal_resp.text
    goal_data = goal_resp.json()
    assert goal_data["exam_name"] == "2027 考研冲刺"
    assert goal_data["days_remaining"] == 20
    assert goal_data["sprint_mode"] is True
    assert goal_data["sprint_active"] is True
    assert goal_data["daily_review_cap"] == 25

    # 5. GET /api/v1/fsrs/dashboard -> auto-enrolls kc_id and q_id (not draft)
    dash_resp = await client.get("/api/v1/fsrs/dashboard", headers=h)
    assert dash_resp.status_code == 200, dash_resp.text
    dash = dash_resp.json()
    assert dash["total_cards"] == 2
    assert dash["due_count"] == 2
    assert len(dash["forecast_7d"]) == 7
    assert dash["goal"]["days_remaining"] == 20

    enrolled_ids = {c["study_item_id"] for c in dash["due_cards"]}
    assert enrolled_ids == {kc_id, q_id}
    for card in dash["due_cards"]:
        assert set(card["preview_days"].keys()) == {"1", "2", "3", "4"}
        # Under 20-day sprint cap, Easy preview must be <= 9 (<= (20-1)//2)
        assert card["preview_days"]["4"] <= 9

    # 6. POST /api/v1/fsrs/review/{kc_id} with rating=4 (Easy) -> compressed under sprint cap
    rev_easy = await client.post(
        f"/api/v1/fsrs/review/{kc_id}",
        json={"rating": 4},
        headers=h,
    )
    assert rev_easy.status_code == 200, rev_easy.text
    easy_data = rev_easy.json()
    assert easy_data["state"] == "review"
    assert easy_data["reps"] == 1
    assert easy_data["lapses"] == 0
    assert easy_data["scheduled_days"] <= 9
    assert easy_data["sprint_compressed"] is True

    # 7. POST /api/v1/fsrs/review/{q_id} with rating=1 (Again) -> lapses increments, stays due soon
    rev_again = await client.post(
        f"/api/v1/fsrs/review/{q_id}",
        json={"rating": 1},
        headers=h,
    )
    assert rev_again.status_code == 200, rev_again.text
    again_data = rev_again.json()
    assert again_data["lapses"] == 1
    assert again_data["reps"] == 1
    assert again_data["scheduled_days"] == 0
    assert again_data["state"] == "learning"

    # 8. Dashboard now has 1 fewer due card (kc_id moved out to future day)
    dash2 = (await client.get("/api/v1/fsrs/dashboard", headers=h)).json()
    assert dash2["total_cards"] == 2
    assert dash2["due_count"] == 1
    assert dash2["due_cards"][0]["study_item_id"] == q_id

    # 9. Clearing exam_target_date to null works cleanly
    clear_goal = await client.put(
        "/api/v1/fsrs/goal",
        json={"exam_target_date": None},
        headers=h,
    )
    assert clear_goal.status_code == 200
    assert clear_goal.json()["exam_target_date"] is None
    assert clear_goal.json()["days_remaining"] is None
    assert clear_goal.json()["sprint_active"] is False

    # 10. Invalid rating returns 422, missing item returns 404
    bad_rating = await client.post(
        f"/api/v1/fsrs/review/{q_id}",
        json={"rating": 5},
        headers=h,
    )
    assert bad_rating.status_code == 422

    missing_item = await client.post(
        "/api/v1/fsrs/review/nonexistent-item-id",
        json={"rating": 3},
        headers=h,
    )
    assert missing_item.status_code == 404

