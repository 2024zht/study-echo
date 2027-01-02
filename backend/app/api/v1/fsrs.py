from datetime import date

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services.fsrs_service import (
    get_fsrs_dashboard,
    submit_fsrs_review,
    upsert_user_goal,
)

router = APIRouter(prefix="/fsrs", tags=["fsrs"])


class GoalUpdateIn(BaseModel):
    exam_name: str | None = Field(default=None, max_length=120)
    exam_target_date: date | None = None
    daily_review_cap: int | None = Field(default=None, ge=1, le=500)
    sprint_mode: bool | None = None


class FsrsReviewIn(BaseModel):
    rating: int = Field(..., ge=1, le=4)


@router.get("/dashboard")
async def fsrs_dashboard(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await get_fsrs_dashboard(db, user)


@router.put("/goal")
async def update_fsrs_goal(
    payload: GoalUpdateIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await upsert_user_goal(
        db,
        user,
        exam_name=payload.exam_name,
        exam_target_date=payload.exam_target_date,
        update_target_date="exam_target_date" in payload.model_fields_set,
        daily_review_cap=payload.daily_review_cap,
        sprint_mode=payload.sprint_mode,
    )


@router.post("/review/{study_item_id}")
async def review_fsrs_card(
    study_item_id: str,
    payload: FsrsReviewIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await submit_fsrs_review(db, user, study_item_id, payload.rating)
