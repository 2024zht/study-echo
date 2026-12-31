import json
from datetime import datetime, timezone
from typing import Any

import pymupdf as fitz  # PyMuPDF
from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import PdfAnnotation, StudyItem, Textbook, User, new_id
from app.providers.base import QuestionGenProvider
from app.services.ocr_pipeline import serialize_item
from app.storage.local_storage import LocalStorage


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _classify_block_role(norm_bbox: list[float], text: str, page_is_two_col: bool) -> tuple[str, int]:
    """Classify block role (header/footer/sidebar/body) and column index (0=left, 1=right)."""
    x0, y0, x1, y1 = norm_bbox
    cx = (x0 + x1) / 2.0
    width = x1 - x0

    if y1 <= 0.085:
        return "header", 0
    if y0 >= 0.915:
        return "footer", 0
    if (x1 <= 0.14 or x0 >= 0.86) and width < 0.16 and len(text.strip()) < 40:
        return "sidebar", (0 if cx < 0.5 else 1)

    if page_is_two_col:
        return "body", (0 if cx < 0.5 else 1)
    return "body", 0


def _detect_two_column(raw_blocks: list[tuple[float, float, float, float, str]], page_w: float) -> bool:
    left_count = 0
    right_count = 0
    for x0, _y0, x1, _y1, txt in raw_blocks:
        if len(txt.strip()) < 10:
            continue
        nx0, nx1 = x0 / page_w, x1 / page_w
        if nx1 <= 0.515:
            left_count += 1
        elif nx0 >= 0.485:
            right_count += 1
    return left_count >= 1 and right_count >= 1


def _rects_overlap(a: list[float], b: list[float]) -> bool:
    return not (a[2] <= b[0] or a[0] >= b[2] or a[3] <= b[1] or a[1] >= b[3])


def _point_in_polygon(px: float, py: float, poly: list[list[float]]) -> bool:
    inside = False
    n = len(poly)
    if n < 3:
        return False
    j = n - 1
    for i in range(n):
        xi, yi = poly[i][0], poly[i][1]
        xj, yj = poly[j][0], poly[j][1]
        intersect = ((yi > py) != (yj > py)) and (
            px < (xj - xi) * (py - yi) / ((yj - yi) or 1e-12) + xi
        )
        if intersect:
            inside = not inside
        j = i
    return inside


def _polygon_overlaps_rect(poly: list[list[float]], rect: list[float]) -> bool:
    xs = [p[0] for p in poly]
    ys = [p[1] for p in poly]
    poly_bbox = [min(xs), min(ys), max(xs), max(ys)]
    if not _rects_overlap(poly_bbox, rect):
        return False
    # Check rect corners & center inside polygon, or polygon vertices inside rect
    cx, cy = (rect[0] + rect[2]) / 2.0, (rect[1] + rect[3]) / 2.0
    sample_pts = [
        (cx, cy),
        (rect[0] + 0.01, rect[1] + 0.01),
        (rect[2] - 0.01, rect[1] + 0.01),
        (rect[0] + 0.01, rect[3] - 0.01),
        (rect[2] - 0.01, rect[3] - 0.01),
    ]
    if any(_point_in_polygon(px, py, poly) for px, py in sample_pts):
        return True
    for px, py in poly:
        if rect[0] <= px <= rect[2] and rect[1] <= py <= rect[3]:
            return True
    return False


def serialize_textbook(tb: Textbook) -> dict[str, Any]:
    return {
        "id": tb.id,
        "title": tb.title,
        "subject": tb.subject,
        "file_key": tb.file_key,
        "cover_key": tb.cover_key,
        "page_count": tb.page_count,
        "has_scanned_pages": tb.has_scanned_pages,
        "parse_status": tb.parse_status,
        "error_message": tb.error_message,
        "toc": tb.toc_json or [],
        "bookmarks": tb.bookmarks_json or [],
        "last_page_index": tb.last_page_index,
        "version": tb.version,
        "created_at": tb.created_at.isoformat(),
        "updated_at": tb.updated_at.isoformat(),
    }


def serialize_annotation(ann: PdfAnnotation) -> dict[str, Any]:
    return {
        "id": ann.id,
        "textbook_id": ann.textbook_id,
        "page_index": ann.page_index,
        "kind": ann.kind,
        "color_hex": ann.color_hex,
        "norm_rects": ann.norm_rects_json or [],
        "ink_strokes": ann.ink_strokes_json or [],
        "extracted_text": ann.extracted_text,
        "matched_block_ids": ann.matched_block_ids_json or [],
        "excluded_block_ids": ann.excluded_block_ids_json or [],
        "note_text": ann.note_text,
        "chapter_label": ann.chapter_label,
        "version": ann.version,
        "updated_at": ann.updated_at.isoformat(),
    }


async def import_and_parse_pdf(
    db: AsyncSession,
    storage: LocalStorage,
    user: User,
    data: bytes,
    filename: str,
    title: str | None = None,
    subject: str | None = None,
) -> dict[str, Any]:
    """Import PDF, detect encryption/corruption clearly, and build normalized 2-column layout index."""
    tb_id = new_id()
    file_key = storage.put_bytes(user.id, "textbooks", f"{tb_id}.pdf", data)

    try:
        doc = fitz.open(stream=data, filetype="pdf")
    except Exception as exc:
        storage.delete_key(file_key)
        raise HTTPException(
            status_code=400,
            detail=f"PDF 文件已损坏或格式不受支持，无法打开：{exc}",
        ) from exc

    if doc.needs_pass:
        doc.close()
        storage.delete_key(file_key)
        raise HTTPException(
            status_code=400,
            detail="该 PDF 受密码保护，暂不支持导入加密文件，请先解除密码后重试。",
        )

    pages_index: list[dict[str, Any]] = []
    has_scanned = False

    try:
        raw_toc = doc.get_toc() or []
        toc = [{"level": lvl, "title": t, "page_index": max(0, p - 1)} for lvl, t, p in raw_toc]

        for pno in range(len(doc)):
            page = doc[pno]
            pw = float(page.rect.width or 1.0)
            ph = float(page.rect.height or 1.0)
            raw_blocks = [
                (b[0], b[1], b[2], b[3], (b[4] or "").strip())
                for b in page.get_text("blocks")
                if len(b) >= 7 and b[6] == 0 and (b[4] or "").strip()
            ]
            is_two_col = _detect_two_column(raw_blocks, pw)
            blocks_out: list[dict[str, Any]] = []
            for b_idx, (x0, y0, x1, y1, txt) in enumerate(raw_blocks):
                norm_bbox = [
                    round(max(0.0, min(1.0, x0 / pw)), 5),
                    round(max(0.0, min(1.0, y0 / ph)), 5),
                    round(max(0.0, min(1.0, x1 / pw)), 5),
                    round(max(0.0, min(1.0, y1 / ph)), 5),
                ]
                role, col_id = _classify_block_role(norm_bbox, txt, is_two_col)
                blocks_out.append(
                    {
                        "block_id": f"p{pno}_b{b_idx}",
                        "column_id": col_id,
                        "role": role,
                        "norm_bbox": norm_bbox,
                        "text": txt,
                    }
                )
            # Sort body reading order: left col top-down, then right col top-down
            blocks_out.sort(key=lambda blk: (0 if blk["role"] == "header" else 2 if blk["role"] == "footer" else 1, blk["column_id"], blk["norm_bbox"][1]))
            is_scanned = len(blocks_out) == 0
            if is_scanned:
                has_scanned = True
            pages_index.append(
                {
                    "page_index": pno,
                    "width": pw,
                    "height": ph,
                    "is_two_column": is_two_col,
                    "is_scanned": is_scanned,
                    "blocks": blocks_out,
                }
            )
    finally:
        page_count = len(doc)
        doc.close()

    index_key = storage.put_bytes(
        user.id,
        "textbooks",
        f"{tb_id}_layout.json",
        json.dumps({"pages": pages_index}, ensure_ascii=False).encode("utf-8"),
    )

    tb = Textbook(
        id=tb_id,
        user_id=user.id,
        title=title or filename.removesuffix(".pdf"),
        subject=subject,
        file_key=file_key,
        page_layout_index_key=index_key,
        page_count=page_count,
        has_scanned_pages=has_scanned,
        parse_status="ready",
        toc_json=toc,
    )
    db.add(tb)
    await db.commit()
    await db.refresh(tb)
    return serialize_textbook(tb)


def _load_page_layout(storage: LocalStorage, tb: Textbook, page_index: int) -> dict[str, Any]:
    if not tb.page_layout_index_key or not storage.exists(tb.page_layout_index_key):
        raise HTTPException(status_code=404, detail="教材版面索引不存在")
    data = json.loads(storage.get_bytes(tb.page_layout_index_key).decode("utf-8"))
    pages = data.get("pages", [])
    if page_index < 0 or page_index >= len(pages):
        raise HTTPException(status_code=400, detail="页码超出范围")
    return pages[page_index]


async def hit_test_selection(
    db: AsyncSession,
    storage: LocalStorage,
    user: User,
    textbook_id: str,
    page_index: int,
    norm_rect: list[float] | None = None,
    lasso_polygon: list[list[float]] | None = None,
    excluded_block_ids: list[str] | None = None,
) -> dict[str, Any]:
    """Strict hit-test against normalized page blocks. NEVER falls back to full page (A09)."""
    tb_res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    tb = tb_res.scalar_one_or_none()
    if tb is None:
        raise HTTPException(status_code=404, detail="教材不存在")

    page = _load_page_layout(storage, tb, page_index)
    if page.get("is_scanned"):
        return {
            "is_scanned": True,
            "empty_hit": True,
            "matched_blocks": [],
            "excluded_by_default_ids": [],
            "extracted_text": "",
            "message": "当前页为扫描页，无法自动提取文字，请重新圈选或手动补录选段。",
        }

    excluded_set = set(excluded_block_ids or [])
    matched: list[dict[str, Any]] = []
    auto_excluded: list[str] = []

    for blk in page.get("blocks", []):
        bbox = blk["norm_bbox"]
        hit = False
        if lasso_polygon and len(lasso_polygon) >= 3:
            hit = _polygon_overlaps_rect(lasso_polygon, bbox)
        elif norm_rect and len(norm_rect) == 4:
            hit = _rects_overlap(norm_rect, bbox)
        if not hit:
            continue

        is_non_body = blk["role"] in ("header", "footer", "sidebar")
        if is_non_body:
            auto_excluded.append(blk["block_id"])
        is_excluded = (blk["block_id"] in excluded_set) or (
            is_non_body and excluded_block_ids is None
        )
        matched.append({**blk, "excluded": is_excluded})

    selected_texts = [b["text"] for b in matched if not b["excluded"]]
    if not selected_texts:
        return {
            "is_scanned": False,
            "empty_hit": True,
            "matched_blocks": matched,
            "excluded_by_default_ids": auto_excluded,
            "extracted_text": "",
            "message": "圈选区域未命中正文文字，请重新圈选或手动录入（不会擅自改用整页内容）。",
        }

    return {
        "is_scanned": False,
        "empty_hit": False,
        "matched_blocks": matched,
        "excluded_by_default_ids": auto_excluded,
        "extracted_text": "\n".join(selected_texts),
        "message": f"已命中 {len(selected_texts)} 个正文选段，可排除旁栏或页眉后确认。",
    }


async def generate_questions_from_annotations(
    db: AsyncSession,
    user: User,
    qgen_provider: QuestionGenProvider,
    textbook_id: str,
    annotation_ids: list[str],
    question_types: list[str],
    requested_count: int = 5,
    difficulty: str = "medium",
) -> dict[str, Any]:
    """Generate grounded questions strictly from selected annotations with shortfall honesty (A10)."""
    tb_res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    tb = tb_res.scalar_one_or_none()
    if tb is None:
        raise HTTPException(status_code=404, detail="教材不存在")

    ann_res = await db.execute(
        select(PdfAnnotation).where(
            PdfAnnotation.user_id == user.id,
            PdfAnnotation.textbook_id == textbook_id,
            PdfAnnotation.id.in_(annotation_ids),
            PdfAnnotation.deleted_at.is_(None),
        )
    )
    annotations = list(ann_res.scalars().all())
    if not annotations:
        raise HTTPException(status_code=400, detail="请至少选择一条包含文字的标注摘录")

    # Exclude freehand_note without extracted text
    excerpts = [
        {
            "annotation_id": a.id,
            "page_index": a.page_index,
            "text": (a.extracted_text or "").strip(),
            "book_title": tb.title,
        }
        for a in annotations
        if a.kind != "freehand_note" and (a.extracted_text or "").strip()
    ]
    if not excerpts:
        raise HTTPException(
            status_code=400,
            detail="所选标注中没有可用正文摘录（普通手写笔记默认仅作批注，请先确认文字摘录）。",
        )

    gen_result = await qgen_provider.generate_from_excerpts(
        excerpts=excerpts,
        question_types=question_types,
        requested_count=requested_count,
        difficulty=difficulty,
    )

    ann_map = {a.id: a for a in annotations}
    seen_stems: set[str] = set()
    saved_items: list[StudyItem] = []

    for q in gen_result.questions:
        norm_stem = q.stem.strip()
        if not norm_stem or norm_stem in seen_stems:
            continue
        if q.evidence_annotation_id not in ann_map:
            continue
        seen_stems.add(norm_stem)
        ann = ann_map[q.evidence_annotation_id]
        item = StudyItem(
            id=new_id(),
            user_id=user.id,
            item_type="question",
            source_status="linked",
            source_anchor_json={
                "textbook_id": tb.id,
                "book_title": tb.title,
                "page_index": ann.page_index,
                "annotation_id": ann.id,
                "norm_rects": ann.norm_rects_json or [],
                "evidence_quote": q.evidence_quote,
            },
            title=f"{tb.title} · P{ann.page_index + 1}",
            stem=q.stem,
            options_json=q.options,
            question_type=q.question_type,
            confirmed_answer=None,  # User confirms before auto-grading
            ai_suggested_answer=q.ai_suggested_answer,
            explanation=q.explanation,
            subject=tb.subject,
            chapter=ann.chapter_label,
            review_state="ready",
        )
        db.add(item)
        saved_items.append(item)

    await db.commit()
    for it in saved_items:
        await db.refresh(it)

    shortfall_reason = gen_result.shortfall_reason
    if len(saved_items) < requested_count and not shortfall_reason:
        shortfall_reason = (
            f"选中内容只支持 {len(saved_items)} 道独立题目，已生成 "
            f"{len(saved_items)}/{requested_count} 道。"
        )

    return {
        "requested_count": requested_count,
        "generated_count": len(saved_items),
        "shortfall_reason": shortfall_reason,
        "questions": [serialize_item(it) for it in saved_items],
    }


async def update_annotation_and_flag_items(
    db: AsyncSession,
    user: User,
    annotation_id: str,
    patch: dict[str, Any],
) -> dict[str, Any]:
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

    text_changed = False
    if "extracted_text" in patch and patch["extracted_text"] != ann.extracted_text:
        ann.extracted_text = patch["extracted_text"]
        text_changed = True
    if "note_text" in patch:
        ann.note_text = patch["note_text"]
    if "excluded_block_ids" in patch:
        ann.excluded_block_ids_json = patch["excluded_block_ids"]
    if "color_hex" in patch:
        ann.color_hex = patch["color_hex"]
    ann.version += 1
    ann.updated_at = _utcnow()

    flagged_count = 0
    if text_changed:
        # Flag derived questions so users know source changed; attempt snapshots stay untouched
        items_res = await db.execute(
            select(StudyItem).where(
                StudyItem.user_id == user.id,
                StudyItem.deleted_at.is_(None),
            )
        )
        for item in items_res.scalars().all():
            anchor = item.source_anchor_json or {}
            if anchor.get("annotation_id") == ann.id:
                item.source_status = "source_modified"
                item.version += 1
                flagged_count += 1

    await db.commit()
    await db.refresh(ann)
    return {"annotation": serialize_annotation(ann), "flagged_question_count": flagged_count}


async def get_textbook_delete_impact(
    db: AsyncSession, user: User, textbook_id: str
) -> dict[str, Any]:
    tb_res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    tb = tb_res.scalar_one_or_none()
    if tb is None:
        raise HTTPException(status_code=404, detail="教材不存在")

    ann_res = await db.execute(
        select(PdfAnnotation).where(
            PdfAnnotation.user_id == user.id,
            PdfAnnotation.textbook_id == textbook_id,
            PdfAnnotation.deleted_at.is_(None),
        )
    )
    ann_count = len(ann_res.scalars().all())

    items_res = await db.execute(
        select(StudyItem).where(StudyItem.user_id == user.id, StudyItem.deleted_at.is_(None))
    )
    linked_items = [
        it
        for it in items_res.scalars().all()
        if (it.source_anchor_json or {}).get("textbook_id") == textbook_id
    ]
    return {
        "textbook_id": tb.id,
        "title": tb.title,
        "annotation_count": ann_count,
        "linked_question_count": len(linked_items),
        "options": [
            {"id": "keep_derived", "label": "仅删除教材，保留已生成的独立摘录与题目（标为来源已删除）"},
            {"id": "delete_all", "label": "一并删除该教材关联的标注与题目"},
        ],
    }


async def delete_textbook(
    db: AsyncSession,
    storage: LocalStorage,
    user: User,
    textbook_id: str,
    keep_derived: bool = True,
) -> dict[str, Any]:
    tb_res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    tb = tb_res.scalar_one_or_none()
    if tb is None:
        raise HTTPException(status_code=404, detail="教材不存在")

    items_res = await db.execute(
        select(StudyItem).where(StudyItem.user_id == user.id, StudyItem.deleted_at.is_(None))
    )
    now = _utcnow()
    affected = 0
    for item in items_res.scalars().all():
        if (item.source_anchor_json or {}).get("textbook_id") == textbook_id:
            if keep_derived:
                item.source_status = "source_deleted"
                item.version += 1
            else:
                item.deleted_at = now
                item.version += 1
            affected += 1

    storage.delete_key(tb.file_key)
    if tb.page_layout_index_key:
        storage.delete_key(tb.page_layout_index_key)
    await db.delete(tb)
    await db.commit()
    return {
        "deleted_textbook_id": textbook_id,
        "keep_derived": keep_derived,
        "affected_items": affected,
    }
