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
from app.services.question_bank_service import match_bank_questions_for_excerpts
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


def _extract_chars_in_selection(
    storage: LocalStorage,
    tb: Textbook,
    page_index: int,
    norm_rect: list[float] | None,
    lasso_polygon: list[list[float]] | None,
) -> tuple[str, bool, list[list[float]]] | None:
    """Character-level hit-test directly on PDF via PyMuPDF rawdict.
    Allows highlighting/circling a single sentence or phrase inside a paragraph
    instead of capturing the whole paragraph block.
    Returns (extracted_text, is_scanned, matched_line_rects) or None if PDF binary unavailable.
    """
    if not tb.file_key or not storage.exists(tb.file_key):
        return None
    try:
        doc = fitz.open(stream=storage.get_bytes(tb.file_key), filetype="pdf")
    except Exception:
        return None
    try:
        if page_index < 0 or page_index >= len(doc):
            return None
        page = doc[page_index]
        pw = float(page.rect.width or 1.0)
        ph = float(page.rect.height or 1.0)
        raw = page.get_text("rawdict")
        text_blocks = [b for b in raw.get("blocks", []) if b.get("type") == 0]
        if not text_blocks:
            return "", True, []

        simple_blocks = []
        for b in text_blocks:
            bb = b.get("bbox", (0, 0, 0, 0))
            txt_parts = []
            for ln in b.get("lines", []):
                for sp in ln.get("spans", []):
                    for ch in sp.get("chars", []):
                        txt_parts.append(ch.get("c", ""))
            simple_blocks.append((bb[0], bb[1], bb[2], bb[3], "".join(txt_parts)))
        is_two_col = _detect_two_column(simple_blocks, pw)

        matched_lines: list[tuple[int, float, float, str, list[float]]] = []
        for b in text_blocks:
            bb = b.get("bbox", (0, 0, 0, 0))
            nb = [bb[0] / pw, bb[1] / ph, bb[2] / pw, bb[3] / ph]
            role, col_id = _classify_block_role(nb, "", is_two_col)
            if role in ("header", "footer"):
                continue

            for ln in b.get("lines", []):
                lb = ln.get("bbox", (0, 0, 0, 0))
                line_chars: list[str] = []
                min_x, min_y, max_x, max_y = 1.0, 1.0, 0.0, 0.0
                for sp in ln.get("spans", []):
                    for ch in sp.get("chars", []):
                        c = ch.get("c", "")
                        if not c:
                            continue
                        cb = ch.get("bbox", (0, 0, 0, 0))
                        nx0 = max(0.0, min(1.0, cb[0] / pw))
                        ny0 = max(0.0, min(1.0, cb[1] / ph))
                        nx1 = max(0.0, min(1.0, cb[2] / pw))
                        ny1 = max(0.0, min(1.0, cb[3] / ph))
                        cx = (nx0 + nx1) / 2.0
                        cy = (ny0 + ny1) / 2.0
                        hit = False
                        if lasso_polygon and len(lasso_polygon) >= 3:
                            hit = _point_in_polygon(cx, cy, lasso_polygon)
                        elif norm_rect and len(norm_rect) == 4:
                            hit = (
                                norm_rect[0] <= cx <= norm_rect[2]
                                and norm_rect[1] <= cy <= norm_rect[3]
                            )
                        if hit:
                            line_chars.append(c)
                            if not c.isspace():
                                min_x = min(min_x, nx0)
                                min_y = min(min_y, ny0)
                                max_x = max(max_x, nx1)
                                max_y = max(max_y, ny1)
                line_text = "".join(line_chars).strip()
                if line_text and max_x > min_x and max_y > min_y:
                    matched_lines.append(
                        (
                            col_id,
                            lb[1] / ph,
                            lb[0] / pw,
                            line_text,
                            [
                                round(min_x, 5),
                                round(min_y, 5),
                                round(max_x, 5),
                                round(max_y, 5),
                            ],
                        )
                    )

        if not matched_lines:
            return "", False, []

        matched_lines.sort(key=lambda t: (t[0], round(t[1], 3), t[2]))
        out_parts: list[str] = []
        matched_rects: list[list[float]] = []
        prev_col = matched_lines[0][0]
        prev_y = matched_lines[0][1]
        for col_id, y, _x, txt, rect in matched_lines:
            matched_rects.append(rect)
            if not out_parts:
                out_parts.append(txt)
            elif col_id != prev_col or (y - prev_y) > 0.045:
                out_parts.append("\n" + txt)
            else:
                last_ch = out_parts[-1][-1]
                first_ch = txt[0]
                if last_ch.isascii() and last_ch.isalnum() and first_ch.isascii() and first_ch.isalnum():
                    out_parts.append(" " + txt)
                else:
                    out_parts.append(txt)
            prev_col = col_id
            prev_y = y
        return "".join(out_parts).strip(), False, matched_rects
    finally:
        doc.close()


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
    """Strict hit-test with character/sentence-level precision. NEVER falls back to full page (A09)."""
    tb_res = await db.execute(
        select(Textbook).where(Textbook.id == textbook_id, Textbook.user_id == user.id)
    )
    tb = tb_res.scalar_one_or_none()
    if tb is None:
        raise HTTPException(status_code=404, detail="教材不存在")

    # Prefer exact character-level extraction directly from PDF when no manual block exclusions override
    if excluded_block_ids is None:
        char_res = _extract_chars_in_selection(
            storage=storage,
            tb=tb,
            page_index=page_index,
            norm_rect=norm_rect,
            lasso_polygon=lasso_polygon,
        )
        if char_res is not None:
            exact_text, is_scanned, matched_rects = char_res
            if is_scanned:
                return {
                    "is_scanned": True,
                    "empty_hit": True,
                    "matched_blocks": [],
                    "matched_rects": [],
                    "excluded_by_default_ids": [],
                    "extracted_text": "",
                    "granularity": "char",
                    "message": "当前页为扫描页，无法自动提取文字，请重新圈选或手动补录选段。",
                }
            if not exact_text:
                return {
                    "is_scanned": False,
                    "empty_hit": True,
                    "matched_blocks": [],
                    "matched_rects": [],
                    "excluded_by_default_ids": [],
                    "extracted_text": "",
                    "granularity": "char",
                    "message": "圈选区域未命中正文文字，请重新圈选或手动录入（不会擅自改用整页内容）。",
                }
            return {
                "is_scanned": False,
                "empty_hit": False,
                "matched_blocks": [],
                "matched_rects": matched_rects,
                "excluded_by_default_ids": [],
                "extracted_text": exact_text,
                "granularity": "char",
                "message": "已按字句精准提取选中内容（已自动排除页眉页脚与未选栏）。",
            }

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
    source_mode: str = "ai",
    bank_ids: list[str] | None = None,
) -> dict[str, Any]:
    """Generate/match grounded questions strictly from selected annotations (bank | ai | hybrid)."""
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

    ann_map = {a.id: a for a in annotations}
    seen_stems: set[str] = set()
    saved_items: list[StudyItem] = []
    bank_matched_count = 0
    ai_generated_count = 0
    shortfall_reason: str | None = None

    # 1. Zero-token Question Bank matching for `bank` or `hybrid`
    if source_mode in ("bank", "hybrid"):
        bank_hits = await match_bank_questions_for_excerpts(
            db=db,
            user=user,
            excerpts=excerpts,
            question_types=question_types or None,
            requested_count=requested_count,
            bank_ids=bank_ids,
            min_score=0.20 if source_mode == "hybrid" else 0.14,
        )
        for hit in bank_hits:
            bq = hit["bank_question"]
            norm_stem = bq.stem.strip()
            if not norm_stem or norm_stem in seen_stems:
                continue
            seen_stems.add(norm_stem)
            anchor_ex = hit["anchor_excerpt"]
            ann = ann_map.get(anchor_ex["annotation_id"]) or annotations[0]
            item = StudyItem(
                id=new_id(),
                user_id=user.id,
                item_type="question",
                source_status="linked",
                source_anchor_json={
                    "origin": "bank",
                    "bank_name": hit["bank_name"],
                    "bank_chapter": bq.chapter,
                    "bank_source": bq.source_label,
                    "bank_external_id": bq.external_id,
                    "bank_tag": bq.tag,
                    "match_score": hit["match_score"],
                    "matched_keywords": hit["matched_keywords"],
                    "textbook_id": tb.id,
                    "book_title": tb.title,
                    "page_index": ann.page_index,
                    "annotation_id": ann.id,
                    "source_annotation_ids": [a.id for a in annotations],
                    "norm_rects": ann.norm_rects_json or [],
                    "evidence_quote": (ann.extracted_text or "")[:100],
                },
                title=f"题库真题 · {bq.source_label or hit['bank_name']}",
                stem=bq.stem,
                options_json=bq.options_json or [],
                question_type=bq.question_type,
                confirmed_answer=bq.answer,
                ai_suggested_answer=bq.answer,
                explanation=bq.explanation or f"来源：{bq.source_label or hit['bank_name']}（关联第 {ann.page_index + 1} 页重点）",
                subject=tb.subject,
                chapter=bq.chapter or ann.chapter_label,
                tags_json=[t for t in [bq.tag, "题库原题"] if t],
                review_state="ready",
            )
            db.add(item)
            saved_items.append(item)
            bank_matched_count += 1

    # 2. Grounded AI generation for `ai` or remaining slots in `hybrid`
    remaining = max(0, requested_count - len(saved_items))
    if source_mode == "ai" or (source_mode == "hybrid" and remaining > 0):
        gen_result = await qgen_provider.generate_from_excerpts(
            excerpts=excerpts,
            question_types=question_types,
            requested_count=remaining if source_mode == "hybrid" else requested_count,
            difficulty=difficulty,
        )
        shortfall_reason = gen_result.shortfall_reason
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
                    "origin": "ai",
                    "textbook_id": tb.id,
                    "book_title": tb.title,
                    "page_index": ann.page_index,
                    "annotation_id": ann.id,
                    "source_annotation_ids": [a.id for a in annotations],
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
                tags_json=["AI溯源出题"],
                review_state="ready",
            )
            db.add(item)
            saved_items.append(item)
            ai_generated_count += 1

    await db.commit()
    for it in saved_items:
        await db.refresh(it)

    if len(saved_items) < requested_count and not shortfall_reason:
        if source_mode == "bank":
            shortfall_reason = (
                f"已从题库中匹配到 {len(saved_items)}/{requested_count} 道与所选重点高度相关的原题（可切换「混合」模式用 AI 补齐剩余题量）。"
            )
        else:
            shortfall_reason = (
                f"选中内容只支持 {len(saved_items)} 道独立题目，已生成 "
                f"{len(saved_items)}/{requested_count} 道。"
            )

    return {
        "source_mode": source_mode,
        "requested_count": requested_count,
        "generated_count": len(saved_items),
        "bank_matched_count": bank_matched_count,
        "ai_generated_count": ai_generated_count,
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
