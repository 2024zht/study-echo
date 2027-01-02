from datetime import datetime, timezone
import io
from typing import Any, Literal

from fastapi import APIRouter, Depends, HTTPException, Response
from PIL import Image, ImageOps
from pydantic import BaseModel, Field
from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import get_settings
from app.core.security import get_current_user
from app.db.models import SourceAsset, StudyItem, User
from app.db.session import get_db
from app.providers.factory import MISSING_USER_KEY_MSG, resolve_user_api_key
from app.providers.openai_compat import revise_formula_with_ai
from app.services.crop_snap_service import (
    get_or_extract_ocr_lines,
    snap_crop_rect_to_ocr_lines,
)
from app.services.ocr_pipeline import (
    create_manual_item,
    merge_study_items,
    serialize_item,
    split_study_item,
    update_study_item,
)
from app.storage.local_storage import get_storage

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


class BatchDeleteIn(BaseModel):
    item_ids: list[str] = Field(min_length=1)


class AiEditFormulaIn(BaseModel):
    field: Literal["stem", "options", "explanation", "confirmed_answer"] = "stem"
    option_index: int | None = None
    current_text: str | None = None
    target_formula: str | None = None
    instruction: str = Field(min_length=1, max_length=500)
    use_source_image: bool = False
    apply: bool = False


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


@router.post("/batch-delete")
async def batch_delete_items(
    payload: BatchDeleteIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    ids = [i.strip() for i in payload.item_ids if i and i.strip()]
    if not ids:
        return {"deleted_count": 0, "deleted_ids": []}
    res = await db.execute(
        select(StudyItem).where(
            StudyItem.id.in_(ids),
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    rows = list(res.scalars().all())
    now = datetime.now(timezone.utc)
    deleted_ids: list[str] = []
    for item in rows:
        item.deleted_at = now
        item.version += 1
        item.updated_at = now
        deleted_ids.append(item.id)
    await db.commit()
    return {"deleted_count": len(deleted_ids), "deleted_ids": deleted_ids}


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


@router.delete("/{item_id}")
async def delete_item(
    item_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(StudyItem).where(
            StudyItem.id == item_id,
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    item = res.scalar_one_or_none()
    if item is None:
        raise HTTPException(status_code=404, detail="条目不存在")
    now = datetime.now(timezone.utc)
    item.deleted_at = now
    item.version += 1
    item.updated_at = now
    await db.commit()
    return {"deleted": True, "id": item_id}


@router.get("/{item_id}/crop-image")
async def get_item_crop_image(
    item_id: str,
    full: bool = False,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """Return a clean cropped JPEG of just this question from its original photo (or full image)."""
    res = await db.execute(
        select(StudyItem).where(
            StudyItem.id == item_id,
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    item = res.scalar_one_or_none()
    if item is None:
        raise HTTPException(status_code=404, detail="条目不存在")
    if not item.source_asset_id:
        raise HTTPException(status_code=404, detail="该条目没有关联原图")

    asset_res = await db.execute(
        select(SourceAsset).where(
            SourceAsset.id == item.source_asset_id,
            SourceAsset.user_id == user.id,
        )
    )
    asset = asset_res.scalar_one_or_none()
    if asset is None or not asset.remote_key:
        raise HTTPException(status_code=404, detail="原图文件不存在")

    raw_bytes = get_storage().get_bytes(asset.remote_key)
    if full:
        return Response(content=raw_bytes, media_type=asset.mime_type or "image/jpeg")

    anchor = item.source_anchor_json or {}
    fallback_rect = anchor.get("crop_rect") if isinstance(anchor.get("crop_rect"), list) else None

    # Snap tightly to exact printed text lines via cached local RapidOCR (0 tokens, <5ms cached)
    cache_path = get_storage().get_path(asset.remote_key).with_suffix(".ocr_lines.json")
    ocr_lines = get_or_extract_ocr_lines(asset.id, raw_bytes, cache_path=cache_path)
    rect = snap_crop_rect_to_ocr_lines(
        stem=item.stem or "",
        options=list(item.options_json or []),
        ocr_lines=ocr_lines,
        fallback_rect=fallback_rect,
    )
    if not (isinstance(rect, list) and len(rect) == 4):
        return Response(content=raw_bytes, media_type=asset.mime_type or "image/jpeg")

    try:
        x0, y0, x1, y1 = [float(v) for v in rect]
        if x0 > x1:
            x0, x1 = x1, x0
        if y0 > y1:
            y0, y1 = y1, y0
        if (x1 - x0) < 0.04 or (y1 - y0) < 0.02:
            return Response(content=raw_bytes, media_type=asset.mime_type or "image/jpeg")

        if rect is fallback_rect:
            x0 = max(0.0, x0 - 0.04)
            y0 = max(0.0, y0 - 0.025)
            x1 = min(1.0, max(x1 + 0.06, 0.96 if (x1 - x0) > 0.45 else x1 + 0.06))
            y1 = min(1.0, y1 + 0.025)

        with Image.open(io.BytesIO(raw_bytes)) as im:
            im = ImageOps.exif_transpose(im).convert("RGB")
            w, h = im.size
            box = (
                int(round(x0 * w)),
                int(round(y0 * h)),
                max(int(round(x0 * w)) + 16, int(round(x1 * w))),
                max(int(round(y0 * h)) + 16, int(round(y1 * h))),
            )
            cropped = im.crop(box)
            out = io.BytesIO()
            cropped.save(out, format="JPEG", quality=90, optimize=True)
            return Response(content=out.getvalue(), media_type="image/jpeg")
    except Exception:
        return Response(content=raw_bytes, media_type=asset.mime_type or "image/jpeg")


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


@router.post("/{item_id}/ai-edit-formula")
async def ai_edit_formula(
    item_id: str,
    payload: AiEditFormulaIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(StudyItem).where(
            StudyItem.id == item_id,
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    item = res.scalar_one_or_none()
    if item is None:
        raise HTTPException(status_code=404, detail="条目不存在")

    options = list(item.options_json or [])
    if payload.current_text is not None:
        base_text = payload.current_text
    elif payload.field == "options":
        if payload.option_index is None or not (0 <= payload.option_index < len(options)):
            raise HTTPException(status_code=400, detail="请指定有效的选项索引")
        base_text = options[payload.option_index]
    elif payload.field == "explanation":
        base_text = item.explanation or ""
    elif payload.field == "confirmed_answer":
        base_text = item.confirmed_answer or item.ai_suggested_answer or ""
    else:
        base_text = item.stem or ""

    source_image_bytes: bytes | None = None
    source_mime_type = "image/jpeg"
    if payload.use_source_image and item.source_asset_id:
        asset_res = await db.execute(
            select(SourceAsset).where(
                SourceAsset.id == item.source_asset_id,
                SourceAsset.user_id == user.id,
            )
        )
        asset = asset_res.scalar_one_or_none()
        if asset and asset.remote_key:
            try:
                source_image_bytes = get_storage().get_bytes(asset.remote_key)
                source_mime_type = asset.mime_type or "image/jpeg"
            except Exception:
                source_image_bytes = None

    settings = get_settings()
    user_key = await resolve_user_api_key(db, user, settings)
    if settings.provider_mode == "live" and not user_key:
        raise HTTPException(status_code=400, detail=MISSING_USER_KEY_MSG)
    eff_settings = (
        settings.model_copy(update={"vlm_api_key": user_key, "dashscope_api_key": user_key})
        if user_key
        else settings
    )
    result = await revise_formula_with_ai(
        eff_settings,
        text=base_text,
        instruction=payload.instruction,
        target_formula=payload.target_formula,
        field_name=payload.field,
        source_image_bytes=source_image_bytes,
        source_mime_type=source_mime_type,
    )

    updated_item = None
    if payload.apply:
        if payload.field == "options":
            if payload.option_index is None or not (0 <= payload.option_index < len(options)):
                raise HTTPException(status_code=400, detail="请指定有效的选项索引")
            options[payload.option_index] = result["revised_text"]
            patch = {"options": options}
        else:
            patch = {payload.field: result["revised_text"]}
        updated_item = await update_study_item(db, user, item_id, patch)

    return {
        **result,
        "field": payload.field,
        "option_index": payload.option_index,
        "applied": payload.apply,
        "item": updated_item,
    }
