from datetime import date
from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import AttemptRecord, MistakeEntry, StudyItem, User
from app.db.session import get_db
from app.services.mistake_service import (
    add_manual_mistake,
    list_mistakes,
    serialize_mistake,
    submit_attempt,
    update_mistake_entry,
)

router = APIRouter(prefix="/mistakes", tags=["mistakes"])


class ManualMistakeIn(BaseModel):
    study_item_id: str
    mistake_reasons: list[str] = Field(default_factory=list)


class AttemptIn(BaseModel):
    study_item_id: str
    user_answer: str | None = None
    is_skipped: bool = False
    self_rating: str | None = None
    hint_viewed: bool = False
    source_origin: str = "mistake_redo"
    mistake_reasons: list[str] = Field(default_factory=list)
    device_id: str | None = None
    attempt_date: date | None = None


@router.get("")
async def get_mistakes(
    include_mastered: bool = False,
    subject: str | None = None,
    status: str | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return {
        "mistakes": await list_mistakes(
            db, user, include_mastered=include_mastered, subject=subject, status_filter=status
        )
    }


@router.post("/manual", status_code=201)
async def create_manual_mistake(
    payload: ManualMistakeIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await add_manual_mistake(db, user, payload.study_item_id, payload.mistake_reasons)


@router.post("/attempts", status_code=201)
async def create_attempt(
    payload: AttemptIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await submit_attempt(
        db=db,
        user=user,
        study_item_id=payload.study_item_id,
        user_answer=payload.user_answer,
        is_skipped=payload.is_skipped,
        self_rating=payload.self_rating,
        hint_viewed=payload.hint_viewed,
        source_origin=payload.source_origin,
        mistake_reasons=payload.mistake_reasons,
        device_id=payload.device_id,
        attempt_date=payload.attempt_date,
    )


@router.get("/{mistake_id}")
async def get_mistake_detail(
    mistake_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(MistakeEntry, StudyItem)
        .join(StudyItem, MistakeEntry.study_item_id == StudyItem.id)
        .where(MistakeEntry.id == mistake_id, MistakeEntry.user_id == user.id)
    )
    row = res.first()
    if row is None:
        raise HTTPException(status_code=404, detail="错题不存在")
    entry, item = row
    att_res = await db.execute(
        select(AttemptRecord)
        .where(
            AttemptRecord.user_id == user.id,
            AttemptRecord.study_item_id == item.id,
        )
        .order_by(AttemptRecord.created_at.desc())
    )
    return serialize_mistake(entry, item, list(att_res.scalars().all()))


@router.patch("/{mistake_id}")
async def patch_mistake(
    mistake_id: str,
    patch: dict[str, Any],
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await update_mistake_entry(db, user, mistake_id, patch)
