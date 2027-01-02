from fastapi import APIRouter, Body, Depends, File, Form, HTTPException, Response, UploadFile
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import SourceAsset, User
from app.db.session import get_db
from app.providers.factory import get_ocr_provider, resolve_user_api_key
from app.services.ocr_pipeline import (
    create_image_asset,
    create_link_or_text_asset,
    run_ocr_idempotent,
    serialize_asset,
)
from app.storage.local_storage import get_storage

router = APIRouter(prefix="/assets", tags=["assets"])


class TextOrLinkIn(BaseModel):
    asset_type: str  # "link" | "text"
    raw_url: str | None = None
    raw_text: str | None = None
    title: str | None = None
    subject: str | None = None


class RetryOcrIn(BaseModel):
    custom_prompt: str | None = None


@router.post("/upload-image")
async def upload_image(
    file: UploadFile = File(...),
    force_save: bool = Form(False),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="上传图片为空")
    storage = get_storage()
    return await create_image_asset(
        db=db,
        storage=storage,
        user=user,
        data=data,
        filename=file.filename,
        mime_type=file.content_type,
        force_save=force_save,
    )


@router.post("/capture")
async def capture_text_or_link(
    payload: TextOrLinkIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await create_link_or_text_asset(
        db=db,
        user=user,
        asset_type=payload.asset_type,
        raw_url=payload.raw_url,
        raw_text=payload.raw_text,
        title=payload.title,
        subject=payload.subject,
    )


@router.get("")
async def list_assets(
    ocr_status: str | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    q = select(SourceAsset).where(SourceAsset.user_id == user.id)
    if ocr_status:
        q = q.where(SourceAsset.ocr_status == ocr_status)
    q = q.order_by(SourceAsset.created_at.desc())
    res = await db.execute(q)
    return {"assets": [serialize_asset(a) for a in res.scalars().all()]}


@router.get("/{asset_id}/file")
async def get_asset_file(
    asset_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(SourceAsset).where(SourceAsset.id == asset_id, SourceAsset.user_id == user.id)
    )
    asset = res.scalar_one_or_none()
    if asset is None or not asset.remote_key:
        raise HTTPException(status_code=404, detail="原图不存在")
    storage = get_storage()
    data = storage.get_bytes(asset.remote_key)
    return Response(content=data, media_type=asset.mime_type or "image/jpeg")


@router.post("/{asset_id}/ocr/retry")
async def retry_ocr(
    asset_id: str,
    payload: RetryOcrIn | None = Body(default=None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if not user.cloud_ai_consent:
        raise HTTPException(
            status_code=403,
            detail="尚未授权云端图片识别，请先确认隐私说明（仍可手动录入内容）。",
        )
    storage = get_storage()
    user_key = await resolve_user_api_key(db, user)
    ocr = get_ocr_provider(api_key=user_key, require_live_key=True)
    return await run_ocr_idempotent(
        db=db,
        storage=storage,
        ocr_provider=ocr,
        user=user,
        asset_id=asset_id,
        custom_prompt=payload.custom_prompt if payload else None,
    )
