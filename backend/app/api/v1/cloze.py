from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field, model_validator
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services.cloze_service import (
    auto_generate_and_save,
    get_or_default_cloze,
    save_cloze,
)

router = APIRouter(prefix="/cloze", tags=["cloze"])


class OcclusionRectIn(BaseModel):
    id: str = Field(min_length=1, max_length=64)
    x: float = Field(ge=0.0, le=1.0)
    y: float = Field(ge=0.0, le=1.0)
    w: float = Field(gt=0.0, le=1.0)
    h: float = Field(gt=0.0, le=1.0)
    label: str | None = Field(default=None, max_length=120)

    @model_validator(mode="after")
    def _check_bounds(self) -> "OcclusionRectIn":
        if self.x + self.w > 1.0 + 1e-6:
            raise ValueError("x + w must be <= 1.0")
        if self.y + self.h > 1.0 + 1e-6:
            raise ValueError("y + h must be <= 1.0")
        return self


class SaveClozeIn(BaseModel):
    cloze_text: str | None = None
    occlusion_rects: list[OcclusionRectIn] | None = None


@router.get("/{item_id}")
async def get_cloze(
    item_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await get_or_default_cloze(db, user, item_id)


@router.post("/{item_id}/auto-generate")
async def auto_generate_cloze(
    item_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await auto_generate_and_save(db, user, item_id)


@router.put("/{item_id}")
async def put_cloze(
    item_id: str,
    payload: SaveClozeIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    rects = (
        [r.model_dump() for r in payload.occlusion_rects]
        if payload.occlusion_rects is not None
        else None
    )
    return await save_cloze(
        db,
        user,
        item_id,
        cloze_text=payload.cloze_text,
        occlusion_rects=rects,
    )
