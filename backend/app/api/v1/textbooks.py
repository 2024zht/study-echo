from typing import Any

from fastapi import APIRouter, Depends, File, Form, HTTPException, Response, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import PdfAnnotation, StudyItem, Textbook, User, new_id, utcnow
from app.db.session import get_db
from app.providers.factory import get_question_gen_provider, resolve_user_api_key
from app.services.ocr_pipeline import serialize_item
from app.services.pdf_service import (
    delete_textbook,
    generate_questions_from_annotations,
    get_textbook_delete_impact,
    hit_test_selection,
    import_and_parse_pdf,
    serialize_annotation,
    serialize_textbook,
    update_annotation_and_flag_items,
)
from app.storage.local_storage import get_storage

router = APIRouter(prefix="/textbooks", tags=["textbooks"])


class HitTestIn(BaseModel):
    page_index: int = Field(ge=0)
    norm_rect: list[float] | None = None
    lasso_polygon: list[list[float]] | None = None
    excluded_block_ids: list[str] | None = None


class AnnotationCreateIn(BaseModel):
    page_index: int = Field(ge=0)
    kind: str = "highlight"  # highlight | lasso | freehand_note
    color_hex: str = "#F59E0B"
    norm_rects: list[list[float]] = Field(default_factory=list)
    ink_strokes: list[list[list[float]]] = Field(default_factory=list)
    extracted_text: str | None = None
    matched_block_ids: list[str] = Field(default_factory=list)
    excluded_block_ids: list[str] = Field(default_factory=list)
    note_text: str | None = None
    chapter_label: str | None = None


class GenerateQuestionsIn(BaseModel):
    annotation_ids: list[str]
    question_types: list[str] = Field(default_factory=lambda: ["single", "multi", "judge", "short_answer"])
    requested_count: int = Field(default=5, ge=1, le=20)
    difficulty: str = "medium"
    source_mode: str = Field(default="ai")  # ai | bank | hybrid
    bank_ids: list[str] | None = None


@router.get("")
async def list_textbooks(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(Textbook).where(Textbook.user_id == user.id).order_by(Textbook.updated_at.desc())
    )
    return {"textbooks": [serialize_textbook(t) for t in res.scalars().all()]}


@router.post("/import", status_code=201)
async def import_pdf(
    file: UploadFile = File(...),
    title: str | None = Form(None),
    subject: str | None = Form(None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="上传的 PDF 文件为空")
    storage = get_storage()
    return await import_and_parse_pdf(
        db=db,
        storage=storage,
        user=user,
        data=data,
        filename=file.filename or "textbook.pdf",
        title=title,
        subject=subject,
    )


@router.get("/{textbook_id}/file")
async def download_pdf(
    textbook_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    tb = res.scalar_one_or_none()
    if tb is None:
        raise HTTPException(status_code=404, detail="教材不存在")
    storage = get_storage()
    return Response(content=storage.get_bytes(tb.file_key), media_type="application/pdf")


@router.get("/{textbook_id}/layout")
async def get_layout_index(
    textbook_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    tb = res.scalar_one_or_none()
    if tb is None or not tb.page_layout_index_key:
        raise HTTPException(status_code=404, detail="教材版面索引不存在")
    storage = get_storage()
    return Response(
        content=storage.get_bytes(tb.page_layout_index_key),
        media_type="application/json",
    )


@router.post("/{textbook_id}/hit-test")
async def hit_test(
    textbook_id: str,
    payload: HitTestIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    storage = get_storage()
    return await hit_test_selection(
        db=db,
        storage=storage,
        user=user,
        textbook_id=textbook_id,
        page_index=payload.page_index,
        norm_rect=payload.norm_rect,
        lasso_polygon=payload.lasso_polygon,
        excluded_block_ids=payload.excluded_block_ids,
    )


@router.get("/{textbook_id}/annotations")
async def list_annotations(
    textbook_id: str,
    page_index: int | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    q = select(PdfAnnotation).where(
        PdfAnnotation.user_id == user.id,
        PdfAnnotation.textbook_id == textbook_id,
        PdfAnnotation.deleted_at.is_(None),
    )
    if page_index is not None:
        q = q.where(PdfAnnotation.page_index == page_index)
    q = q.order_by(PdfAnnotation.page_index.asc(), PdfAnnotation.created_at.asc())
    anns = list((await db.execute(q)).scalars().all())

    # Count historical questions linked to each annotation
    items_res = await db.execute(
        select(StudyItem).where(
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
    )
    q_counts: dict[str, int] = {}
    for it in items_res.scalars().all():
        anchor = it.source_anchor_json or {}
        if anchor.get("textbook_id") != textbook_id:
            continue
        linked_ids: set[str] = set()
        if anchor.get("annotation_id"):
            linked_ids.add(str(anchor["annotation_id"]))
        for aid in anchor.get("source_annotation_ids") or []:
            linked_ids.add(str(aid))
        for aid in linked_ids:
            q_counts[aid] = q_counts.get(aid, 0) + 1

    out = []
    for a in anns:
        d = serialize_annotation(a)
        d["question_count"] = q_counts.get(a.id, 0)
        out.append(d)
    return {"annotations": out}


@router.get("/{textbook_id}/questions")
async def list_textbook_questions(
    textbook_id: str,
    annotation_id: str | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """Return persisted historical questions generated/matched for this textbook (optionally filtered by one highlight)."""
    res = await db.execute(
        select(StudyItem)
        .where(
            StudyItem.user_id == user.id,
            StudyItem.deleted_at.is_(None),
        )
        .order_by(StudyItem.created_at.desc())
    )
    matched: list[dict[str, Any]] = []
    for it in res.scalars().all():
        anchor = it.source_anchor_json or {}
        if anchor.get("textbook_id") != textbook_id:
            continue
        if annotation_id:
            primary = str(anchor.get("annotation_id") or "")
            others = [str(x) for x in (anchor.get("source_annotation_ids") or [])]
            if annotation_id != primary and annotation_id not in others:
                continue
        matched.append(serialize_item(it))
    return {"questions": matched, "count": len(matched)}


@router.delete("/annotations/{annotation_id}")
async def delete_annotation(
    annotation_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(PdfAnnotation).where(
            PdfAnnotation.id == annotation_id,
            PdfAnnotation.user_id == user.id,
            PdfAnnotation.deleted_at.is_(None),
        )
    )
    ann = res.scalar_one_or_none()
    if ann is None:
        raise HTTPException(status_code=404, detail="标注不存在")
    ann.deleted_at = utcnow()
    ann.version += 1
    await db.commit()
    return {"deleted_annotation_id": annotation_id}


@router.patch("/{textbook_id}/progress")
async def update_reading_progress(
    textbook_id: str,
    payload: dict[str, Any],
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    tb = res.scalar_one_or_none()
    if tb is None:
        raise HTTPException(status_code=404, detail="教材不存在")
    if "last_page_index" in payload:
        tb.last_page_index = max(0, int(payload["last_page_index"]))
        tb.version += 1
        await db.commit()
    return {"id": tb.id, "last_page_index": tb.last_page_index}


@router.post("/{textbook_id}/annotations", status_code=201)
async def create_annotation(
    textbook_id: str,
    payload: AnnotationCreateIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    tb_res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    if tb_res.scalar_one_or_none() is None:
        raise HTTPException(status_code=404, detail="教材不存在")

    ann = PdfAnnotation(
        id=new_id(),
        user_id=user.id,
        textbook_id=textbook_id,
        page_index=payload.page_index,
        kind=payload.kind,
        color_hex=payload.color_hex,
        norm_rects_json=payload.norm_rects,
        ink_strokes_json=payload.ink_strokes,
        extracted_text=payload.extracted_text,
        matched_block_ids_json=payload.matched_block_ids,
        excluded_block_ids_json=payload.excluded_block_ids,
        note_text=payload.note_text,
        chapter_label=payload.chapter_label,
    )
    db.add(ann)
    await db.commit()
    await db.refresh(ann)
    return serialize_annotation(ann)


@router.patch("/annotations/{annotation_id}")
async def patch_annotation(
    annotation_id: str,
    patch: dict[str, Any],
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await update_annotation_and_flag_items(db, user, annotation_id, patch)


@router.post("/{textbook_id}/generate-questions")
async def generate_questions(
    textbook_id: str,
    payload: GenerateQuestionsIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    source_mode = payload.source_mode if payload.source_mode in ("ai", "bank", "hybrid") else "ai"
    if source_mode in ("ai", "hybrid") and not user.cloud_ai_consent:
        raise HTTPException(
            status_code=403,
            detail="尚未授权云端 AI 出题，请先确认隐私说明。",
        )
    user_key = await resolve_user_api_key(db, user)
    qgen = get_question_gen_provider(
        api_key=user_key,
        require_live_key=(source_mode in ("ai", "hybrid")),
    )
    return await generate_questions_from_annotations(
        db=db,
        user=user,
        qgen_provider=qgen,
        textbook_id=textbook_id,
        annotation_ids=payload.annotation_ids,
        question_types=payload.question_types,
        requested_count=payload.requested_count,
        difficulty=payload.difficulty,
        source_mode=source_mode,
        bank_ids=payload.bank_ids,
    )


@router.get("/{textbook_id}/delete-impact")
async def delete_impact(
    textbook_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await get_textbook_delete_impact(db, user, textbook_id)


@router.delete("/{textbook_id}")
async def remove_textbook(
    textbook_id: str,
    keep_derived: bool = True,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    storage = get_storage()
    return await delete_textbook(db, storage, user, textbook_id, keep_derived=keep_derived)
