from datetime import datetime, timedelta, timezone
from typing import Any

from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import AttemptRecord, ReviewSchedule, TelemetryEvent, User


ALLOWED_EVENT_NAMES = {
    "item_captured",
    "ocr_review_saved",
    "playlist_started",
    "playlist_completed",
    "playlist_item_skipped",
    "attempt_submitted",
    "continuity_prompt_accepted",
    "continuity_prompt_dismissed",
}


class TelemetryEventIn(BaseModel):
    """Strict whitelist schema — rejects ANY extra/raw text fields (PRD Section 5)."""

    model_config = ConfigDict(extra="forbid")

    event_name: str
    item_id_hash: str | None = Field(default=None, max_length=64)
    device_platform: str | None = Field(default=None, max_length=32)
    duration_ms: int | None = Field(default=None, ge=0)
    is_correct: bool | None = None
    hint_viewed: bool | None = None
    continuity_success: bool | None = None
    edited_field_count: int | None = Field(default=None, ge=0)
    skip_reason: str | None = Field(default=None, max_length=64)


async def record_telemetry_event(
    db: AsyncSession, user: User, payload: TelemetryEventIn
) -> dict[str, Any]:
    if payload.event_name not in ALLOWED_EVENT_NAMES:
        raise ValueError(f"Unsupported event_name: {payload.event_name}")
    ev = TelemetryEvent(
        user_id=user.id,
        event_name=payload.event_name,
        item_id_hash=payload.item_id_hash,
        device_platform=payload.device_platform,
        duration_ms=payload.duration_ms,
        is_correct=payload.is_correct,
        hint_viewed=payload.hint_viewed,
        continuity_success=payload.continuity_success,
        edited_field_count=payload.edited_field_count,
        skip_reason=payload.skip_reason,
    )
    db.add(ev)
    await db.commit()
    return {"recorded": True, "event_name": ev.event_name}


async def compute_beta_metrics(db: AsyncSession, user: User) -> dict[str, Any]:
    """Compute core beta validation metrics from PRD Section 7."""
    ev_res = await db.execute(select(TelemetryEvent).where(TelemetryEvent.user_id == user.id))
    events = list(ev_res.scalars().all())

    captured_ids = {e.item_id_hash for e in events if e.event_name == "item_captured" and e.item_id_hash}
    reviewed_ids = {
        e.item_id_hash
        for e in events
        if e.event_name in ("playlist_completed", "attempt_submitted") and e.item_id_hash
    }
    rev_rate = (len(captured_ids & reviewed_ids) / len(captured_ids)) if captured_ids else 0.0

    cont_events = [e for e in events if e.event_name == "continuity_prompt_accepted"]
    cont_rate = (
        sum(1 for e in cont_events if e.continuity_success) / len(cont_events)
        if cont_events
        else 0.0
    )

    sched_res = await db.execute(select(ReviewSchedule).where(ReviewSchedule.user_id == user.id))
    schedules = list(sched_res.scalars().all())
    next_day_rate = (
        sum(1 for s in schedules if s.completed_at is not None) / len(schedules)
        if schedules
        else 0.0
    )

    # Delayed redo accuracy (>=24h after first wrong, no hint)
    att_res = await db.execute(
        select(AttemptRecord)
        .where(AttemptRecord.user_id == user.id, AttemptRecord.is_skipped.is_(False))
        .order_by(AttemptRecord.created_at.asc())
    )
    by_item: dict[str, list[AttemptRecord]] = {}
    for a in att_res.scalars().all():
        by_item.setdefault(a.study_item_id, []).append(a)

    delayed_total = 0
    delayed_correct = 0
    for records in by_item.values():
        first_wrong = next((r for r in records if r.is_correct is False), None)
        if not first_wrong:
            continue
        cutoff = first_wrong.created_at + timedelta(hours=24)
        later = next(
            (r for r in records if r.created_at >= cutoff and not r.hint_viewed and r.is_correct is not None),
            None,
        )
        if later is not None:
            delayed_total += 1
            if later.is_correct:
                delayed_correct += 1

    return {
        "computed_at": datetime.now(timezone.utc).isoformat(),
        "seven_day_review_conversion_rate": round(rev_rate, 4),
        "next_day_practice_completion_rate": round(next_day_rate, 4),
        "delayed_redo_accuracy": round(delayed_correct / delayed_total, 4) if delayed_total else 0.0,
        "continuity_success_rate": round(cont_rate, 4),
        "total_events": len(events),
    }
