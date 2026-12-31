from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import StudyItem, User
from app.db.session import get_db
from app.services.ocr_pipeline import (
    create_manual_item,
    merge_study_items,
    serialize_item,
    split_study_item,
    update_study_item,
)

router = APIRouter(prefix="/items", tags=["items"])


class CreateItemIn(BaseModel):
    item_type: str = "question"
    title: str | None = None
    stem: str = Field(min_length=1)
    options: list[str] = Field(default_factory=list)
    question_type: str | None = None
    confirmed_answer: str | None = None
    explanation: str | None = None
    personal_note: str | None = None
    needs_visual: bool = False
    spoken_script_override: str | None = None
    subject: str | None = None
    chapter: str | None = None
    tags: list[str] = Field(default_factory=list)
    review_state: str = "ready"


class SplitIn(BaseModel):
    parts: list[dict[str, Any]]


class MergeIn(BaseModel):
    item_ids: list[str]
    merged_stem: str | None = None


@router.get("")
async def list_items(
    keyword: str | None = None,
    item_type: str | None = None,
    subject: str | None = None,
    chapter: str | None = None,
    tag: str | None = None,
    review_state: str | None = None,
    source_asset_id: str | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    q = select(StudyItem).where(StudyItem.user_id == user.id, StudyItem.deleted_at.is_(None))
    if item_type:
        q = q.where(StudyItem.item_type == item_type)
    if subject:
        q = q.where(StudyItem.subject == subject)
    if chapter:
        q = q.where(StudyItem.chapter == chapter)
    if review_state:
        q = q.where(StudyItem.review_state == review_state)
    if source_asset_id:
        q = q.where(StudyItem.source_asset_id == source_asset_id)
    if keyword:
        like = f"%{keyword}%"
        q = q.where(
            or_(
                StudyItem.stem.ilike(like),
                StudyItem.title.ilike(like),
                StudyItem.personal_note.ilike(like),
            )
        )
    q = q.order_by(StudyItem.updated_at.desc())
    res = await db.execute(q)
    items = list(res.scalars().all())
    if tag:
        items = [it for it in items if tag in (it.tags_json or [])]
    return {"items": [serialize_item(i) for i in items]}


@router.post("", status_code=201)
async def create_item(
    payload: CreateItemIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await create_manual_item(db, user, payload.model_dump())


@router.get("/{item_id}")
async def get_item(
    item_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(StudyItem).where(
            StudyItem.id == item_id, StudyItem.user_id == user.id, StudyItem.deleted_at.is_(None)
        )
    )
    item = res.scalar_one_or_none()
    if item is None:
        raise HTTPException(status_code=404, detail="条目不存在")
    return serialize_item(item)


@router.patch("/{item_id}")
async def patch_item(
    item_id: str,
    patch: dict[str, Any],
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await update_study_item(db, user, item_id, patch)


@router.post("/{item_id}/split")
async def split_item(
    item_id: str,
    payload: SplitIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    items = await split_study_item(db, user, item_id, payload.parts)
    return {"items": items}


@router.post("/merge")
async def merge_items(
    payload: MergeIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await merge_study_items(db, user, payload.item_ids, payload.merged_stem)


@router.post("/{item_id}/report-dispute")
async def report_dispute(
    item_id: str,
    body: dict[str, Any],
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await update_study_item(
        db,
        user,
        item_id,
        {"is_disputed": True, "dispute_reason": body.get("reason", "用户报告题目有误")},
    )
