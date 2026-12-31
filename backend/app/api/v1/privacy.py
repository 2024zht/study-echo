from datetime import datetime, timezone

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services.privacy_service import (
    delete_account_permanently,
    export_user_data,
    get_account_delete_preview,
)
from app.storage.local_storage import get_storage

router = APIRouter(prefix="/privacy", tags=["privacy"])


class ConsentIn(BaseModel):
    cloud_ai_consent: bool


@router.post("/consent")
async def update_consent(
    payload: ConsentIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    user.cloud_ai_consent = payload.cloud_ai_consent
    user.cloud_consent_at = datetime.now(timezone.utc) if payload.cloud_ai_consent else None
    await db.commit()
    return {
        "cloud_ai_consent": user.cloud_ai_consent,
        "cloud_consent_at": user.cloud_consent_at.isoformat() if user.cloud_consent_at else None,
    }


@router.get("/export")
async def export_data(
    fmt: str = "json",
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await export_user_data(db, user, fmt=fmt)


@router.get("/delete-preview")
async def delete_preview(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await get_account_delete_preview(db, user)


@router.delete("/account")
async def delete_account(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    storage = get_storage()
    return await delete_account_permanently(db, storage, user)
