from datetime import date, datetime, timedelta, timezone
from typing import Any

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import AttemptRecord, MistakeEntry, ReviewSchedule, StudyItem, User, new_id
from app.services.ocr_pipeline import serialize_item


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _normalize_answer(val: str | None) -> str:
    if not val:
        return ""
    s = val.strip().upper()
    if s in ("TRUE", "T", "对", "正确", "√"):
        return "A"
    if s in ("FALSE", "F", "错", "错误", "×"):
        return "B"
    if len(s) >= 2 and s[0] in ("A", "B", "C", "D", "E", "F") and s[1] in (".", "、", " "):
        return s[0]
    compact = s.replace(",", "").replace("，", "").replace("、", "").replace(" ", "")
    if compact and len(compact) <= 6 and all(c in ("A", "B", "C", "D", "E", "F") for c in compact):
        return "".join(sorted(set(compact)))
    return s


def _answers_match(user_ans: str | None, confirmed_ans: str | None) -> bool:
    u = _normalize_answer(user_ans)
    c = _normalize_answer(confirmed_ans)
    if not u or not c:
        return False
    return u == c


def _build_snapshot(item: StudyItem) -> dict[str, Any]:
    return {
        "title": item.title,
        "stem": item.stem,
        "options": item.options_json or [],
        "question_type": item.question_type,
        "confirmed_answer": item.confirmed_answer,
        "explanation": item.explanation,
        "source_anchor": item.source_anchor_json,
        "content_version": item.content_version,
    }


def serialize_mistake(entry: MistakeEntry, item: StudyItem | None = None, attempts: list[AttemptRecord] | None = None) -> dict[str, Any]:
    data: dict[str, Any] = {
        "id": entry.id,
        "study_item_id": entry.study_item_id,
        "mastery_status": entry.mastery_status,
        "suggested_mastered": entry.suggested_mastered,
        "error_count": entry.error_count,
        "mistake_reasons": entry.mistake_reasons_json or [],
        "independent_correct_dates": entry.independent_correct_dates_json or [],
        "is_archived_from_book": entry.is_archived_from_book,
        "last_wrong_at": entry.last_wrong_at.isoformat() if entry.last_wrong_at else None,
        "version": entry.version,
        "updated_at": entry.updated_at.isoformat(),
    }
    if item is not None:
        data["item"] = serialize_item(item)
    if attempts is not None:
        data["attempts"] = [serialize_attempt(a) for a in attempts]
    return data


def serialize_attempt(a: AttemptRecord) -> dict[str, Any]:
    return {
        "id": a.id,
        "study_item_id": a.study_item_id,
        "device_id": a.device_id,
        "item_snapshot": a.item_snapshot_json,
        "user_answer": a.user_answer,
        "is_skipped": a.is_skipped,
        "is_correct": a.is_correct,
        "self_rating": a.self_rating,
        "hint_viewed": a.hint_viewed,
        "source_origin": a.source_origin,
        "created_at": a.created_at.isoformat(),
    }


async def add_manual_mistake(
    db: AsyncSession,
    user: User,
    study_item_id: str,
    mistake_reasons: list[str] | None = None,
) -> dict[str, Any]:
    item_res = await db.execute(
        select(StudyItem).where(
            StudyItem.id == study_item_id,
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    item = item_res.scalar_one_or_none()
    if item is None:
        raise HTTPException(status_code=404, detail="题目不存在")

    m_res = await db.execute(
        select(MistakeEntry).where(
            MistakeEntry.user_id == user.id,
            MistakeEntry.study_item_id == study_item_id,
        )
    )
    entry = m_res.scalar_one_or_none()
    if entry is None:
        entry = MistakeEntry(
            id=new_id(),
            user_id=user.id,
            study_item_id=study_item_id,
            mastery_status="to_correct",
            error_count=0,  # Manual record may have zero attempt history
            mistake_reasons_json=mistake_reasons or [],
        )
        db.add(entry)
    else:
        entry.is_archived_from_book = False
        if mistake_reasons:
            entry.mistake_reasons_json = sorted(set((entry.mistake_reasons_json or []) + mistake_reasons))
        entry.version += 1

    await db.commit()
    await db.refresh(entry)
    return serialize_mistake(entry, item)


async def submit_attempt(
    db: AsyncSession,
    user: User,
    study_item_id: str,
    user_answer: str | None = None,
    is_skipped: bool = False,
    self_rating: str | None = None,  # mastered | partial | wrong (for short_answer)
    hint_viewed: bool = False,
    source_origin: str = "mistake_redo",
    mistake_reasons: list[str] | None = None,
    device_id: str | None = None,
    attempt_date: date | None = None,
) -> dict[str, Any]:
    """Record an attempt with strict guards: no grading on AI-suggested answers, no penalty on skip."""
    item_res = await db.execute(
        select(StudyItem).where(
            StudyItem.id == study_item_id,
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    item = item_res.scalar_one_or_none()
    if item is None:
        raise HTTPException(status_code=404, detail="题目不存在")

    if item.is_disputed:
        raise HTTPException(
            status_code=409,
            detail="该题已标记为存疑/有误，已暂停计分和复习调度，请修订确认后再练习。",
        )

    eff_date = attempt_date or date.today()
    is_correct: bool | None = None

    if not is_skipped:
        if item.question_type in ("single", "multi", "judge"):
            # STRICT GUARD: only confirmed_answer may be used for auto-grading
            if not item.confirmed_answer:
                raise HTTPException(
                    status_code=400,
                    detail="该题尚无用户确认的标准答案，不能自动判分（AI 建议答案仅供参考）。",
                )
            is_correct = _answers_match(user_answer, item.confirmed_answer)
        else:
            # short_answer relies on user self-rating
            if self_rating == "mastered":
                is_correct = True
            elif self_rating in ("wrong", "partial"):
                is_correct = False

    attempt = AttemptRecord(
        id=new_id(),
        user_id=user.id,
        study_item_id=item.id,
        device_id=device_id,
        item_snapshot_json=_build_snapshot(item),
        user_answer=user_answer,
        is_skipped=is_skipped,
        is_correct=is_correct,
        self_rating=self_rating,
        hint_viewed=hint_viewed,
        source_origin=source_origin,
        created_at=_utcnow(),
    )
    db.add(attempt)

    # Aggregate into single MistakeEntry per (user, study_item) (A03)
    m_res = await db.execute(
        select(MistakeEntry).where(
            MistakeEntry.user_id == user.id,
            MistakeEntry.study_item_id == item.id,
        )
    )
    entry = m_res.scalar_one_or_none()

    if not is_skipped and is_correct is False:
        if entry is None:
            entry = MistakeEntry(
                id=new_id(),
                user_id=user.id,
                study_item_id=item.id,
                mastery_status="to_correct",
                error_count=1,
                mistake_reasons_json=mistake_reasons or [],
                independent_correct_dates_json=[],
                last_wrong_at=_utcnow(),
            )
            db.add(entry)
        else:
            entry.is_archived_from_book = False
            entry.error_count += 1
            entry.mastery_status = "to_correct"
            entry.suggested_mastered = False
            entry.independent_correct_dates_json = []
            entry.last_wrong_at = _utcnow()
            if mistake_reasons:
                entry.mistake_reasons_json = sorted(set((entry.mistake_reasons_json or []) + mistake_reasons))
            entry.version += 1
    elif not is_skipped and is_correct is True and entry is not None:
        if not hint_viewed:
            dates = set(entry.independent_correct_dates_json or [])
            dates.add(eff_date.isoformat())
            entry.independent_correct_dates_json = sorted(dates)
            if len(dates) >= 2 and entry.mastery_status != "mastered":
                entry.suggested_mastered = True
        entry.version += 1

    # Mark matching ReviewSchedule complete when submitted (not skipped)
    if not is_skipped:
        sched_res = await db.execute(
            select(ReviewSchedule).where(
                ReviewSchedule.user_id == user.id,
                ReviewSchedule.study_item_id == item.id,
            )
        )
        sched = sched_res.scalar_one_or_none()
        if sched is not None and sched.completed_at is None:
            sched.completed_at = _utcnow()

    await db.commit()
    await db.refresh(attempt)
    if entry is not None:
        await db.refresh(entry)

    return {
        "attempt": serialize_attempt(attempt),
        "mistake_entry": serialize_mistake(entry) if entry is not None else None,
        "confirmed_answer": item.confirmed_answer if not is_skipped else None,
        "explanation": item.explanation if not is_skipped else None,
        "ai_suggested_answer": item.ai_suggested_answer if not is_skipped else None,
    }


async def update_mistake_entry(
    db: AsyncSession,
    user: User,
    mistake_id: str,
    patch: dict[str, Any],
) -> dict[str, Any]:
    res = await db.execute(
        select(MistakeEntry).where(MistakeEntry.id == mistake_id, MistakeEntry.user_id == user.id)
    )
    entry = res.scalar_one_or_none()
    if entry is None:
        raise HTTPException(status_code=404, detail="错题记录不存在")

    if patch.get("complete_correction"):
        if entry.mastery_status == "to_correct":
            entry.mastery_status = "to_consolidate"
    if "mastery_status" in patch and patch["mastery_status"] in ("to_correct", "to_consolidate", "mastered"):
        entry.mastery_status = patch["mastery_status"]
        if entry.mastery_status == "mastered":
            entry.suggested_mastered = False
    if "mistake_reasons" in patch and isinstance(patch["mistake_reasons"], list):
        entry.mistake_reasons_json = patch["mistake_reasons"]
    if "is_archived_from_book" in patch:
        # Removing from mistake book NEVER deletes attempt history
        entry.is_archived_from_book = bool(patch["is_archived_from_book"])

    entry.version += 1
    entry.updated_at = _utcnow()
    await db.commit()
    await db.refresh(entry)
    return serialize_mistake(entry)


async def list_mistakes(
    db: AsyncSession,
    user: User,
    include_mastered: bool = False,
    subject: str | None = None,
    status_filter: str | None = None,
) -> list[dict[str, Any]]:
    q = (
        select(MistakeEntry, StudyItem)
        .join(StudyItem, MistakeEntry.study_item_id == StudyItem.id)
        .where(
            MistakeEntry.user_id == user.id,
            MistakeEntry.is_archived_from_book.is_(False),
            StudyItem.deleted_at.is_(None),
        )
    )
    if status_filter:
        q = q.where(MistakeEntry.mastery_status == status_filter)
    elif not include_mastered:
        q = q.where(MistakeEntry.mastery_status != "mastered")
    if subject:
        q = q.where(StudyItem.subject == subject)

    q = q.order_by(MistakeEntry.updated_at.desc())
    res = await db.execute(q)
    return [serialize_mistake(entry, item) for entry, item in res.all()]


async def schedule_tomorrow_practice(
    db: AsyncSession,
    user: User,
    study_item_id: str,
    target_date: date | None = None,
    reason: str = "tomorrow_practice",
) -> dict[str, Any]:
    item_res = await db.execute(
        select(StudyItem).where(
            StudyItem.id == study_item_id,
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    if item_res.scalar_one_or_none() is None:
        raise HTTPException(status_code=404, detail="条目不存在")

    due = target_date or (date.today() + timedelta(days=1))
    res = await db.execute(
        select(ReviewSchedule).where(
            ReviewSchedule.user_id == user.id,
            ReviewSchedule.study_item_id == study_item_id,
        )
    )
    sched = res.scalar_one_or_none()
    if sched is None:
        sched = ReviewSchedule(
            id=new_id(),
            user_id=user.id,
            study_item_id=study_item_id,
            due_date=due,
            reason=reason,
        )
        db.add(sched)
    else:
        sched.due_date = due
        sched.reason = reason
        sched.completed_at = None
        sched.updated_at = _utcnow()
    await db.commit()
    await db.refresh(sched)
    return {
        "id": sched.id,
        "study_item_id": sched.study_item_id,
        "due_date": sched.due_date.isoformat(),
        "reason": sched.reason,
        "postponed_count": sched.postponed_count,
    }


async def postpone_schedule(db: AsyncSession, user: User, study_item_id: str, days: int = 1) -> dict[str, Any]:
    res = await db.execute(
        select(ReviewSchedule).where(
            ReviewSchedule.user_id == user.id,
            ReviewSchedule.study_item_id == study_item_id,
        )
    )
    sched = res.scalar_one_or_none()
    new_due = date.today() + timedelta(days=max(1, days))
    if sched is None:
        sched = ReviewSchedule(
            id=new_id(),
            user_id=user.id,
            study_item_id=study_item_id,
            due_date=new_due,
            reason="tomorrow_practice",
            postponed_count=1,
        )
        db.add(sched)
    else:
        sched.due_date = new_due
        sched.postponed_count += 1
        sched.completed_at = None
        sched.updated_at = _utcnow()
    await db.commit()
    await db.refresh(sched)
    return {
        "id": sched.id,
        "study_item_id": sched.study_item_id,
        "due_date": sched.due_date.isoformat(),
        "postponed_count": sched.postponed_count,
    }


async def get_today_queue(
    db: AsyncSession,
    user: User,
    today_date: date | None = None,
) -> dict[str, Any]:
    """Deduplicated Today home queue: tomorrow_practice due -> to_correct -> pending review."""
    today = today_date or date.today()
    seen_ids: set[str] = set()

    # 1. Due tomorrow_practice / spaced_review
    sched_res = await db.execute(
        select(ReviewSchedule, StudyItem)
        .join(StudyItem, ReviewSchedule.study_item_id == StudyItem.id)
        .where(
            ReviewSchedule.user_id == user.id,
            ReviewSchedule.due_date <= today,
            ReviewSchedule.completed_at.is_(None),
            StudyItem.deleted_at.is_(None),
            StudyItem.is_disputed.is_(False),
        )
        .order_by(ReviewSchedule.due_date.asc())
    )
    due_tomorrow: list[dict[str, Any]] = []
    for sched, item in sched_res.all():
        if item.id in seen_ids:
            continue
        seen_ids.add(item.id)
        due_tomorrow.append(
            {
                "study_item_id": item.id,
                "reason": sched.reason,
                "due_date": sched.due_date.isoformat(),
                "item": serialize_item(item),
            }
        )

    # 2. Unresolved mistakes (deduplicated against due_tomorrow)
    m_res = await db.execute(
        select(MistakeEntry, StudyItem)
        .join(StudyItem, MistakeEntry.study_item_id == StudyItem.id)
        .where(
            MistakeEntry.user_id == user.id,
            MistakeEntry.mastery_status == "to_correct",
            MistakeEntry.is_archived_from_book.is_(False),
            StudyItem.deleted_at.is_(None),
            StudyItem.is_disputed.is_(False),
        )
        .order_by(MistakeEntry.updated_at.desc())
    )
    to_correct: list[dict[str, Any]] = []
    for entry, item in m_res.all():
        if item.id in seen_ids:
            continue
        seen_ids.add(item.id)
        to_correct.append(serialize_mistake(entry, item))

    # 3. Pending OCR review items
    rev_res = await db.execute(
        select(StudyItem)
        .where(
            StudyItem.user_id == user.id,
            StudyItem.review_state == "needs_review",
            StudyItem.deleted_at.is_(None),
        )
        .order_by(StudyItem.created_at.desc())
    )
    pending_review: list[dict[str, Any]] = []
    for item in rev_res.scalars().all():
        if item.id in seen_ids:
            continue
        seen_ids.add(item.id)
        pending_review.append(serialize_item(item))

    return {
        "date": today.isoformat(),
        "due_tomorrow": due_tomorrow,
        "to_correct": to_correct,
        "pending_review": pending_review,
        "total_actionable": len(due_tomorrow) + len(to_correct) + len(pending_review),
    }
