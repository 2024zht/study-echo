from datetime import datetime, timezone
from typing import Any

from fastapi import HTTPException, status
from sqlalchemy import and_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import SourceAsset, StudyItem, User, new_id
from app.providers.base import VisionOCRProvider
from app.storage.local_storage import LocalStorage


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def serialize_asset(asset: SourceAsset) -> dict[str, Any]:
    return {
        "id": asset.id,
        "asset_type": asset.asset_type,
        "original_filename": asset.original_filename,
        "mime_type": asset.mime_type,
        "sha256": asset.sha256,
        "remote_key": asset.remote_key,
        "raw_url": asset.raw_url,
        "raw_text": asset.raw_text,
        "ocr_status": asset.ocr_status,
        "ocr_attempt_count": asset.ocr_attempt_count,
        "error_message": asset.error_message,
        "duplicate_of_id": asset.duplicate_of_id,
        "created_at": asset.created_at.isoformat(),
        "updated_at": asset.updated_at.isoformat(),
    }


def serialize_item(item: StudyItem) -> dict[str, Any]:
    return {
        "id": item.id,
        "item_type": item.item_type,
        "source_asset_id": item.source_asset_id,
        "parent_item_id": item.parent_item_id,
        "source_anchor": item.source_anchor_json,
        "source_status": item.source_status,
        "title": item.title,
        "stem": item.stem,
        "options": item.options_json or [],
        "question_type": item.question_type,
        "confirmed_answer": item.confirmed_answer,
        "ai_suggested_answer": item.ai_suggested_answer,
        "explanation": item.explanation,
        "personal_note": item.personal_note,
        "uncertain_spans": item.uncertain_spans_json or [],
        "user_edited_fields": item.user_edited_fields_json or [],
        "needs_visual": item.needs_visual,
        "spoken_script_override": item.spoken_script_override,
        "is_disputed": item.is_disputed,
        "dispute_reason": item.dispute_reason,
        "is_favorited": item.is_favorited,
        "subject": item.subject,
        "chapter": item.chapter,
        "tags": item.tags_json or [],
        "review_state": item.review_state,
        "content_version": item.content_version,
        "version": item.version,
        "deleted_at": item.deleted_at.isoformat() if item.deleted_at else None,
        "created_at": item.created_at.isoformat(),
        "updated_at": item.updated_at.isoformat(),
    }


async def find_duplicate_asset(
    db: AsyncSession, user_id: str, sha256: str
) -> SourceAsset | None:
    res = await db.execute(
        select(SourceAsset)
        .where(
            SourceAsset.user_id == user_id,
            SourceAsset.sha256 == sha256,
            SourceAsset.asset_type == "image",
        )
        .order_by(SourceAsset.created_at.desc())
        .limit(1)
    )
    return res.scalar_one_or_none()


async def create_image_asset(
    db: AsyncSession,
    storage: LocalStorage,
    user: User,
    data: bytes,
    filename: str | None,
    mime_type: str | None,
    force_save: bool = False,
) -> dict[str, Any]:
    digest = storage.sha256_bytes(data)
    existing = await find_duplicate_asset(db, user.id, digest)
    if existing is not None and not force_save:
        items_res = await db.execute(
            select(StudyItem).where(
                StudyItem.user_id == user.id,
                StudyItem.source_asset_id == existing.id,
                StudyItem.deleted_at.is_(None),
            )
        )
        existing_items = [serialize_item(i) for i in items_res.scalars().all()]
        # Only warn as duplicate when live (non-deleted) items still exist or OCR is actively pending/running.
        # If the user deleted all previously extracted items from this image, allow clean re-upload directly!
        if existing_items or existing.ocr_status in ("pending_ocr", "processing"):
            return {
                "duplicate_detected": True,
                "existing_asset": serialize_asset(existing),
                "existing_items": existing_items,
                "message": "检测到相同图片已保存，可查看已有内容或选择仍然保存。",
            }

    asset_id = new_id()
    ext = "png" if (mime_type or "").endswith("png") or (filename or "").lower().endswith(".png") else "jpg"
    key = storage.put_bytes(user.id, "assets", f"{asset_id}.{ext}", data)
    asset = SourceAsset(
        id=asset_id,
        user_id=user.id,
        asset_type="image",
        original_filename=filename or f"capture.{ext}",
        mime_type=mime_type or ("image/png" if ext == "png" else "image/jpeg"),
        sha256=digest,
        remote_key=key,
        ocr_status="pending_ocr",
        duplicate_of_id=existing.id if existing is not None else None,
    )
    db.add(asset)
    await db.commit()
    await db.refresh(asset)
    return {
        "duplicate_detected": False,
        "asset": serialize_asset(asset),
        "message": "原图已保存",
    }


async def create_link_or_text_asset(
    db: AsyncSession,
    user: User,
    asset_type: str,
    raw_url: str | None = None,
    raw_text: str | None = None,
    title: str | None = None,
    subject: str | None = None,
) -> dict[str, Any]:
    if asset_type == "link":
        if not raw_url:
            raise HTTPException(status_code=400, detail="请提供链接地址")
        asset = SourceAsset(
            id=new_id(),
            user_id=user.id,
            asset_type="link",
            raw_url=raw_url.strip(),
            raw_text=(raw_text or "").strip() or None,
            ocr_status="needs_screenshot",  # NEVER mark link-only as recognized
        )
        db.add(asset)
        await db.commit()
        await db.refresh(asset)
        return {
            "asset": serialize_asset(asset),
            "item": None,
            "message": "链接已保存，请补充题目截图后再执行识别。",
        }

    if not raw_text or not raw_text.strip():
        raise HTTPException(status_code=400, detail="请输入文字内容")

    asset = SourceAsset(
        id=new_id(),
        user_id=user.id,
        asset_type="text",
        raw_text=raw_text.strip(),
        ocr_status="ready",
    )
    db.add(asset)
    await db.flush()
    item = StudyItem(
        id=new_id(),
        user_id=user.id,
        item_type="knowledge_card",
        source_asset_id=asset.id,
        source_status="linked",
        title=title or raw_text.strip()[:24],
        stem=raw_text.strip(),
        subject=subject,
        review_state="ready",
    )
    db.add(item)
    await db.commit()
    await db.refresh(asset)
    await db.refresh(item)
    return {
        "asset": serialize_asset(asset),
        "item": serialize_item(item),
        "message": "文字已保存",
    }


async def run_ocr_idempotent(
    db: AsyncSession,
    storage: LocalStorage,
    ocr_provider: VisionOCRProvider,
    user: User,
    asset_id: str,
    custom_prompt: str | None = None,
) -> dict[str, Any]:
    """Run or retry OCR with row-level idempotency lock and user-edit protection (A02)."""
    res = await db.execute(
        select(SourceAsset).where(SourceAsset.id == asset_id, SourceAsset.user_id == user.id)
    )
    asset = res.scalar_one_or_none()
    if asset is None:
        raise HTTPException(status_code=404, detail="素材不存在")
    if asset.asset_type == "link":
        return {
            "asset": serialize_asset(asset),
            "items": [],
            "skipped": True,
            "message": "仅保存了链接，请先补充截图后再识别。",
        }
    if asset.asset_type != "image" or not asset.remote_key:
        raise HTTPException(status_code=400, detail="该素材不支持图片文字识别")

    # Atomic claim to prevent duplicate concurrent OCR retries
    claim = await db.execute(
        update(SourceAsset)
        .where(
            and_(
                SourceAsset.id == asset_id,
                SourceAsset.user_id == user.id,
                SourceAsset.ocr_in_progress.is_(False),
            )
        )
        .values(
            ocr_in_progress=True,
            ocr_status="processing",
            error_message=None,
            ocr_attempt_count=SourceAsset.ocr_attempt_count + 1,
            updated_at=_utcnow(),
        )
    )
    await db.commit()
    if claim.rowcount == 0:
        existing_items_res = await db.execute(
            select(StudyItem).where(
                StudyItem.user_id == user.id,
                StudyItem.source_asset_id == asset_id,
                StudyItem.deleted_at.is_(None),
            )
        )
        await db.refresh(asset)
        return {
            "asset": serialize_asset(asset),
            "items": [serialize_item(i) for i in existing_items_res.scalars().all()],
            "skipped": True,
            "message": "识别任务正在进行中，已忽略重复提交。",
        }

    try:
        image_bytes = storage.get_bytes(asset.remote_key)
        drafts = await ocr_provider.extract_from_image(
            image_bytes=image_bytes,
            mime_type=asset.mime_type or "image/jpeg",
            filename=asset.original_filename,
            custom_prompt=custom_prompt,
        )

        # Fetch existing non-deleted items for idempotent merge (NEVER duplicate on retry)
        existing_res = await db.execute(
            select(StudyItem)
            .where(
                StudyItem.user_id == user.id,
                StudyItem.source_asset_id == asset.id,
                StudyItem.deleted_at.is_(None),
            )
            .order_by(StudyItem.created_at.asc())
        )
        existing_items = list(existing_res.scalars().all())
        result_items: list[StudyItem] = []

        if existing_items:
            # Update existing items in place while strictly skipping user-edited fields
            for idx, item in enumerate(existing_items):
                if idx < len(drafts):
                    draft = drafts[idx]
                    edited = set(item.user_edited_fields_json or [])
                    changed_content = False
                    if "title" not in edited and draft.title:
                        item.title = draft.title
                    if "stem" not in edited:
                        if item.stem != draft.stem:
                            changed_content = True
                        item.stem = draft.stem
                    if "options" not in edited:
                        if item.options_json != draft.options:
                            changed_content = True
                        item.options_json = draft.options
                    if "question_type" not in edited and draft.question_type:
                        item.question_type = draft.question_type
                    if "ai_suggested_answer" not in edited and draft.ai_suggested_answer:
                        item.ai_suggested_answer = draft.ai_suggested_answer
                    if "explanation" not in edited and draft.explanation:
                        item.explanation = draft.explanation
                    if "subject" not in edited and draft.subject:
                        item.subject = draft.subject
                    if "tags" not in edited and draft.tags:
                        item.tags_json = draft.tags
                    if "needs_visual" not in edited:
                        item.needs_visual = draft.needs_visual
                    item.uncertain_spans_json = [s.model_dump() for s in draft.uncertain_spans]
                    if changed_content:
                        item.content_version += 1
                    item.version += 1
                result_items.append(item)
        else:
            for draft in drafts:
                item = StudyItem(
                    id=new_id(),
                    user_id=user.id,
                    item_type=draft.item_type,
                    source_asset_id=asset.id,
                    source_status="linked",
                    source_anchor_json={"crop_rect": draft.crop_rect} if draft.crop_rect else None,
                    title=draft.title,
                    stem=draft.stem,
                    options_json=draft.options,
                    question_type=draft.question_type,
                    confirmed_answer=None,  # Strict guard: NEVER populate from AI suggestion
                    ai_suggested_answer=draft.ai_suggested_answer,
                    explanation=draft.explanation,
                    uncertain_spans_json=[s.model_dump() for s in draft.uncertain_spans],
                    needs_visual=draft.needs_visual,
                    subject=draft.subject,
                    tags_json=draft.tags,
                    review_state="needs_review",
                )
                db.add(item)
                result_items.append(item)

        asset.ocr_status = "needs_review"
        asset.ocr_in_progress = False
        asset.error_message = None
        asset.updated_at = _utcnow()
        await db.commit()
        for it in result_items:
            await db.refresh(it)
        await db.refresh(asset)
        return {
            "asset": serialize_asset(asset),
            "items": [serialize_item(i) for i in result_items],
            "skipped": False,
            "message": f"识别完成，共提取 {len(result_items)} 条待校对内容。",
        }
    except Exception as exc:
        await db.rollback()
        # Preserve original image and any manually edited items, record failure state
        res2 = await db.execute(
            select(SourceAsset).where(SourceAsset.id == asset_id, SourceAsset.user_id == user.id)
        )
        failed_asset = res2.scalar_one_or_none()
        if failed_asset:
            failed_asset.ocr_status = "failed"
            failed_asset.ocr_in_progress = False
            failed_asset.error_message = str(exc)
            failed_asset.updated_at = _utcnow()
            await db.commit()
            await db.refresh(failed_asset)
            return {
                "asset": serialize_asset(failed_asset),
                "items": [],
                "skipped": False,
                "failed": True,
                "message": f"识别失败：{exc}",
            }
        raise HTTPException(status_code=500, detail=str(exc)) from exc


async def split_study_item(
    db: AsyncSession,
    user: User,
    item_id: str,
    parts: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Split a single item from a multi-question screenshot into multiple linked items (A01)."""
    if len(parts) < 2:
        raise HTTPException(status_code=400, detail="拆分至少需要两条子内容")
    res = await db.execute(
        select(StudyItem).where(
            StudyItem.id == item_id, StudyItem.user_id == user.id, StudyItem.deleted_at.is_(None)
        )
    )
    origin = res.scalar_one_or_none()
    if origin is None:
        raise HTTPException(status_code=404, detail="条目不存在")

    created: list[StudyItem] = []
    # Reuse origin for first part to keep existing links/history clean
    first = parts[0]
    origin.title = first.get("title", origin.title)
    origin.stem = first["stem"]
    origin.options_json = first.get("options", [])
    origin.question_type = first.get("question_type", origin.question_type)
    if first.get("crop_rect"):
        origin.source_anchor_json = {**(origin.source_anchor_json or {}), "crop_rect": first["crop_rect"]}
    origin.user_edited_fields_json = sorted(set((origin.user_edited_fields_json or []) + ["stem", "options"]))
    origin.content_version += 1
    origin.version += 1
    created.append(origin)

    for p in parts[1:]:
        anchor = {"crop_rect": p["crop_rect"]} if p.get("crop_rect") else origin.source_anchor_json
        new_item = StudyItem(
            id=new_id(),
            user_id=user.id,
            item_type=p.get("item_type", origin.item_type),
            source_asset_id=origin.source_asset_id,
            source_anchor_json=anchor,
            source_status=origin.source_status,
            title=p.get("title"),
            stem=p["stem"],
            options_json=p.get("options", []),
            question_type=p.get("question_type", origin.question_type),
            confirmed_answer=p.get("confirmed_answer"),
            ai_suggested_answer=p.get("ai_suggested_answer"),
            explanation=p.get("explanation"),
            subject=p.get("subject", origin.subject),
            chapter=p.get("chapter", origin.chapter),
            tags_json=p.get("tags", origin.tags_json or []),
            review_state="needs_review",
            user_edited_fields_json=["stem", "options"],
        )
        db.add(new_item)
        created.append(new_item)

    await db.commit()
    for it in created:
        await db.refresh(it)
    return [serialize_item(it) for it in created]


async def merge_study_items(
    db: AsyncSession,
    user: User,
    item_ids: list[str],
    merged_stem: str | None = None,
) -> dict[str, Any]:
    if len(item_ids) < 2:
        raise HTTPException(status_code=400, detail="合并至少需要两条内容")
    res = await db.execute(
        select(StudyItem).where(
            StudyItem.id.in_(item_ids),
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    items = list(res.scalars().all())
    if len(items) < 2:
        raise HTTPException(status_code=404, detail="未找到足够的待合并条目")

    order_map = {iid: idx for idx, iid in enumerate(item_ids)}
    items.sort(key=lambda x: order_map.get(x.id, 999))
    primary = items[0]
    primary.stem = merged_stem or "\n\n".join(i.stem for i in items)
    primary.user_edited_fields_json = sorted(set((primary.user_edited_fields_json or []) + ["stem"]))
    primary.content_version += 1
    primary.version += 1

    now = _utcnow()
    for extra in items[1:]:
        extra.deleted_at = now
        extra.version += 1

    await db.commit()
    await db.refresh(primary)
    return serialize_item(primary)


async def update_study_item(
    db: AsyncSession,
    user: User,
    item_id: str,
    patch: dict[str, Any],
) -> dict[str, Any]:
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

    content_fields = {"title", "stem", "options", "confirmed_answer", "explanation", "spoken_script_override"}
    edited = set(item.user_edited_fields_json or [])
    bump_content = False

    field_map = {
        "options": "options_json",
        "tags": "tags_json",
        "source_anchor": "source_anchor_json",
    }
    allowed_fields = {
        "item_type",
        "title",
        "stem",
        "options",
        "question_type",
        "confirmed_answer",
        "explanation",
        "personal_note",
        "needs_visual",
        "spoken_script_override",
        "is_disputed",
        "dispute_reason",
        "is_favorited",
        "subject",
        "chapter",
        "tags",
        "review_state",
        "source_anchor",
    }

    for key, value in patch.items():
        if key not in allowed_fields:
            continue
        attr = field_map.get(key, key)
        old_val = getattr(item, attr)
        if old_val != value:
            setattr(item, attr, value)
            edited.add(key)
            if key in content_fields:
                bump_content = True

    if patch.get("confirm_ai_answer") and item.ai_suggested_answer and not item.confirmed_answer:
        item.confirmed_answer = item.ai_suggested_answer
        edited.add("confirmed_answer")
        bump_content = True

    item.user_edited_fields_json = sorted(edited)
    if bump_content:
        item.content_version += 1
    item.version += 1
    item.updated_at = _utcnow()

    # If editing a disputed item clears dispute, reactivate it
    if patch.get("is_disputed") is False:
        item.dispute_reason = None

    await db.commit()
    await db.refresh(item)
    return serialize_item(item)


async def create_manual_item(
    db: AsyncSession,
    user: User,
    data: dict[str, Any],
) -> dict[str, Any]:
    item = StudyItem(
        id=new_id(),
        user_id=user.id,
        item_type=data.get("item_type", "question"),
        source_status="manual",
        title=data.get("title"),
        stem=data["stem"],
        options_json=data.get("options", []),
        question_type=data.get("question_type"),
        confirmed_answer=data.get("confirmed_answer"),
        explanation=data.get("explanation"),
        personal_note=data.get("personal_note"),
        needs_visual=bool(data.get("needs_visual", False)),
        spoken_script_override=data.get("spoken_script_override"),
        subject=data.get("subject"),
        chapter=data.get("chapter"),
        tags_json=data.get("tags", []),
        review_state=data.get("review_state", "ready"),
        user_edited_fields_json=["stem"],
    )
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return serialize_item(item)
