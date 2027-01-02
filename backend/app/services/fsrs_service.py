"""Pure-Python FSRS-5 DSR spaced repetition scheduler + Exam Countdown Sprint Mode.

Implements the standard 19-parameter FSRS-5 model (Difficulty, Stability, Retrievability)
with target retention R = 0.9, ratings 1=Again, 2=Hard, 3=Good, 4=Easy, and smooth
exam-countdown sprint compression when days_remaining <= 60.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from typing import Any

from fastapi import HTTPException
from sqlalchemy import and_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.fsrs_models import FsrsCard, UserStudyGoal
from app.db.models import MistakeEntry, StudyItem, User

# Standard FSRS-5 default 19 parameters (w0..w18)
DEFAULT_WEIGHTS: tuple[float, ...] = (
    0.40255,   # w0:  initial stability for Again
    1.18385,   # w1:  initial stability for Hard
    3.173,     # w2:  initial stability for Good
    15.69105,  # w3:  initial stability for Easy
    7.1949,    # w4:  initial difficulty baseline
    0.5345,    # w5:  initial difficulty slope
    1.4604,    # w6:  difficulty update delta
    0.0046,    # w7:  mean reversion weight
    1.54575,   # w8:  recall stability gain
    0.1192,    # w9:  recall stability power decay
    1.01925,   # w10: recall retrievability factor
    1.9395,    # w11: forget stability scale
    0.11,      # w12: forget difficulty exponent
    0.29605,   # w13: forget stability exponent
    2.2698,    # w14: forget retrievability factor
    0.2315,    # w15: hard penalty
    2.9898,    # w16: easy bonus
    0.51655,   # w17: short-term stability scale
    0.6621,    # w18: short-term stability offset
)

DECAY: float = -0.5
FACTOR: float = 19.0 / 81.0
TARGET_RETENTION: float = 0.9
MIN_DIFFICULTY: float = 1.0
MAX_DIFFICULTY: float = 10.0
MIN_STABILITY: float = 0.1
MAX_INTERVAL_DAYS: int = 36500
SPRINT_WINDOW_DAYS: int = 60
AGAIN_RELEARN_MINUTES: int = 10


def _ensure_utc(dt: datetime | None) -> datetime | None:
    if dt is None:
        return None
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _clamp(val: float, low: float, high: float) -> float:
    return max(low, min(high, val))


# ---------------------------------------------------------------------------
# Pure FSRS-5 DSR Equations
# ---------------------------------------------------------------------------


def retrievability(elapsed_days: float, stability: float) -> float:
    """Power-law forgetting curve: R(t, S) = (1 + FACTOR * t / S) ^ DECAY."""
    if stability <= 0.0:
        return 0.0
    t = max(0.0, elapsed_days)
    return (1.0 + FACTOR * t / stability) ** DECAY


def next_interval(
    stability: float, target_retention: float = TARGET_RETENTION
) -> int:
    """Inverse forgetting curve: I(r, S) = S / FACTOR * (r^(1/DECAY) - 1)."""
    if stability <= 0.0:
        return 1
    r = _clamp(target_retention, 0.7, 0.99)
    raw = (stability / FACTOR) * (r ** (1.0 / DECAY) - 1.0)
    return max(1, min(MAX_INTERVAL_DAYS, int(round(raw))))


def init_stability(
    rating: int, weights: tuple[float, ...] = DEFAULT_WEIGHTS
) -> float:
    """S0(G) = max(0.1, w_{G-1}) for G in {1, 2, 3, 4}."""
    if rating not in (1, 2, 3, 4):
        raise ValueError("FSRS rating must be 1, 2, 3, or 4")
    return max(MIN_STABILITY, weights[rating - 1])


def init_difficulty(
    rating: int, weights: tuple[float, ...] = DEFAULT_WEIGHTS
) -> float:
    """FSRS-5 initial difficulty: D0(G) = w4 - exp(w5 * (G - 1)) + 1, clamped [1, 10]."""
    if rating not in (1, 2, 3, 4):
        raise ValueError("FSRS rating must be 1, 2, 3, or 4")
    d0 = weights[4] - math.exp(weights[5] * (rating - 1)) + 1.0
    return _clamp(d0, MIN_DIFFICULTY, MAX_DIFFICULTY)


def next_difficulty(
    difficulty: float, rating: int, weights: tuple[float, ...] = DEFAULT_WEIGHTS
) -> float:
    """FSRS-5 difficulty update with linear damping & mean reversion to D0(4)."""
    delta_d = -weights[6] * (rating - 3)
    d_next = difficulty + delta_d * ((10.0 - difficulty) / 9.0)
    d0_easy = init_difficulty(4, weights)
    d_reverted = weights[7] * d0_easy + (1.0 - weights[7]) * d_next
    return _clamp(d_reverted, MIN_DIFFICULTY, MAX_DIFFICULTY)


def next_recall_stability(
    difficulty: float,
    stability: float,
    r: float,
    rating: int,
    weights: tuple[float, ...] = DEFAULT_WEIGHTS,
) -> float:
    """FSRS-5 recall stability S'_r(D, S, R, G) for Hard/Good/Easy."""
    hard_penalty = weights[15] if rating == 2 else 1.0
    easy_bonus = weights[16] if rating == 4 else 1.0
    s_safe = max(MIN_STABILITY, stability)
    gain = (
        math.exp(weights[8])
        * (11.0 - difficulty)
        * (s_safe ** (-weights[9]))
        * (math.exp(weights[10] * (1.0 - r)) - 1.0)
        * hard_penalty
        * easy_bonus
    )
    return max(MIN_STABILITY, s_safe * (1.0 + gain))


def next_forget_stability(
    difficulty: float,
    stability: float,
    r: float,
    weights: tuple[float, ...] = DEFAULT_WEIGHTS,
) -> float:
    """FSRS-5 lapse/forget stability S'_f(D, S, R) for Again."""
    s_safe = max(MIN_STABILITY, stability)
    d_safe = _clamp(difficulty, MIN_DIFFICULTY, MAX_DIFFICULTY)
    s_forget = (
        weights[11]
        * (d_safe ** (-weights[12]))
        * (((s_safe + 1.0) ** weights[13]) - 1.0)
        * math.exp(weights[14] * (1.0 - r))
    )
    return max(MIN_STABILITY, min(s_safe, s_forget))


def short_term_stability(
    stability: float, rating: int, weights: tuple[float, ...] = DEFAULT_WEIGHTS
) -> float:
    """FSRS-5 short-term stability S'(S, G) = S * exp(w17 * (G - 3 + w18))."""
    s_safe = max(MIN_STABILITY, stability)
    return max(
        MIN_STABILITY,
        s_safe * math.exp(weights[17] * (rating - 3 + weights[18])),
    )


def _compute_raw_ds(
    card: FsrsCard,
    rating: int,
    elapsed_days: float,
    weights: tuple[float, ...] = DEFAULT_WEIGHTS,
) -> tuple[float, float, str]:
    """Compute (new_stability, new_difficulty, new_state) for a single rating."""
    is_new = card.state == "new" or card.reps == 0 or card.stability <= 0.0

    if is_new:
        new_s = init_stability(rating, weights)
        new_d = init_difficulty(rating, weights)
        new_state = "learning" if rating == 1 else "review"
        return new_s, new_d, new_state

    cur_d = _clamp(card.difficulty or 5.0, MIN_DIFFICULTY, MAX_DIFFICULTY)
    cur_s = max(MIN_STABILITY, card.stability)
    new_d = next_difficulty(cur_d, rating, weights)

    if elapsed_days < 1.0:
        new_s = short_term_stability(cur_s, rating, weights)
        if rating == 1:
            new_s = min(cur_s, new_s)
    else:
        r = retrievability(elapsed_days, cur_s)
        if rating == 1:
            new_s = next_forget_stability(cur_d, cur_s, r, weights)
        else:
            new_s = next_recall_stability(cur_d, cur_s, r, rating, weights)

    if rating == 1:
        new_state = "relearning" if card.state in ("review", "relearning") else "learning"
    else:
        new_state = "review"
    return new_s, new_d, new_state


def compress_for_exam_sprint(
    raw_days: int,
    rating: int,
    goal: UserStudyGoal | None,
    now: datetime,
) -> tuple[int, bool]:
    """Apply Exam Countdown Sprint Compression when goal.sprint_mode is enabled.

    Rules:
    - Rating 1 (Again) always stays 0 days (same-day 10-minute relearning).
    - If goal has future exam_target_date and sprint_mode=True:
      * Never schedule past (exam_target_date - 1 day).
      * When 1 <= days_remaining <= 60:
        - Smoothly scale intervals via urgency_scale = 0.55 + 0.45 * (days_remaining / 60).
        - Cap max interval at two_pass_cap = (days_remaining - 1) // 2 so every active
          card gets reviewed at least 2x before exam_target_date (and at least 1 day when
          days_remaining >= 2; 0 days same-day review when days_remaining == 1).
    Returns (compressed_days, was_compressed).
    """
    if rating == 1 or raw_days <= 0:
        return 0, False
    if goal is None or not goal.sprint_mode or goal.exam_target_date is None:
        return raw_days, False

    today = now.date()
    days_remaining = (goal.exam_target_date - today).days
    if days_remaining <= 0:
        return raw_days, False

    hard_ceiling = days_remaining - 1  # Never schedule past exam_target_date - 1 day

    if days_remaining <= SPRINT_WINDOW_DAYS:
        if hard_ceiling <= 0:
            # Exam is tomorrow: keep review today so due_at <= exam_target_date - 1
            return 0, True
        two_pass_cap = max(1, hard_ceiling // 2)
        ratio = days_remaining / float(SPRINT_WINDOW_DAYS)
        urgency_scale = 0.55 + 0.45 * ratio
        scaled = max(1, int(round(raw_days * urgency_scale)))
        compressed = min(two_pass_cap, hard_ceiling, scaled)
        return compressed, compressed < raw_days

    # More than 60 days out, still never schedule past exam_target_date - 1 day
    if raw_days > hard_ceiling:
        return hard_ceiling, True
    return raw_days, False


@dataclass
class FsrsReviewTransition:
    stability: float
    difficulty: float
    elapsed_days: float
    scheduled_days: int
    reps: int
    lapses: int
    state: str
    last_review_at: datetime
    due_at: datetime
    sprint_compressed: bool


def compute_review_transition(
    card: FsrsCard,
    rating: int,
    goal: UserStudyGoal | None = None,
    now: datetime | None = None,
    target_retention: float = TARGET_RETENTION,
    weights: tuple[float, ...] = DEFAULT_WEIGHTS,
) -> FsrsReviewTransition:
    """Compute the full FSRS-5 state transition without mutating `card`."""
    if rating not in (1, 2, 3, 4):
        raise ValueError("Rating must be 1 (Again), 2 (Hard), 3 (Good), or 4 (Easy)")

    review_time = _ensure_utc(now) or _utcnow()
    last_review = _ensure_utc(card.last_review_at)
    if last_review is None or card.state == "new":
        elapsed = 0.0
    else:
        elapsed = max(0.0, (review_time - last_review).total_seconds() / 86400.0)

    # Compute raw DSR for all passing ratings so monotonicity (Easy > Good > Hard > Again)
    # holds before exam sprint compression.
    new_s, new_d, new_state = _compute_raw_ds(card, rating, elapsed, weights)

    if rating == 1:
        raw_days = 0
    else:
        s_hard, _, _ = _compute_raw_ds(card, 2, elapsed, weights)
        s_good, _, _ = _compute_raw_ds(card, 3, elapsed, weights)
        s_easy, _, _ = _compute_raw_ds(card, 4, elapsed, weights)

        hard_days = max(1, next_interval(s_hard, target_retention))
        good_days = max(hard_days + 1, next_interval(s_good, target_retention))
        easy_days = max(good_days + 1, next_interval(s_easy, target_retention))

        raw_days = {2: hard_days, 3: good_days, 4: easy_days}[rating]

    scheduled_days, compressed = compress_for_exam_sprint(
        raw_days, rating, goal, review_time
    )

    if rating == 1:
        due_at = review_time + timedelta(minutes=AGAIN_RELEARN_MINUTES)
    elif scheduled_days == 0:
        # Exam is tomorrow (days_remaining == 1): review again in 4 hours, capped to end of today
        end_of_today = review_time.replace(hour=23, minute=59, second=0, microsecond=0)
        due_at = min(review_time + timedelta(hours=4), end_of_today)
    else:
        due_at = review_time + timedelta(days=scheduled_days)

    next_reps = (card.reps or 0) + 1
    next_lapses = (card.lapses or 0) + (1 if rating == 1 else 0)

    return FsrsReviewTransition(
        stability=round(new_s, 4),
        difficulty=round(new_d, 4),
        elapsed_days=round(elapsed, 4),
        scheduled_days=scheduled_days,
        reps=next_reps,
        lapses=next_lapses,
        state=new_state,
        last_review_at=review_time,
        due_at=due_at,
        sprint_compressed=compressed,
    )


def preview_intervals(
    card: FsrsCard,
    goal: UserStudyGoal | None = None,
    now: datetime | None = None,
) -> dict[str, int]:
    """Return exact predicted scheduled_days for ratings 1/2/3/4."""
    review_time = _ensure_utc(now) or _utcnow()
    return {
        str(r): compute_review_transition(card, r, goal=goal, now=review_time).scheduled_days
        for r in (1, 2, 3, 4)
    }


def card_retrievability_pct(card: FsrsCard, now: datetime | None = None) -> float:
    """Current retrievability percentage (0.0 - 100.0) for display."""
    if card.state == "new" or card.stability <= 0.0 or card.last_review_at is None:
        return 0.0
    t_now = _ensure_utc(now) or _utcnow()
    last_rev = _ensure_utc(card.last_review_at)
    assert last_rev is not None
    elapsed = max(0.0, (t_now - last_rev).total_seconds() / 86400.0)
    return round(retrievability(elapsed, card.stability) * 100.0, 1)


# ---------------------------------------------------------------------------
# Serialization Helpers
# ---------------------------------------------------------------------------


def serialize_goal(goal: UserStudyGoal | None, now: datetime | None = None) -> dict[str, Any]:
    t_now = _ensure_utc(now) or _utcnow()
    exam_name = goal.exam_name if goal else "考研冲刺"
    target_date = goal.exam_target_date if goal else None
    sprint_mode = goal.sprint_mode if goal else True
    daily_cap = goal.daily_review_cap if goal else 30

    days_remaining: int | None = None
    if target_date is not None:
        days_remaining = (target_date - t_now.date()).days

    sprint_active = bool(
        sprint_mode and days_remaining is not None and 0 < days_remaining <= SPRINT_WINDOW_DAYS
    )
    return {
        "exam_name": exam_name,
        "exam_target_date": target_date.isoformat() if target_date else None,
        "days_remaining": days_remaining,
        "sprint_mode": sprint_mode,
        "sprint_active": sprint_active,
        "daily_review_cap": daily_cap,
    }


# ---------------------------------------------------------------------------
# Async DB Operations
# ---------------------------------------------------------------------------


async def get_user_goal(db: AsyncSession, user_id: str) -> UserStudyGoal | None:
    res = await db.execute(
        select(UserStudyGoal).where(UserStudyGoal.user_id == user_id)
    )
    return res.scalar_one_or_none()


async def upsert_user_goal(
    db: AsyncSession,
    user: User,
    *,
    exam_name: str | None = None,
    exam_target_date: date | None = None,
    update_target_date: bool = False,
    daily_review_cap: int | None = None,
    sprint_mode: bool | None = None,
) -> dict[str, Any]:
    goal = await get_user_goal(db, user.id)
    if goal is None:
        goal = UserStudyGoal(
            user_id=user.id,
            exam_name=(exam_name or "考研冲刺").strip() or "考研冲刺",
            exam_target_date=exam_target_date,
            daily_review_cap=daily_review_cap if daily_review_cap is not None else 30,
            sprint_mode=sprint_mode if sprint_mode is not None else True,
        )
        db.add(goal)
    else:
        if exam_name is not None:
            cleaned = exam_name.strip()
            if cleaned:
                goal.exam_name = cleaned
        if update_target_date:
            goal.exam_target_date = exam_target_date
        if daily_review_cap is not None:
            goal.daily_review_cap = daily_review_cap
        if sprint_mode is not None:
            goal.sprint_mode = sprint_mode
        goal.updated_at = _utcnow()

    await db.commit()
    await db.refresh(goal)
    return serialize_goal(goal)


async def auto_enroll_user_cards(
    db: AsyncSession, user: User, now: datetime | None = None
) -> int:
    """Auto-enroll active mistakes and ready knowledge cards into FsrsCard."""
    t_now = _ensure_utc(now) or _utcnow()

    # Active mistakes (non-archived, not mastered, study item not deleted)
    mistake_q = await db.execute(
        select(MistakeEntry.study_item_id)
        .join(StudyItem, StudyItem.id == MistakeEntry.study_item_id)
        .where(
            and_(
                MistakeEntry.user_id == user.id,
                MistakeEntry.is_archived_from_book.is_(False),
                MistakeEntry.mastery_status != "mastered",
                StudyItem.deleted_at.is_(None),
            )
        )
    )
    mistake_item_ids = set(mistake_q.scalars().all())

    # Ready knowledge cards (not deleted)
    kc_q = await db.execute(
        select(StudyItem.id).where(
            and_(
                StudyItem.user_id == user.id,
                StudyItem.deleted_at.is_(None),
                StudyItem.item_type == "knowledge_card",
                StudyItem.review_state == "ready",
            )
        )
    )
    kc_item_ids = set(kc_q.scalars().all())

    candidate_ids = mistake_item_ids | kc_item_ids
    if not candidate_ids:
        return 0

    existing_q = await db.execute(
        select(FsrsCard.study_item_id).where(
            and_(
                FsrsCard.user_id == user.id,
                FsrsCard.study_item_id.in_(candidate_ids),
            )
        )
    )
    existing_ids = set(existing_q.scalars().all())
    missing_ids = candidate_ids - existing_ids

    if not missing_ids:
        return 0

    for item_id in missing_ids:
        db.add(
            FsrsCard(
                user_id=user.id,
                study_item_id=item_id,
                stability=0.0,
                difficulty=0.0,
                elapsed_days=0.0,
                scheduled_days=0,
                reps=0,
                lapses=0,
                state="new",
                last_review_at=None,
                due_at=t_now,
            )
        )
    await db.commit()
    return len(missing_ids)


async def get_fsrs_dashboard(
    db: AsyncSession, user: User, now: datetime | None = None
) -> dict[str, Any]:
    """Return FSRS dashboard with auto-enrollment, due cards, goal, and 7-day forecast."""
    t_now = _ensure_utc(now) or _utcnow()
    await auto_enroll_user_cards(db, user, now=t_now)

    goal = await get_user_goal(db, user.id)
    goal_dict = serialize_goal(goal, now=t_now)
    daily_cap = goal.daily_review_cap if goal else 30

    rows = (
        await db.execute(
            select(FsrsCard, StudyItem)
            .join(StudyItem, StudyItem.id == FsrsCard.study_item_id)
            .where(
                and_(
                    FsrsCard.user_id == user.id,
                    StudyItem.deleted_at.is_(None),
                )
            )
        )
    ).all()

    today_date = t_now.date()
    forecast_counts = [0] * 7
    due_entries: list[tuple[datetime, float, FsrsCard, StudyItem]] = []
    reviewed_today_count = 0

    for card, item in rows:
        due_utc = _ensure_utc(card.due_at) or t_now
        last_rev_utc = _ensure_utc(card.last_review_at)
        if last_rev_utc is not None and last_rev_utc.date() == today_date:
            reviewed_today_count += 1

        day_diff = (due_utc.date() - today_date).days
        in_relearn_window = (
            card.state in ("learning", "relearning")
            and (due_utc - t_now) <= timedelta(hours=1)
        )
        if due_utc <= t_now or day_diff <= 0 or in_relearn_window:
            forecast_counts[0] += 1
            r_pct = card_retrievability_pct(card, now=t_now)
            due_entries.append((due_utc, r_pct, card, item))
        elif 1 <= day_diff < 7:
            forecast_counts[day_diff] += 1

    # Prioritize overdue cards and lowest retrievability first
    due_entries.sort(key=lambda entry: (entry[0], entry[1]))
    total_due_uncapped = len(due_entries)
    selected_due = due_entries[:daily_cap]

    due_cards: list[dict[str, Any]] = []
    for due_utc, r_pct, card, item in selected_due:
        due_cards.append(
            {
                "study_item_id": item.id,
                "title": item.title,
                "stem": item.stem,
                "subject": item.subject,
                "item_type": item.item_type,
                "confirmed_answer": item.confirmed_answer or item.ai_suggested_answer,
                "explanation": item.explanation,
                "retrievability_pct": r_pct,
                "stability": round(card.stability, 2),
                "difficulty": round(card.difficulty, 2),
                "state": card.state,
                "reps": card.reps,
                "lapses": card.lapses,
                "due_at": due_utc.isoformat(),
                "preview_days": preview_intervals(card, goal=goal, now=t_now),
            }
        )

    forecast_7d = [
        {
            "date": (today_date + timedelta(days=offset)).isoformat(),
            "day_offset": offset,
            "count": forecast_counts[offset],
        }
        for offset in range(7)
    ]

    return {
        "goal": goal_dict,
        "due_count": len(due_cards),
        "total_due_uncapped": total_due_uncapped,
        "total_cards": len(rows),
        "reviewed_today_count": reviewed_today_count,
        "due_cards": due_cards,
        "forecast_7d": forecast_7d,
    }


async def submit_fsrs_review(
    db: AsyncSession,
    user: User,
    study_item_id: str,
    rating: int,
    now: datetime | None = None,
) -> dict[str, Any]:
    """Apply FSRS-5 review transition + exam countdown sprint compression."""
    if rating not in (1, 2, 3, 4):
        raise HTTPException(
            status_code=422, detail="rating 必须为 1(重来)、2(困难)、3(良好) 或 4(简单)"
        )

    t_now = _ensure_utc(now) or _utcnow()

    item_res = await db.execute(
        select(StudyItem).where(
            and_(
                StudyItem.id == study_item_id,
                StudyItem.user_id == user.id,
                StudyItem.deleted_at.is_(None),
            )
        )
    )
    item = item_res.scalar_one_or_none()
    if item is None:
        raise HTTPException(status_code=404, detail="未找到该学习条目")

    card_res = await db.execute(
        select(FsrsCard).where(
            and_(
                FsrsCard.user_id == user.id,
                FsrsCard.study_item_id == study_item_id,
            )
        )
    )
    card = card_res.scalar_one_or_none()
    if card is None:
        card = FsrsCard(
            user_id=user.id,
            study_item_id=study_item_id,
            state="new",
            due_at=t_now,
        )
        db.add(card)
        await db.flush()

    goal = await get_user_goal(db, user.id)
    tr = compute_review_transition(card, rating, goal=goal, now=t_now)

    card.stability = tr.stability
    card.difficulty = tr.difficulty
    card.elapsed_days = tr.elapsed_days
    card.scheduled_days = tr.scheduled_days
    card.reps = tr.reps
    card.lapses = tr.lapses
    card.state = tr.state
    card.last_review_at = tr.last_review_at
    card.due_at = tr.due_at
    card.updated_at = t_now

    await db.commit()
    await db.refresh(card)

    return {
        "study_item_id": study_item_id,
        "rating": rating,
        "state": card.state,
        "stability": card.stability,
        "difficulty": card.difficulty,
        "elapsed_days": card.elapsed_days,
        "scheduled_days": card.scheduled_days,
        "reps": card.reps,
        "lapses": card.lapses,
        "retrievability_pct": card_retrievability_pct(card, now=t_now),
        "last_review_at": _ensure_utc(card.last_review_at).isoformat()
        if card.last_review_at
        else None,
        "due_at": (_ensure_utc(card.due_at) or t_now).isoformat(),
        "sprint_compressed": tr.sprint_compressed,
        "preview_days": preview_intervals(card, goal=goal, now=t_now),
    }
