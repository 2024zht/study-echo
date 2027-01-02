from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
import re
from typing import Any
from uuid import uuid4

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.cloze_models import StudyItemCloze
from app.db.models import SourceAsset, StudyItem, User

# Matches block and inline LaTeX math spans so auto-cloze never mutates formulas.
_LATEX_SPAN_RE = re.compile(
    r"\$\$[\s\S]+?\$\$"
    r"|\\\[[\s\S]+?\\\]"
    r"|(?<!\\)\$(?!\s)(?:\\.|[^$\n])+?(?<!\s)\$"
    r"|\\\([\s\S]+?\\\)"
)

_EXISTING_CLOZE_RE = re.compile(r"\{\{(?:c\d+::)?([^{}]+?)\}\}")

_BOLD_RE = re.compile(r"\*\*([^*\n]{2,24}?)\*\*")
_QUOTED_RES = (
    re.compile(r"“([^”\n]{2,20})”"),
    re.compile(r"「([^」\n]{2,20})」"),
    re.compile(r"《([^》\n]{2,22})》"),
    re.compile(r'"([^"\n]{2,24})"'),
)
_COLON_CLAUSE_RE = re.compile(r"[:：]\s*([^，。；;！？!?\n*]{2,26})")
_BULLET_COLON_RIGHT_RE = re.compile(
    r"(?m)^[ \t]*(?:[\*\-•]\s+)?(?:\*\*[^*\n]{1,16}\*\*|[\u4e00-\u9fffA-Za-z0-9（()）]{1,12})\s*[:：]\s*([^\n。；;！？!?]{2,36})"
)
_HEADING_LINE_RE = re.compile(
    r"(?m)^[ \t]*(?:#{1,6}\s+.+|\*\*[^*\n]{2,40}\*\*[ \t]*|[一二三四五六七八九十]+[、\.．][^\n]{1,30}|[0-9]+[、\.．]\s*[^\n：:]{2,26})[ \t]*$"
)
_COLON_CUE_LEFT_RE = re.compile(
    r"(?m)^([ \t]*(?:[\*\-•]\s+)?(?:\*\*[^*\n]{1,16}\*\*|[\u4e00-\u9fffA-Za-z0-9（()）]{1,12})\s*[:：])"
)
_CIRCLED_ITEM_RE = re.compile(r"[①②③④⑤⑥⑦⑧⑨⑩]\s*(?:是)?([^\n，。；;！？!?]{4,24})")
_ENUM_SPLIT_RE = re.compile(r"[、/]")
_PARALLEL_ENUM_RE = re.compile(
    r"(?:[\u4e00-\u9fffA-Za-z0-9]{2,6}(?:[、/][\u4e00-\u9fffA-Za-z0-9]{2,6}){1,4})"
)
_DEFINITION_RE = re.compile(
    r"(?:是指|就是|核心是|本质是|根本是|精髓是|前提是|基础是|关键是|灵魂是|"
    r"唯一标准是|首要任务是|根本任务是|核心在于|本质在于|取决于|表现为|包括|分为)"
    r"([^\s，。；;！？!?\n（(]{2,14})"
)
_KEY_PREDICATE_RE = re.compile(
    r"(?:的)(唯一标准|根本保证|根本动力|根本途径|根本原则|核心理念|核心地位|"
    r"首要任务|根本任务|主要矛盾|基本原则|必然要求|重要保障|根本目的|出发点和落脚点)"
)
_YEAR_DATE_RE = re.compile(
    r"(?<![\d.])(?:1[89]\d{2}|20\d{2})\s*年(?:\d{1,2}月(?:\d{1,2}日)?)?"
)
_QUANTITY_RE = re.compile(
    r"(?<![\d.])\d+(?:\.\d+)?(?:\s*%|\s*(?:倍|次|个|种|项|条|大|阶段|层|位|字节|bit|byte|KB|MB|GB|ms|Hz))"
)
_ACRONYM_RE = re.compile(r"\b[A-Z]{2,}(?:-[A-Z0-9]+)?\b")
_TECH_CJK_RE = re.compile(
    r"[^\s，。；;！？!?\n：:、的了在是和与或把被将对为于中及以所就都而也可会要很最并其各每由向从到给]{2,4}"
    r"(?:理论|路线|原则|制度|机制|算法|结构|协议|定律|定理|"
    r"方程|公式|思想|主义|体系|格局|方略|矛盾|规律|标准|方法|模式|模型|效应|"
    r"函数|矩阵|空间|遍历|排序|查找|索引|事务|死锁|调度|进程|线程|缓存|堆栈|"
    r"队列|链表|二叉树|哈希表|复杂度|范式|控制|恢复|重传|握手|挥手|革命|改革)"
)
_ENGLISH_TERM_RE = re.compile(r"\b[A-Za-z][A-Za-z0-9_-]{3,22}\b")

_ENGLISH_STOPWORDS = {
    "that",
    "this",
    "with",
    "from",
    "have",
    "been",
    "were",
    "will",
    "would",
    "could",
    "should",
    "which",
    "their",
    "there",
    "these",
    "those",
    "about",
    "into",
    "more",
    "most",
    "some",
    "such",
    "only",
    "also",
    "than",
    "then",
    "when",
    "what",
    "where",
    "while",
    "they",
    "them",
    "does",
    "done",
    "true",
    "false",
    "none",
    "each",
    "both",
    "other",
    "over",
    "under",
    "after",
    "before",
    "between",
    "through",
    "during",
    "because",
    "however",
    "therefore",
}

_CJK_TRIM_EDGE = "的了在是和与或把被将对为于中及以所就都而也可会要很最并及其各每把让由向从到给"
_CJK_TRIVIAL = {
    "什么",
    "哪些",
    "下列",
    "正确",
    "错误",
    "说法",
    "关于",
    "以下",
    "以上",
    "如图",
    "所示",
    "可以",
    "不能",
    "不是",
    "进行",
    "具有",
    "产生",
    "形成",
    "发展",
    "过程",
    "问题",
    "内容",
    "方面",
    "作用",
    "意义",
    "特点",
    "条件",
    "情况",
}


@dataclass(frozen=True)
class _Candidate:
    priority: int
    replace_start: int
    replace_end: int
    inner_text: str


def _overlaps(start: int, end: int, ranges: list[tuple[int, int]]) -> bool:
    for r_start, r_end in ranges:
        if start < r_end and end > r_start:
            return True
    return False


def _is_valid_term(term: str) -> bool:
    cleaned = term.strip()
    if len(cleaned) < 2 or len(cleaned) > 36:
        return False
    if any(ch in cleaned for ch in ("$", "\\", "{", "}", "\n", "\r")):
        return False
    if cleaned in _CJK_TRIVIAL:
        return False
    if cleaned.lower() in _ENGLISH_STOPWORDS:
        return False
    if not re.search(r"[\u4e00-\u9fffA-Za-z0-9]", cleaned):
        return False
    return True


def _trim_cjk_phrase(text: str, base_offset: int) -> tuple[int, int, str] | None:
    s = 0
    e = len(text)
    while s < e and (text[s] in _CJK_TRIM_EDGE or text[s].isspace()):
        s += 1
    while e > s and (text[e - 1] in _CJK_TRIM_EDGE or text[e - 1].isspace()):
        e -= 1
    piece = text[s:e]
    if len(piece) < 2 or len(piece) > 10:
        return None
    return base_offset + s, base_offset + e, piece


def auto_generate_cloze_text(stem: str, subject: str | None = None) -> str:
    """Zero-token Chinese/English cloze generator wrapping 3-8 key terms into {{c1::...}}.

    Guarantees LaTeX formulas ($...$, $$...$$, \\(...\\), \\[...\\]) stay completely intact.
    """
    if not stem or not stem.strip():
        return stem

    # Strip any prior cloze markup so repeated auto-generate calls stay idempotent and clean.
    base_text = _EXISTING_CLOZE_RE.sub(r"\1", stem)

    protected: list[tuple[int, int]] = [
        (m.start(), m.end()) for m in _LATEX_SPAN_RE.finditer(base_text)
    ]
    # Never blank structural headings (e.g. **1. 新问题（由外及内）**, ### 标题)
    # or colon-left recall cue labels (e.g. * **世情**：, * **本质**：).
    for m in _HEADING_LINE_RE.finditer(base_text):
        protected.append((m.start(), m.end()))
    for m in _COLON_CUE_LEFT_RE.finditer(base_text):
        protected.append((m.start(1), m.end(1)))

    candidates: list[_Candidate] = []

    def add_candidate(priority: int, rep_start: int, rep_end: int, inner: str) -> None:
        inner_clean = inner.strip()
        if not _is_valid_term(inner_clean):
            return
        if _overlaps(rep_start, rep_end, protected):
            return
        candidates.append(_Candidate(priority, rep_start, rep_end, inner_clean))

    # 1a. Structured outline/bullet lines (`* **世情**：<answer>`): keep left cue, blank right answer!
    for m in _BULLET_COLON_RIGHT_RE.finditer(base_text):
        raw_ans = m.group(1)
        trimmed = raw_ans.strip()
        if 2 <= len(trimmed) <= 36:
            lead = len(raw_ans) - len(raw_ans.lstrip())
            add_candidate(
                105,
                m.start(1) + lead,
                m.start(1) + lead + len(trimmed),
                trimmed,
            )

    # 1b. Mid-prose colon-right key phrases or short enumerations (e.g. 立足于：世情/国情/党情的深刻变化，...).
    for m in _COLON_CLAUSE_RE.finditer(base_text):
        clause = m.group(1)
        clause_start = m.start(1)
        # If the right side is a short parallel list (like 世情/国情/党情), blank each item;
        # if it's a full bullet definition (like 维护国家主权、安全、发展利益的任务变得更加艰巨),
        # blank the full memorization answer right of the colon!
        trimmed_clause = clause.strip()
        is_short_enum = (
            _ENUM_SPLIT_RE.search(trimmed_clause) is not None
            and len(trimmed_clause) <= 18
        )
        if is_short_enum:
            cursor = 0
            parts = _ENUM_SPLIT_RE.split(clause)
            cleaned_parts: list[tuple[int, int, str]] = []
            for p_idx, p in enumerate(parts):
                idx = clause.find(p, cursor)
                if idx >= 0:
                    lead = len(p) - len(p.lstrip())
                    stripped = p.strip()
                    if p_idx == len(parts) - 1 and "的" in stripped and len(stripped) > 3:
                        head = stripped.split("的", 1)[0]
                        if 2 <= len(head) <= 6:
                            stripped = head
                    if 2 <= len(stripped) <= 8:
                        cleaned_parts.append(
                            (
                                clause_start + idx + lead,
                                clause_start + idx + lead + len(stripped),
                                stripped,
                            )
                        )
                    cursor = idx + len(p)
            if 2 <= len(cleaned_parts) <= 5:
                for ps, pe, ptxt in cleaned_parts:
                    add_candidate(104, ps, pe, ptxt)
                continue
        if 2 <= len(trimmed_clause) <= 36:
            lead = len(clause) - len(clause.lstrip())
            add_candidate(
                102,
                clause_start + lead,
                clause_start + lead + len(trimmed_clause),
                trimmed_clause,
            )

    # 2. Mid-sentence Markdown **bold** phrases (headings & colon-left labels are already protected!).
    for m in _BOLD_RE.finditer(base_text):
        add_candidate(96, m.start(), m.end(), m.group(1))

    # 3. Quoted terms “...”, 「...」, 《...》, "...".
    for q_re in _QUOTED_RES:
        for m in q_re.finditer(base_text):
            add_candidate(92, m.start(1), m.end(1), m.group(1))

    # 3b. Circled numbered outline clauses (① / ② / ③)
    for m in _CIRCLED_ITEM_RE.finditer(base_text):
        clause = m.group(1).strip()
        if 3 <= len(clause) <= 24:
            lead = len(m.group(1)) - len(m.group(1).lstrip())
            add_candidate(88, m.start(1) + lead, m.start(1) + lead + len(clause), clause)

    # 4. Parallel enumerations separated by 、 or / (e.g. 世情、国情、党情 / 世情/国情/党情).
    for m in _PARALLEL_ENUM_RE.finditer(base_text):
        seg = m.group(0)
        seg_start = m.start()
        cursor = 0
        parts = _ENUM_SPLIT_RE.split(seg)
        for p_idx, p in enumerate(parts):
            idx = seg.find(p, cursor)
            if idx >= 0:
                term = p
                if p_idx == len(parts) - 1 and "的" in term and len(term) > 3:
                    head = term.split("的", 1)[0]
                    if 2 <= len(head) <= 6:
                        term = head
                if 2 <= len(term) <= 6:
                    add_candidate(80, seg_start + idx, seg_start + idx + len(term), term)
                cursor = idx + len(p)

    # 5. Definitional / predicate key terms.
    for m in _DEFINITION_RE.finditer(base_text):
        raw = m.group(1)
        res = _trim_cjk_phrase(raw, m.start(1))
        if res:
            add_candidate(76, res[0], res[1], res[2])
        elif 2 <= len(raw) <= 14:
            add_candidate(74, m.start(1), m.end(1), raw)

    for m in _KEY_PREDICATE_RE.finditer(base_text):
        add_candidate(78, m.start(1), m.end(1), m.group(1))

    # 6. Years, dates, percentages, and key numbers with units.
    for m in _YEAR_DATE_RE.finditer(base_text):
        add_candidate(72, m.start(), m.end(), m.group(0))
    for m in _QUANTITY_RE.finditer(base_text):
        add_candidate(68, m.start(), m.end(), m.group(0))

    # 7. Technical acronyms, CJK domain terms, and substantive English terms.
    for m in _ACRONYM_RE.finditer(base_text):
        add_candidate(66, m.start(), m.end(), m.group(0))
    for m in _TECH_CJK_RE.finditer(base_text):
        trimmed = _trim_cjk_phrase(m.group(0), m.start())
        if trimmed:
            add_candidate(62, trimmed[0], trimmed[1], trimmed[2])
    for m in _ENGLISH_TERM_RE.finditer(base_text):
        word = m.group(0)
        if word.lower() not in _ENGLISH_STOPWORDS and (
            any(ch.isupper() for ch in word) or len(word) >= 6
        ):
            add_candidate(56, m.start(), m.end(), word)

    # Sort by priority desc, then prefer slightly longer informative terms, then earlier position.
    candidates.sort(key=lambda c: (-c.priority, -len(c.inner_text), c.replace_start))

    max_blanks = 8
    min_target = 3
    chosen: list[_Candidate] = []
    chosen_ranges: list[tuple[int, int]] = []
    seen_terms: set[str] = set()

    for cand in candidates:
        if len(chosen) >= max_blanks:
            break
        key = cand.inner_text.lower()
        if key in seen_terms:
            continue
        if _overlaps(cand.replace_start, cand.replace_end, chosen_ranges):
            continue
        chosen.append(cand)
        chosen_ranges.append((cand.replace_start, cand.replace_end))
        seen_terms.add(key)

    # Fallback: if fewer than 3 blanks were found, mine non-protected clauses for key CJK/English runs.
    if len(chosen) < min_target:
        for clause_m in re.finditer(r"[^，。；;！？!?\n：:、]+", base_text):
            if len(chosen) >= min_target:
                break
            c_start, c_end = clause_m.start(), clause_m.end()
            if _overlaps(c_start, c_end, chosen_ranges):
                continue
            clause_txt = clause_m.group(0)
            # Search CJK noun-like chunks first
            picked = False
            for chunk_m in re.finditer(r"[\u4e00-\u9fff]{2,8}", clause_txt):
                abs_s = c_start + chunk_m.start()
                abs_e = c_start + chunk_m.end()
                if _overlaps(abs_s, abs_e, protected) or _overlaps(abs_s, abs_e, chosen_ranges):
                    continue
                trimmed = _trim_cjk_phrase(chunk_m.group(0), abs_s)
                if not trimmed:
                    continue
                ts, te, t_inner = trimmed
                if not _is_valid_term(t_inner) or t_inner.lower() in seen_terms:
                    continue
                # Keep fallback blanks concise (2-6 chars)
                if len(t_inner) > 6:
                    te = ts + 4
                    t_inner = base_text[ts:te]
                chosen.append(_Candidate(30, ts, te, t_inner))
                chosen_ranges.append((ts, te))
                seen_terms.add(t_inner.lower())
                picked = True
                break
            if picked or len(chosen) >= min_target:
                continue
            for en_m in _ENGLISH_TERM_RE.finditer(clause_txt):
                abs_s = c_start + en_m.start()
                abs_e = c_start + en_m.end()
                word = en_m.group(0)
                if (
                    _overlaps(abs_s, abs_e, protected)
                    or _overlaps(abs_s, abs_e, chosen_ranges)
                    or not _is_valid_term(word)
                    or word.lower() in seen_terms
                ):
                    continue
                chosen.append(_Candidate(28, abs_s, abs_e, word))
                chosen_ranges.append((abs_s, abs_e))
                seen_terms.add(word.lower())
                break

    if not chosen:
        return base_text

    # Splice from right to left so earlier offsets remain exact.
    chosen.sort(key=lambda c: c.replace_start, reverse=True)
    out = base_text
    for cand in chosen:
        out = out[: cand.replace_start] + f"{{{{c1::{cand.inner_text}}}}}" + out[cand.replace_end :]
    return out


def validate_occlusion_rects(rects: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Validate and normalize image occlusion rects in [0, 1] coordinates."""
    normalized: list[dict[str, Any]] = []
    for idx, raw in enumerate(rects):
        if not isinstance(raw, dict):
            raise HTTPException(status_code=422, detail=f"遮罩框 #{idx + 1} 格式无效")
        try:
            x = float(raw["x"])
            y = float(raw["y"])
            w = float(raw["w"])
            h = float(raw["h"])
        except (KeyError, TypeError, ValueError) as exc:
            raise HTTPException(status_code=422, detail=f"遮罩框 #{idx + 1} 缺少有效坐标") from exc

        if not (0.0 <= x <= 1.0 and 0.0 <= y <= 1.0):
            raise HTTPException(status_code=422, detail="遮罩坐标 x/y 必须在 0..1 范围内")
        if not (0.0 < w <= 1.0 and 0.0 < h <= 1.0):
            raise HTTPException(status_code=422, detail="遮罩尺寸 w/h 必须在 (0, 1] 范围内")
        if x + w > 1.0 + 1e-6 or y + h > 1.0 + 1e-6:
            raise HTTPException(status_code=422, detail="遮罩区域超出图片边界 (x+w <= 1, y+h <= 1)")

        rect_id = str(raw.get("id") or "").strip() or str(uuid4())
        label_raw = raw.get("label")
        label = str(label_raw).strip() if label_raw is not None else None
        if label == "":
            label = None

        entry: dict[str, Any] = {
            "id": rect_id[:64],
            "x": round(min(max(x, 0.0), 1.0), 6),
            "y": round(min(max(y, 0.0), 1.0), 6),
            "w": round(min(w, 1.0 - x), 6),
            "h": round(min(h, 1.0 - y), 6),
        }
        if label is not None:
            entry["label"] = label[:120]
        normalized.append(entry)
    return normalized


async def _load_item_and_image_flag(
    db: AsyncSession, user: User, item_id: str
) -> tuple[StudyItem, bool]:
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

    has_source_image = False
    if item.source_asset_id:
        asset_res = await db.execute(
            select(SourceAsset).where(
                SourceAsset.id == item.source_asset_id,
                SourceAsset.user_id == user.id,
            )
        )
        asset = asset_res.scalar_one_or_none()
        if asset is not None and (asset.asset_type == "image" or bool(asset.remote_key)):
            has_source_image = True

    return item, has_source_image


def _serialize_cloze(
    item_id: str, row: StudyItemCloze | None, has_source_image: bool
) -> dict[str, Any]:
    return {
        "study_item_id": item_id,
        "cloze_text": row.cloze_text if row is not None else None,
        "occlusion_rects": list(row.occlusion_rects_json or []) if row is not None else [],
        "has_source_image": has_source_image,
        "updated_at": row.updated_at.isoformat() if row is not None and row.updated_at else None,
    }


async def get_or_default_cloze(
    db: AsyncSession, user: User, item_id: str
) -> dict[str, Any]:
    item, has_source_image = await _load_item_and_image_flag(db, user, item_id)
    res = await db.execute(
        select(StudyItemCloze).where(
            StudyItemCloze.user_id == user.id,
            StudyItemCloze.study_item_id == item.id,
        )
    )
    row = res.scalar_one_or_none()
    return _serialize_cloze(item.id, row, has_source_image)


async def save_cloze(
    db: AsyncSession,
    user: User,
    item_id: str,
    cloze_text: str | None = None,
    occlusion_rects: list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    item, has_source_image = await _load_item_and_image_flag(db, user, item_id)
    normalized_rects = (
        validate_occlusion_rects(occlusion_rects) if occlusion_rects is not None else None
    )

    res = await db.execute(
        select(StudyItemCloze).where(
            StudyItemCloze.user_id == user.id,
            StudyItemCloze.study_item_id == item.id,
        )
    )
    row = res.scalar_one_or_none()
    now = datetime.now(timezone.utc)

    if row is None:
        row = StudyItemCloze(
            user_id=user.id,
            study_item_id=item.id,
            cloze_text=cloze_text,
            occlusion_rects_json=normalized_rects if normalized_rects is not None else [],
            updated_at=now,
        )
        db.add(row)
    else:
        if cloze_text is not None:
            row.cloze_text = cloze_text
        if normalized_rects is not None:
            row.occlusion_rects_json = normalized_rects
        row.updated_at = now

    await db.commit()
    await db.refresh(row)
    return _serialize_cloze(item.id, row, has_source_image)


async def auto_generate_and_save(
    db: AsyncSession, user: User, item_id: str
) -> dict[str, Any]:
    item, _ = await _load_item_and_image_flag(db, user, item_id)
    generated = auto_generate_cloze_text(item.stem or "", subject=item.subject)
    return await save_cloze(db, user, item_id, cloze_text=generated)
