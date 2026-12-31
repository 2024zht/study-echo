from datetime import date

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services.mistake_service import (
    get_today_queue,
    postpone_schedule,
    schedule_tomorrow_practice,
)

router = APIRouter(prefix="/today", tags=["today"])


class TomorrowPracticeIn(BaseModel):
    study_item_id: str
    target_date: date | None = None
    reason: str = "tomorrow_practice"


class PostponeIn(BaseModel):
    study_item_id: str
    days: int = 1


@router.get("")
async def get_today(
    today_date: date | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await get_today_queue(db, user, today_date=today_date)


@router.post("/tomorrow-practice")
async def mark_tomorrow(
    payload: TomorrowPracticeIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await schedule_tomorrow_practice(
        db, user, payload.study_item_id, target_date=payload.target_date, reason=payload.reason
    )


@router.post("/postpone")
async def postpone(
    payload: PostponeIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await postpone_schedule(db, user, payload.study_item_id, days=payload.days)
