"""API endpoints for zero-token local exam paper handwriting erasure."""

from __future__ import annotations

import io
import json
from pathlib import Path
from typing import Literal

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, Response, UploadFile
from PIL import Image, ImageOps
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import SourceAsset, StudyItem, User
from app.db.session import get_db
from app.services.crop_snap_service import (
    get_or_extract_ocr_lines,
    snap_crop_rect_to_ocr_lines,
)
from app.services.ink_eraser_service import EraseMode, erase_handwriting_bytes
from app.storage.local_storage import get_storage

router = APIRouter(prefix="/ink-eraser", tags=["ink-eraser"])


def _extract_item_region_bytes(
    *,
    asset: SourceAsset,
    item: StudyItem,
    raw_bytes: bytes,
    source_path: Path,
    full: bool,
) -> bytes:
    """Reuse StudyItem question crop logic from items.py / crop_snap_service.py."""
    if full:
        return raw_bytes

    anchor = item.source_anchor_json or {}
    fallback_rect = (
        anchor.get("crop_rect") if isinstance(anchor.get("crop_rect"), list) else None
    )

    cache_path = source_path.with_suffix(".ocr_lines.json")
    ocr_lines = get_or_extract_ocr_lines(asset.id, raw_bytes, cache_path=cache_path)
    rect = snap_crop_rect_to_ocr_lines(
        stem=item.stem or "",
        options=list(item.options_json or []),
        ocr_lines=ocr_lines,
        fallback_rect=fallback_rect,
    )
    if not (isinstance(rect, list) and len(rect) == 4):
        return raw_bytes

    try:
        x0, y0, x1, y1 = [float(v) for v in rect]
        if x0 > x1:
            x0, x1 = x1, x0
        if y0 > y1:
            y0, y1 = y1, y0
        if (x1 - x0) < 0.04 or (y1 - y0) < 0.02:
            return raw_bytes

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
            cropped.save(out, format="JPEG", quality=92, optimize=True)
            return out.getvalue()
    except Exception:
        return raw_bytes


def _clean_cache_paths(
    source_path: Path,
    *,
    item_id: str,
    item_version: int,
    full: bool,
    mode: EraseMode,
) -> tuple[Path, Path]:
    if full:
        base = f"{source_path.stem}.clean_full_{mode}"
    else:
        base = f"{source_path.stem}.clean_{item_id}_v{item_version}_{mode}"
    img_path = source_path.parent / f"{base}.jpg"
    meta_path = source_path.parent / f"{base}.meta.json"
    return img_path, meta_path


def _write_cache_atomic(img_path: Path, meta_path: Path, data: bytes, meta: dict) -> None:
    try:
        img_path.parent.mkdir(parents=True, exist_ok=True)
        tmp_img = img_path.with_suffix(img_path.suffix + ".tmp")
        tmp_img.write_bytes(data)
        tmp_img.replace(img_path)

        tmp_meta = meta_path.with_suffix(meta_path.suffix + ".tmp")
        tmp_meta.write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")
        tmp_meta.replace(meta_path)
    except Exception:
        pass


@router.get("/items/{item_id}/clean-image")
async def get_clean_item_image(
    item_id: str,
    full: bool = Query(default=False),
    mode: Literal["color_pen", "all_handwriting"] = Query(default="color_pen"),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """Return handwriting-erased JPEG of this question's crop (or full source image)."""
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

    storage = get_storage()
    source_path = storage.get_path(asset.remote_key)
    img_cache_path, meta_cache_path = _clean_cache_paths(
        source_path,
        item_id=item.id,
        item_version=item.version,
        full=full,
        mode=mode,
    )

    if img_cache_path.exists():
        try:
            cached_bytes = img_cache_path.read_bytes()
            erased_ratio = 0.0
            if meta_cache_path.exists():
                meta = json.loads(meta_cache_path.read_text(encoding="utf-8"))
                erased_ratio = float(meta.get("erased_pixel_ratio", 0.0))
            return Response(
                content=cached_bytes,
                media_type="image/jpeg",
                headers={
                    "X-Erased-Ratio": f"{erased_ratio:.4f}",
                    "X-Ink-Eraser-Mode": mode,
                    "X-Ink-Eraser-Cache": "hit",
                },
            )
        except Exception:
            pass

    try:
        raw_bytes = storage.get_bytes(asset.remote_key)
    except FileNotFoundError as exc:
        raise HTTPException(status_code=404, detail="原图文件不存在") from exc

    region_bytes = _extract_item_region_bytes(
        asset=asset,
        item=item,
        raw_bytes=raw_bytes,
        source_path=source_path,
        full=full,
    )

    try:
        result = erase_handwriting_bytes(region_bytes, mode=mode)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=f"图片处理失败: {exc}") from exc

    _write_cache_atomic(
        img_cache_path,
        meta_cache_path,
        result.image_bytes,
        result.metadata,
    )

    return Response(
        content=result.image_bytes,
        media_type="image/jpeg",
        headers={
            "X-Erased-Ratio": f"{result.erased_pixel_ratio:.4f}",
            "X-Ink-Eraser-Mode": result.mode,
            "X-Ink-Eraser-Cache": "miss",
        },
    )


@router.post("/clean-upload")
async def clean_uploaded_image(
    file: UploadFile = File(...),
    mode: Literal["color_pen", "all_handwriting"] = Form(default="color_pen"),
    _user: User = Depends(get_current_user),
):
    """Erase handwriting from an uploaded exam photo and return a clean JPEG."""
    raw_bytes = await file.read()
    if not raw_bytes:
        raise HTTPException(status_code=400, detail="上传图片为空")

    try:
        result = erase_handwriting_bytes(raw_bytes, mode=mode)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=f"无法解析上传图片: {exc}") from exc

    return Response(
        content=result.image_bytes,
        media_type="image/jpeg",
        headers={
            "X-Erased-Ratio": f"{result.erased_pixel_ratio:.4f}",
            "X-Ink-Eraser-Mode": result.mode,
        },
    )
