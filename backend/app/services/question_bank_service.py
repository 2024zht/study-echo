"""Zero-token question bank importer (JSON/ZIP/CSV/MD/PDF) and local Chinese BM25/N-gram topic matcher.

Enables users to upload arbitrary unordered question banks (such as xinghuo-maogai-exam-studio JSONs,
ZIP archives, CSV/Markdown, or text-layer PDFs) without spending LLM tokens, and retrieve matching
bank questions for any highlighted textbook excerpt.
"""

from __future__ import annotations

import asyncio
import csv
import io
import json
import math
import random
import re
import zipfile
from collections import Counter
from typing import Any

import pymupdf as fitz
from fastapi import HTTPException
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import BankQuestion, QuestionBank, StudyItem, User, new_id
from app.services.mistake_service import add_manual_mistake

_LETTERS = "ABCDEFGHIJ"

_CN_STOPWORDS = frozenset(
    "的是在和与了有为以对就也都而及或把被让从到用中上下大小不非无无所这个这些那些"
    "什么怎么如何哪项下列属于关于错误正确判断选择表述以下说法根本主要核心重要基本"
    "我国中国社会国家人民发展建设问题进行实现坚持必须应当可以需要通过加强提高推动"
    "第一第二第三之一其中以及同时但是因此因为所以如果那么或者而且并且从而从而使"
)

_KEY_PHRASE_RE = re.compile(
    r"(?:《[^》]{2,20}》|“[^”]{2,16}”|\d{4}年?|"
    r"[\u4e00-\u9fff]{2,8}(?:思想|理论|主义|革命|道路|纲领|路线|方针|政策|制度|体制|体系|阶段|矛盾|本质|任务|灵魂|原则|标准|战略|文明|党建|全会|大会|报告|精神|特征|格局|布局))"
)


def serialize_bank(bank: QuestionBank) -> dict[str, Any]:
    return {
        "id": bank.id,
        "name": bank.name,
        "subject": bank.subject,
        "source_format": bank.source_format,
        "question_count": bank.question_count,
        "created_at": bank.created_at.isoformat(),
        "updated_at": bank.updated_at.isoformat(),
    }


def serialize_bank_question(bq: BankQuestion, index: int = 0) -> dict[str, Any]:
    return {
        "id": bq.id,
        "bank_id": bq.bank_id,
        "index": index,
        "external_id": bq.external_id,
        "chapter": bq.chapter,
        "question_type": bq.question_type,
        "stem": bq.stem,
        "options": bq.options_json or [],
        "answer": bq.answer,
        "explanation": bq.explanation,
        "source_label": bq.source_label,
        "tag": bq.tag,
    }


def _normalize_qtype(raw: Any, answer_str: str, options: list[str]) -> str:
    s = str(raw or "").strip().lower()
    if s in ("single", "单选", "单选题", "单项选择题"):
        return "single"
    if s in ("multi", "multiple", "多选", "多选题", "多项选择题"):
        return "multi"
    if s in ("judge", "tf", "boolean", "判断", "判断题"):
        return "judge"
    if s in ("short_answer", "essay", "subjective", "简答", "简答题", "辨析", "论述", "材料题"):
        return "short_answer"
    if not options:
        return "short_answer"
    if len(options) == 2 and any("正确" in o or "对" in o for o in options):
        return "judge"
    letters = [c for c in answer_str.upper() if c in _LETTERS]
    if len(letters) > 1:
        return "multi"
    return "single"


def _format_options(raw_options: Any, qtype: str) -> list[str]:
    if isinstance(raw_options, dict):
        items = sorted(raw_options.items(), key=lambda kv: str(kv[0]))
        out = []
        for k, v in items:
            key = str(k).strip().upper()
            val = str(v).strip()
            out.append(f"{key}. {val}" if not val.startswith(f"{key}.") else val)
        return out
    if isinstance(raw_options, list):
        out = []
        for idx, opt in enumerate(raw_options):
            txt = str(opt).strip()
            if not txt:
                continue
            if re.match(r"^[A-Ja-j][\.、\s]", txt):
                letter = txt[0].upper()
                body = re.sub(r"^[A-Ja-j][\.、\s]+", "", txt)
                out.append(f"{letter}. {body}")
            else:
                letter = _LETTERS[idx] if idx < len(_LETTERS) else str(idx + 1)
                out.append(f"{letter}. {txt}")
        return out
    if qtype == "judge":
        return ["A. 正确", "B. 错误"]
    return []


def _format_answer(raw_answer: Any, qtype: str) -> str:
    if isinstance(raw_answer, bool):
        return "A" if raw_answer else "B"
    if isinstance(raw_answer, int):
        return _LETTERS[raw_answer] if 0 <= raw_answer < len(_LETTERS) else str(raw_answer)
    if isinstance(raw_answer, list):
        parts: list[str] = []
        for el in raw_answer:
            if isinstance(el, int) and 0 <= el < len(_LETTERS):
                parts.append(_LETTERS[el])
            else:
                s = str(el).strip().upper()
                if s.isdigit() and 0 <= int(s) < len(_LETTERS):
                    parts.append(_LETTERS[int(s)])
                elif s:
                    parts.append(s[0] if qtype in ("single", "multi", "judge") else s)
        return "".join(sorted(set(parts))) if qtype in ("single", "multi", "judge") else "；".join(parts)
    s = str(raw_answer or "").strip()
    if qtype == "judge":
        low = s.lower()
        if low in ("true", "t", "1", "对", "正确", "√", "a"):
            return "A"
        if low in ("false", "f", "0", "错", "错误", "×", "b"):
            return "B"
    if qtype in ("single", "multi"):
        letters = sorted(set(re.findall(r"[A-J]", s.upper())))
        if letters:
            return "".join(letters)
    return s


def _build_search_text(
    stem: str,
    options: list[str],
    explanation: str | None,
    tag: str | None,
    source_label: str | None,
    chapter: str | None,
) -> str:
    parts = [stem, " ".join(options), explanation or "", tag or "", source_label or "", chapter or ""]
    return " ".join(p for p in parts if p).strip()


def _parse_json_records(data: Any, default_chapter: str | None = None) -> list[dict[str, Any]]:
    records: list[Any] = []
    if isinstance(data, list):
        records = data
    elif isinstance(data, dict):
        for key in ("questions", "items", "data", "list", "bank"):
            if isinstance(data.get(key), list):
                records = data[key]
                break
    parsed: list[dict[str, Any]] = []
    for raw in records:
        if not isinstance(raw, dict):
            continue
        stem = str(raw.get("stem") or raw.get("question") or raw.get("title") or raw.get("content") or "").strip()
        if not stem:
            continue
        raw_opts = raw.get("options") or raw.get("choices") or []
        raw_ans = raw.get("answer") if "answer" in raw else raw.get("ans", raw.get("correct_answer", ""))
        provisional_ans = str(raw_ans)
        qtype = _normalize_qtype(
            raw.get("type") or raw.get("question_type") or raw.get("category"),
            provisional_ans,
            raw_opts if isinstance(raw_opts, list) else [],
        )
        options = _format_options(raw_opts, qtype)
        answer = _format_answer(raw_ans, qtype)
        if qtype == "single" and len(answer) > 1 and all(c in _LETTERS for c in answer):
            qtype = "multi"
        explanation = str(raw.get("explanation") or raw.get("analysis") or raw.get("resolve") or "").strip() or None
        chapter = str(raw.get("chapter") or default_chapter or "").strip() or None
        tag = str(raw.get("tag") or raw.get("knowledge_point") or "").strip() or None
        source_label = str(raw.get("source") or "").strip() or None
        ext_id = str(raw.get("id") or "").strip() or None
        parsed.append(
            {
                "external_id": ext_id,
                "chapter": chapter,
                "question_type": qtype,
                "stem": stem,
                "options": options,
                "answer": answer or "待确认",
                "explanation": explanation,
                "source_label": source_label,
                "tag": tag,
            }
        )
    return parsed


def _parse_csv_bytes(raw_bytes: bytes) -> list[dict[str, Any]]:
    text = raw_bytes.decode("utf-8-sig", errors="replace")
    reader = csv.DictReader(io.StringIO(text))
    rows: list[dict[str, Any]] = []
    for row in reader:
        norm = {str(k or "").strip().lower(): (v or "").strip() for k, v in row.items()}
        stem = norm.get("stem") or norm.get("question") or norm.get("题干") or norm.get("题目") or ""
        if not stem:
            continue
        opts: list[str] = []
        for letter in ("a", "b", "c", "d", "e"):
            val = norm.get(letter) or norm.get(f"option_{letter}") or norm.get(f"选项{letter}")
            if val:
                opts.append(f"{letter.upper()}. {val}")
        if not opts and (norm.get("options") or norm.get("选项")):
            raw_opt = norm.get("options") or norm.get("选项") or ""
            opts = [p.strip() for p in re.split(r"[|;\n]+", raw_opt) if p.strip()]
        ans = norm.get("answer") or norm.get("ans") or norm.get("答案") or ""
        qtype = _normalize_qtype(norm.get("type") or norm.get("题型"), ans, opts)
        rows.append(
            {
                "external_id": norm.get("id") or None,
                "chapter": norm.get("chapter") or norm.get("章节") or None,
                "question_type": qtype,
                "stem": stem,
                "options": _format_options(opts, qtype),
                "answer": _format_answer(ans, qtype) or "待确认",
                "explanation": norm.get("explanation") or norm.get("analysis") or norm.get("解析") or None,
                "source_label": norm.get("source") or norm.get("来源") or None,
                "tag": norm.get("tag") or norm.get("考点") or None,
            }
        )
    return rows


def _parse_plain_text_questions(text: str) -> list[dict[str, Any]]:
    """Zero-token rule-based parser for Markdown / TXT / text-layer PDF exam banks."""
    raw_lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    line_freq = Counter(raw_lines)
    lines = [ln for ln in raw_lines if not (len(ln) <= 12 and line_freq[ln] >= 6)]

    body_lines = lines
    answer_key: dict[tuple[str, int], str] = {}
    ans_section_idx = next(
        (i for i, ln in enumerate(lines) if re.search(r"[\[【]?参考答案[\]】]?|^答案[:：]?\s*$", ln)),
        None,
    )
    if ans_section_idx is not None and ans_section_idx > len(lines) // 4:
        body_lines = lines[:ans_section_idx]
        ans_lines = lines[ans_section_idx + 1 :]
        cur_sec = "single"
        for ln in ans_lines:
            if "多选" in ln or "多项" in ln:
                cur_sec = "multi"
            elif "单选" in ln or "单项" in ln:
                cur_sec = "single"
            elif "判断" in ln:
                cur_sec = "judge"
            for m in re.finditer(r"(\d+)\s*[、\.．]\s*([A-E]+|正确|错误|对|错)", ln):
                answer_key[(cur_sec, int(m.group(1)))] = m.group(2).strip()

    parsed: list[dict[str, Any]] = []
    cur_section = "single"
    cur_q: dict[str, Any] | None = None

    def _flush():
        nonlocal cur_q
        if not cur_q or not cur_q["stem"].strip():
            cur_q = None
            return
        stem = cur_q["stem"].strip()
        ans = cur_q.get("answer", "").strip()
        if not ans:
            m_inline = re.search(r"[（(]\s*([A-E]{1,5}|正确|错误|对|错)\s*[)）]", stem)
            if m_inline:
                ans = m_inline.group(1).strip()
                stem = stem[: m_inline.start()] + "（ ）" + stem[m_inline.end() :]
        if not ans and (cur_q["section"], cur_q["num"]) in answer_key:
            ans = answer_key[(cur_q["section"], cur_q["num"])]
        qtype = _normalize_qtype(cur_q["section"], ans, cur_q["options"])
        parsed.append(
            {
                "external_id": f"txt-{len(parsed) + 1}",
                "chapter": cur_q.get("chapter"),
                "question_type": qtype,
                "stem": stem,
                "options": _format_options(cur_q["options"], qtype),
                "answer": _format_answer(ans, qtype) or "待确认",
                "explanation": (cur_q.get("explanation") or "").strip() or None,
                "source_label": "导入文本题库",
                "tag": None,
            }
        )
        cur_q = None

    for ln in body_lines:
        if re.match(r"^[一二三四五六七八九十]+[、\.．]", ln):
            _flush()
            if "多选" in ln or "多项" in ln:
                cur_section = "multi"
            elif "判断" in ln:
                cur_section = "judge"
            elif "简答" in ln or "辨析" in ln or "论述" in ln or "材料" in ln:
                cur_section = "short_answer"
            else:
                cur_section = "single"
            continue

        m_q = re.match(r"^(\d+)\s*[、\.．]\s*(.+)$", ln)
        if m_q and not re.match(r"^\d{4}年", ln):
            _flush()
            cur_q = {
                "num": int(m_q.group(1)),
                "section": cur_section,
                "stem": m_q.group(2).strip(),
                "options": [],
                "answer": "",
                "explanation": "",
            }
            continue

        if cur_q is None:
            continue

        m_ans = re.match(r"^(?:答案|参考答案)[:：]\s*(.+)$", ln)
        if m_ans:
            cur_q["answer"] = m_ans.group(1).strip()
            continue

        m_exp = re.match(r"^(?:解析|详解)[:：]\s*(.+)$", ln)
        if m_exp:
            cur_q["explanation"] = m_exp.group(1).strip()
            continue

        opt_matches = list(re.finditer(r"(?:^|\s)([A-E])\s*[、\.．]\s*", ln))
        if opt_matches:
            for i, om in enumerate(opt_matches):
                start = om.end()
                end = opt_matches[i + 1].start() if i + 1 < len(opt_matches) else len(ln)
                body = ln[start:end].strip()
                if body:
                    cur_q["options"].append(f"{om.group(1).upper()}. {body}")
            continue

        if cur_q["answer"] and cur_section == "short_answer":
            cur_q["answer"] += "\n" + ln
        elif cur_q["options"]:
            cur_q["options"][-1] += " " + ln
        else:
            cur_q["stem"] += " " + ln

    _flush()
    return parsed


def parse_uploaded_bank_bytes(filename: str, data: bytes) -> tuple[str, list[dict[str, Any]]]:
    """Parse uploaded JSON, ZIP (of JSON/CSV/MD/TXT), CSV, MD/TXT, or text-layer PDF into normalized questions."""
    lower = filename.lower()
    if lower.endswith(".json"):
        try:
            obj = json.loads(data.decode("utf-8-sig"))
        except Exception as exc:
            raise HTTPException(status_code=400, detail=f"JSON 题库解析失败：{exc}") from exc
        return "json", _parse_json_records(obj)

    if lower.endswith(".zip"):
        all_rows: list[dict[str, Any]] = []
        try:
            with zipfile.ZipFile(io.BytesIO(data)) as zf:
                for name in sorted(zf.namelist()):
                    if name.endswith("/") or "__MACOSX" in name:
                        continue
                    sub_lower = name.lower()
                    raw = zf.read(name)
                    if sub_lower.endswith(".json"):
                        try:
                            obj = json.loads(raw.decode("utf-8-sig"))
                            all_rows.extend(
                                _parse_json_records(
                                    obj,
                                    default_chapter=name.split("/")[-1].removesuffix(".json"),
                                )
                            )
                        except Exception:
                            continue
                    elif sub_lower.endswith(".csv"):
                        all_rows.extend(_parse_csv_bytes(raw))
                    elif sub_lower.endswith((".md", ".txt")):
                        all_rows.extend(_parse_plain_text_questions(raw.decode("utf-8-sig", errors="replace")))
        except zipfile.BadZipFile as exc:
            raise HTTPException(status_code=400, detail=f"ZIP 压缩包损坏：{exc}") from exc
        return "zip", all_rows

    if lower.endswith(".csv"):
        return "csv", _parse_csv_bytes(data)

    if lower.endswith((".md", ".txt")):
        return "md", _parse_plain_text_questions(data.decode("utf-8-sig", errors="replace"))

    if lower.endswith(".pdf"):
        try:
            doc = fitz.open(stream=data, filetype="pdf")
        except Exception as exc:
            raise HTTPException(status_code=400, detail=f"PDF 打开失败：{exc}") from exc
        try:
            full_text = "\n".join(page.get_text("text") or "" for page in doc)
            parsed = _parse_plain_text_questions(full_text)
            if not parsed:
                # Scanned / watermark-only PDF: run local zero-token RapidOCR with watermark cleanup
                ocr_text = _ocr_scanned_pdf_zero_token(doc)
                if ocr_text.strip():
                    parsed = _parse_plain_text_questions(ocr_text)
        finally:
            doc.close()
        if not parsed:
            raise HTTPException(
                status_code=422,
                detail="未从该 PDF 中识别出标准题干结构（已尝试文本层提取与本地免费 OCR）。请确认页面清晰度或改用 JSON/ZIP/TXT 题库。",
            )
        return "pdf", parsed

    raise HTTPException(status_code=400, detail="支持导入 .json / .zip / .csv / .md / .txt / 文本型 .pdf 题库文件")


async def import_question_bank_from_rows(
    db: AsyncSession,
    user: User,
    name: str,
    rows: list[dict[str, Any]],
    source_format: str = "json",
    subject: str | None = None,
) -> dict[str, Any]:
    if not rows:
        raise HTTPException(status_code=400, detail="未在文件中解析到有效题目，请检查格式。")

    deduped: list[dict[str, Any]] = []
    seen_stems: set[str] = set()
    for r in rows:
        st = re.sub(r"\s+", "", r["stem"])
        if st in seen_stems:
            continue
        seen_stems.add(st)
        deduped.append(r)

    bank = QuestionBank(
        id=new_id(),
        user_id=user.id,
        name=name.strip() or "导入题库",
        subject=subject,
        source_format=source_format,
        question_count=len(deduped),
    )
    db.add(bank)
    await db.flush()

    objs = [
        BankQuestion(
            id=new_id(),
            bank_id=bank.id,
            user_id=user.id,
            external_id=r.get("external_id"),
            chapter=r.get("chapter"),
            question_type=r["question_type"],
            stem=r["stem"],
            options_json=r.get("options") or [],
            answer=r["answer"],
            explanation=r.get("explanation"),
            source_label=r.get("source_label"),
            tag=r.get("tag"),
            search_text=_build_search_text(
                r["stem"],
                r.get("options") or [],
                r.get("explanation"),
                r.get("tag"),
                r.get("source_label"),
                r.get("chapter"),
            ),
        )
        for r in deduped
    ]
    db.add_all(objs)
    await db.commit()
    await db.refresh(bank)
    return {
        "bank": serialize_bank(bank),
        "imported_count": len(deduped),
        "sample_questions": [
            {
                "stem": o.stem,
                "question_type": o.question_type,
                "answer": o.answer,
                "chapter": o.chapter,
            }
            for o in objs[:5]
        ],
    }


def _ocr_scanned_pdf_zero_token(doc: fitz.Document, max_pages: int = 30) -> str:
    """Zero-token local CPU OCR for scanned/watermark-only exam PDFs via RapidOCR."""
    try:
        from PIL import Image
        from rapidocr_onnxruntime import RapidOCR
    except ImportError:
        return ""

    engine = RapidOCR()
    pages_out: list[str] = []
    limit = min(len(doc), max_pages)
    for pno in range(limit):
        page = doc[pno]
        pix = page.get_pixmap(dpi=180, alpha=False)
        img = Image.frombytes("RGB", [pix.width, pix.height], pix.samples)
        # Filter faint light-gray diagonal watermarks (e.g. "高数帮") while keeping black & red text
        px = img.load()
        if px is not None:
            w, h = img.size
            for y in range(h):
                for x in range(w):
                    r, g, b = px[x, y]
                    # Faint neutral gray watermark: all channels bright & low saturation
                    if r > 195 and g > 195 and b > 195 and max(r, g, b) - min(r, g, b) < 25:
                        px[x, y] = (255, 255, 255)
        buf = io.BytesIO()
        img.save(buf, format="PNG")
        res, _ = engine(buf.getvalue())
        if not res:
            continue
        # Sort boxes top-to-bottom, left-to-right into lines
        items = []
        for box, txt, _score in res:
            if not txt or not txt.strip():
                continue
            ys = [pt[1] for pt in box]
            xs = [pt[0] for pt in box]
            items.append((min(ys), min(xs), txt.strip()))
        items.sort(key=lambda t: (round(t[0] / 18.0), t[1]))
        lines: list[str] = []
        last_y = -999.0
        for y, _x, txt in items:
            if abs(y - last_y) <= 14.0 and lines:
                lines[-1] += " " + txt
            else:
                lines.append(txt)
                last_y = y
        pages_out.append("\n".join(lines))
    return "\n".join(pages_out)


def _extract_clean_common_phrases(query_text: str, doc_text: str) -> list[str]:
    """Find human-readable overlapping Chinese phrases (>= 4 chars) without broken fragments."""
    q_runs = re.findall(r"[\u4e00-\u9fff]{4,}", query_text)
    d_clean = re.sub(r"\s+", "", doc_text)
    found: list[str] = []
    for run in q_runs:
        n = len(run)
        i = 0
        while i <= n - 4:
            # Grow longest match starting at i
            best_len = 0
            for length in range(min(12, n - i), 3, -1):
                sub = run[i : i + length]
                if sub in d_clean:
                    best_len = length
                    break
            if best_len >= 4:
                phrase = run[i : i + best_len].strip("的是在和与了有为以对就也都而及或把被让从到")
                if len(phrase) >= 3 and phrase not in found:
                    found.append(phrase)
                i += best_len
            else:
                i += 1
    found.sort(key=len, reverse=True)
    return found[:4]


def _extract_tokens(text: str) -> tuple[Counter[str], list[str]]:
    """Extract weighted Chinese n-grams (2-gram, 3-gram) + high-value concept phrases."""
    cleaned = re.sub(r"[^\u4e00-\u9fffA-Za-z0-9《》“”]", " ", text)
    tokens: Counter[str] = Counter()

    phrases: list[str] = []
    for m in _KEY_PHRASE_RE.finditer(cleaned):
        ph = m.group(0).strip("《》“”")
        if len(ph) >= 2:
            phrases.append(ph)
            tokens[ph] += 3

    for run in re.findall(r"[\u4e00-\u9fff]{2,}", cleaned):
        n = len(run)
        for i in range(n - 1):
            bg = run[i : i + 2]
            if bg[0] in _CN_STOPWORDS and bg[1] in _CN_STOPWORDS:
                continue
            tokens[bg] += 1
        for i in range(n - 2):
            tg = run[i : i + 3]
            if all(ch in _CN_STOPWORDS for ch in tg):
                continue
            tokens[tg] += 2

    for w in re.findall(r"[A-Za-z0-9]{2,}", cleaned.lower()):
        tokens[w] += 2

    return tokens, phrases


async def match_bank_questions_for_excerpts(
    db: AsyncSession,
    user: User,
    excerpts: list[dict[str, Any]],
    question_types: list[str] | None = None,
    requested_count: int = 5,
    bank_ids: list[str] | None = None,
    min_score: float = 0.08,
) -> list[dict[str, Any]]:
    """Retrieve best-matching questions from the user's uploaded question banks (0 tokens!)."""
    q = select(BankQuestion, QuestionBank.name).join(
        QuestionBank, BankQuestion.bank_id == QuestionBank.id
    ).where(BankQuestion.user_id == user.id)
    if bank_ids:
        q = q.where(BankQuestion.bank_id.in_(bank_ids))
    if question_types:
        q = q.where(BankQuestion.question_type.in_(question_types))

    rows = list((await db.execute(q)).all())
    if not rows:
        return []

    combined_query = "\n".join(
        (ex.get("text") or "").strip() for ex in excerpts if (ex.get("text") or "").strip()
    )
    if not combined_query:
        return []

    q_tokens, q_phrases = _extract_tokens(combined_query)
    if not q_tokens:
        return []

    doc_freq: Counter[str] = Counter()
    doc_token_maps: list[tuple[BankQuestion, str, Counter[str], list[str]]] = []
    q_key_set = set(q_tokens.keys())

    for bq, bname in rows:
        d_tokens, d_phrases = _extract_tokens(bq.search_text or bq.stem)
        overlap = q_key_set.intersection(d_tokens.keys())
        if not overlap:
            continue
        for tok in overlap:
            doc_freq[tok] += 1
        doc_token_maps.append((bq, bname, d_tokens, d_phrases))

    if not doc_token_maps:
        return []

    total_docs = max(len(rows), 1)
    q_norm = sum(
        (w * (math.log((total_docs + 1) / (doc_freq.get(t, 0) + 1)) + 1.0)) ** 2
        for t, w in q_tokens.items()
    )
    q_norm = math.sqrt(q_norm) or 1.0

    excerpt_tokens = [
        (ex, set(_extract_tokens((ex.get("text") or "").strip())[0].keys()))
        for ex in excerpts
    ]

    scored: list[tuple[float, BankQuestion, str, list[str], dict[str, Any]]] = []
    for bq, bname, d_tokens, d_phrases in doc_token_maps:
        dot = 0.0
        d_norm_sq = 0.0
        matched_terms: list[tuple[float, str]] = []
        for t, dw in d_tokens.items():
            idf = math.log((total_docs + 1) / (doc_freq.get(t, 0) + 1)) + 1.0
            d_tf_idf = dw * idf
            d_norm_sq += d_tf_idf * d_tf_idf
            if t in q_tokens:
                qw = q_tokens[t] * idf
                contrib = qw * d_tf_idf
                dot += contrib
                matched_terms.append((contrib, t))

        cosine = dot / (q_norm * (math.sqrt(d_norm_sq) or 1.0))
        bonus = 0.0
        if bq.tag and bq.tag in combined_query:
            bonus += 0.25
        shared_phrases = [p for p in set(q_phrases) if p in (bq.search_text or bq.stem)]
        bonus += min(0.30, 0.12 * len(shared_phrases))

        final_score = min(0.99, cosine * 2.2 + bonus)
        if final_score < min_score:
            continue

        # Pick clean, human-readable matched concept keywords (NO broken 2-3 char fragments!)
        common_phrases = _extract_clean_common_phrases(combined_query, bq.search_text or bq.stem)
        keywords: list[str] = []
        candidates = (
            ([bq.tag] if bq.tag and (bq.tag in combined_query or any(bq.tag in p for p in shared_phrases)) else [])
            + sorted(set(shared_phrases), key=len, reverse=True)
            + common_phrases
        )
        for kw in candidates:
            if kw and kw not in keywords and not any(kw in existing for existing in keywords):
                keywords.append(kw)
            if len(keywords) >= 3:
                break
        if not keywords and bq.tag:
            keywords = [bq.tag]

        best_ex = excerpts[0]
        best_ov = -1
        d_key_set = set(d_tokens.keys())
        for ex, ex_set in excerpt_tokens:
            ov = len(ex_set.intersection(d_key_set))
            if ov > best_ov:
                best_ov = ov
                best_ex = ex

        scored.append((final_score, bq, bname, keywords, best_ex))

    scored.sort(key=lambda x: x[0], reverse=True)
    selected = scored[: max(1, min(requested_count, 30))]

    results: list[dict[str, Any]] = []
    for score, bq, bname, keywords, best_ex in selected:
        results.append(
            {
                "bank_question": bq,
                "bank_name": bname,
                "match_score": round(score, 3),
                "matched_keywords": keywords,
                "anchor_excerpt": best_ex,
            }
        )
    return results


async def list_user_banks(db: AsyncSession, user: User) -> dict[str, Any]:
    res = await db.execute(
        select(QuestionBank)
        .where(QuestionBank.user_id == user.id)
        .order_by(QuestionBank.updated_at.desc())
    )
    banks = list(res.scalars().all())
    return {
        "banks": [serialize_bank(b) for b in banks],
        "total_questions": sum(b.question_count for b in banks),
    }


async def _ocr_pdf_pages_with_vlm(
    doc: fitz.Document,
    vision_provider: Any,
    start_idx: int,
    end_idx: int,
) -> list[dict[str, Any]]:
    """Convert scanned or formula-heavy PDF pages into structured questions via VLM with bounded concurrency."""
    sem = asyncio.Semaphore(3)
    page_indices = list(range(start_idx, end_idx))

    async def _process_page(pno: int) -> tuple[int, list[dict[str, Any]]]:
        page = doc[pno]
        pix = page.get_pixmap(dpi=150, alpha=False)
        img_bytes = pix.tobytes("jpeg", jpg_quality=88)
        prompt = (
            f"这是题库 PDF 第 {pno + 1} 页。请完整提取这一页上出现的所有题目（单选题、多选题、判断题、简答/计算题），"
            "保留完整 A/B/C/D 选项与数学 LaTeX 公式；如果页面中或末尾附带答案请一并填进 ai_suggested_answer，"
            "并在 explanation 中给出简明解析。忽略页眉、页脚和灰色水印。"
        )
        async with sem:
            try:
                drafts = await vision_provider.extract_from_image(
                    image_bytes=img_bytes,
                    mime_type="image/jpeg",
                    filename=f"page_{pno + 1}.jpg",
                    custom_prompt=prompt,
                )
            except Exception:
                drafts = []
        rows: list[dict[str, Any]] = []
        for d in drafts:
            stem = (d.stem or "").strip()
            if not stem:
                continue
            qtype = _normalize_qtype(d.question_type, d.ai_suggested_answer or "", d.options or [])
            opts = _format_options(d.options or [], qtype)
            ans = _format_answer(d.ai_suggested_answer or "", qtype)
            rows.append(
                {
                    "external_id": f"p{pno + 1}-{len(rows) + 1}",
                    "chapter": d.subject or f"第 {pno + 1} 页",
                    "question_type": qtype,
                    "stem": stem,
                    "options": opts,
                    "answer": ans or "待确认",
                    "explanation": (d.explanation or "").strip() or None,
                    "source_label": f"PDF 第 {pno + 1} 页 (AI 转换)",
                    "tag": (d.tags[0] if getattr(d, "tags", None) else None),
                }
            )
        return pno, rows

    results = await asyncio.gather(*(_process_page(p) for p in page_indices))
    results.sort(key=lambda pair: pair[0])
    merged: list[dict[str, Any]] = []
    for _, page_rows in results:
        merged.extend(page_rows)
    return merged


async def parse_uploaded_bank_bytes_async(
    filename: str,
    data: bytes,
    parse_mode: str = "auto",
    page_start: int | None = None,
    page_end: int | None = None,
    vision_provider: Any = None,
) -> tuple[str, list[dict[str, Any]], dict[str, Any]]:
    """Async bank converter supporting zero-token text PDF, scanned/formula AI PDF, JSON, ZIP, CSV, and MD."""
    lower = filename.lower()
    if not lower.endswith(".pdf"):
        fmt, rows = parse_uploaded_bank_bytes(filename, data)
        return fmt, rows, {"parse_mode_used": "local", "total_pages": 0, "processed_pages": 0}

    try:
        doc = fitz.open(stream=data, filetype="pdf")
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f"PDF 打开失败：{exc}") from exc

    mode = (parse_mode or "auto").strip().lower()
    if mode not in ("auto", "local", "ai"):
        mode = "auto"

    try:
        total_pages = len(doc)
        if total_pages == 0:
            raise HTTPException(status_code=400, detail="PDF 没有任何页面")
        s_idx = max(0, (page_start - 1) if page_start else 0)
        if s_idx >= total_pages:
            s_idx = 0
        e_idx = min(total_pages, page_end if page_end else total_pages)
        if e_idx <= s_idx:
            e_idx = min(total_pages, s_idx + 1)

        has_live_vlm = vision_provider is not None and hasattr(vision_provider, "client")

        # 1. Explicit AI mode (cap single batch to 15 pages to prevent token explosion)
        if mode == "ai":
            if not has_live_vlm:
                raise HTTPException(
                    status_code=400,
                    detail="当前未配置云端多模态 VLM，请切换为「本地零 Token 解析」或先在后端配置 API Key。",
                )
            ai_end = min(e_idx, s_idx + 15)
            rows = await _ocr_pdf_pages_with_vlm(doc, vision_provider, s_idx, ai_end)
            if not rows:
                raise HTTPException(status_code=422, detail="AI 未在指定页面范围内识别到题目，请检查页码范围或清晰度。")
            return "pdf", rows, {
                "parse_mode_used": "ai_vlm",
                "total_pages": total_pages,
                "processed_pages": ai_end - s_idx,
                "page_range": f"{s_idx + 1}-{ai_end}",
            }

        # 2. Try fast zero-token text layer first (for both auto and local)
        full_text = "\n".join((doc[p].get_text("text") or "") for p in range(s_idx, e_idx))
        parsed = _parse_plain_text_questions(full_text) if len(full_text.strip()) >= 40 else []
        if parsed:
            return "pdf", parsed, {
                "parse_mode_used": "local_text",
                "total_pages": total_pages,
                "processed_pages": e_idx - s_idx,
                "page_range": f"{s_idx + 1}-{e_idx}",
            }

        # 3. Scanned / watermark-only PDF: prefer live VLM in auto mode (faster & much cleaner options/formulas)
        if mode == "auto" and has_live_vlm:
            ai_end = min(e_idx, s_idx + 12)
            rows = await _ocr_pdf_pages_with_vlm(doc, vision_provider, s_idx, ai_end)
            if rows:
                return "pdf", rows, {
                    "parse_mode_used": "ai_vlm",
                    "total_pages": total_pages,
                    "processed_pages": ai_end - s_idx,
                    "page_range": f"{s_idx + 1}-{ai_end}",
                }

        # 4. Fallback: local zero-token RapidOCR
        sub_ocr = await asyncio.to_thread(_ocr_scanned_pdf_zero_token, doc, min(e_idx, 30))
        parsed = _parse_plain_text_questions(sub_ocr) if sub_ocr.strip() else []
        if parsed:
            return "pdf", parsed, {
                "parse_mode_used": "local_ocr",
                "total_pages": total_pages,
                "processed_pages": min(e_idx - s_idx, 30),
                "page_range": f"{s_idx + 1}-{min(e_idx, 30)}",
            }

        raise HTTPException(
            status_code=422,
            detail="未从该 PDF 中识别出标准题干结构。若是扫描件或数学公式 PDF，建议选择「AI 高精度转换」并指定页码范围。",
        )
    finally:
        doc.close()


async def list_bank_questions(
    db: AsyncSession,
    user: User,
    bank_id: str,
    question_type: str | None = None,
    chapter: str | None = None,
    keyword: str | None = None,
    shuffle: bool = False,
    limit: int | None = None,
) -> dict[str, Any]:
    bank_res = await db.execute(
        select(QuestionBank).where(QuestionBank.id == bank_id, QuestionBank.user_id == user.id)
    )
    bank = bank_res.scalar_one_or_none()
    if bank is None:
        raise HTTPException(status_code=404, detail="题库不存在")

    all_res = await db.execute(
        select(BankQuestion)
        .where(BankQuestion.bank_id == bank_id, BankQuestion.user_id == user.id)
        .order_by(BankQuestion.id.asc())
    )
    all_rows = list(all_res.scalars().all())

    type_counts: dict[str, int] = {"single": 0, "multi": 0, "judge": 0, "short_answer": 0}
    chapters_seen: list[str] = []
    for r in all_rows:
        type_counts[r.question_type] = type_counts.get(r.question_type, 0) + 1
        if r.chapter and r.chapter not in chapters_seen:
            chapters_seen.append(r.chapter)

    filtered = all_rows
    if question_type and question_type != "all":
        filtered = [r for r in filtered if r.question_type == question_type]
    if chapter and chapter != "all":
        filtered = [r for r in filtered if r.chapter == chapter]
    if keyword and keyword.strip():
        kw = keyword.strip().lower()
        filtered = [r for r in filtered if kw in (r.search_text or r.stem).lower()]

    if shuffle:
        filtered = list(filtered)
        random.shuffle(filtered)
    if limit and limit > 0:
        filtered = filtered[:limit]

    return {
        "bank": serialize_bank(bank),
        "total_count": len(all_rows),
        "filtered_count": len(filtered),
        "type_counts": type_counts,
        "chapters": chapters_seen,
        "questions": [serialize_bank_question(q, index=i + 1) for i, q in enumerate(filtered)],
    }


def _render_bank_markdown(bank: QuestionBank, rows: list[BankQuestion]) -> str:
    type_meta = [
        ("single", "一、单选题"),
        ("multi", "二、多选题"),
        ("judge", "三、判断题"),
        ("short_answer", "四、简答 / 解答题"),
    ]
    lines: list[str] = [
        f"# {bank.name}",
        "",
        f"> 学科：{bank.subject or '通用'} · 来源：{bank.source_format.upper()} · 共 {len(rows)} 题",
        "",
    ]
    grouped: dict[str, list[BankQuestion]] = {k: [] for k, _ in type_meta}
    for r in rows:
        grouped.setdefault(r.question_type, []).append(r)

    q_num = 1
    for qtype, heading in type_meta:
        bucket = grouped.get(qtype) or []
        if not bucket:
            continue
        lines.append(f"## {heading}（{len(bucket)} 题）")
        lines.append("")
        for q in bucket:
            ch_tag = f" `[{q.chapter}]`" if q.chapter else ""
            lines.append(f"**{q_num}.** {q.stem}{ch_tag}")
            for opt in (q.options_json or []):
                lines.append(f"- {opt}")
            lines.append(f"- **答案**：{q.answer}")
            if q.explanation:
                lines.append(f"- **解析**：{q.explanation}")
            lines.append("")
            q_num += 1
    return "\n".join(lines).strip() + "\n"


async def export_bank_payload(
    db: AsyncSession,
    user: User,
    bank_id: str,
    fmt: str = "markdown",
) -> dict[str, Any]:
    bank_res = await db.execute(
        select(QuestionBank).where(QuestionBank.id == bank_id, QuestionBank.user_id == user.id)
    )
    bank = bank_res.scalar_one_or_none()
    if bank is None:
        raise HTTPException(status_code=404, detail="题库不存在")

    q_res = await db.execute(
        select(BankQuestion)
        .where(BankQuestion.bank_id == bank_id, BankQuestion.user_id == user.id)
        .order_by(BankQuestion.id.asc())
    )
    rows = list(q_res.scalars().all())
    norm_fmt = (fmt or "markdown").strip().lower()
    if norm_fmt == "json":
        payload = {
            "name": bank.name,
            "subject": bank.subject,
            "source_format": bank.source_format,
            "question_count": len(rows),
            "questions": [
                {
                    "id": r.external_id or r.id,
                    "chapter": r.chapter,
                    "type": r.question_type,
                    "stem": r.stem,
                    "options": r.options_json or [],
                    "answer": r.answer,
                    "explanation": r.explanation,
                    "source": r.source_label,
                    "tag": r.tag,
                }
                for r in rows
            ],
        }
        return {
            "format": "json",
            "filename": f"{bank.name}.json",
            "content": json.dumps(payload, ensure_ascii=False, indent=2),
            "question_count": len(rows),
        }

    return {
        "format": "markdown",
        "filename": f"{bank.name}.md",
        "content": _render_bank_markdown(bank, rows),
        "question_count": len(rows),
    }


def _normalize_submitted_answer(raw: str | None, qtype: str) -> str:
    s = (raw or "").strip()
    if not s:
        return ""
    if qtype == "judge":
        low = s.lower()
        if low in ("a", "true", "t", "1", "对", "正确", "√"):
            return "A"
        if low in ("b", "false", "f", "0", "错", "错误", "×"):
            return "B"
    if qtype in ("single", "multi"):
        letters = sorted(set(re.findall(r"[A-J]", s.upper())))
        if letters:
            return "".join(letters)
    return re.sub(r"\s+", "", s).lower()


async def submit_bank_question_answer(
    db: AsyncSession,
    user: User,
    bank_id: str,
    question_id: str,
    user_answer: str | None = None,
    self_rating: str | None = None,
    add_to_mistakes_if_wrong: bool = True,
    force_add_to_mistakes: bool = False,
) -> dict[str, Any]:
    bank_res = await db.execute(
        select(QuestionBank).where(QuestionBank.id == bank_id, QuestionBank.user_id == user.id)
    )
    bank = bank_res.scalar_one_or_none()
    if bank is None:
        raise HTTPException(status_code=404, detail="题库不存在")

    q_res = await db.execute(
        select(BankQuestion).where(
            BankQuestion.id == question_id,
            BankQuestion.bank_id == bank_id,
            BankQuestion.user_id == user.id,
        )
    )
    bq = q_res.scalar_one_or_none()
    if bq is None:
        raise HTTPException(status_code=404, detail="题目不存在")

    is_correct: bool | None = None
    if self_rating in ("mastered", "correct"):
        is_correct = True
    elif self_rating in ("wrong", "again"):
        is_correct = False
    elif bq.question_type in ("single", "multi", "judge") and bq.answer and bq.answer != "待确认":
        norm_user = _normalize_submitted_answer(user_answer, bq.question_type)
        norm_std = _normalize_submitted_answer(bq.answer, bq.question_type)
        if norm_user and norm_std:
            is_correct = norm_user == norm_std

    added_to_mistakes = False
    study_item_id: str | None = None
    mistake_id: str | None = None

    should_record_mistake = force_add_to_mistakes or (
        add_to_mistakes_if_wrong and is_correct is False
    )
    if should_record_mistake:
        # Reuse existing StudyItem if this bank question was already synced into items
        existing_res = await db.execute(
            select(StudyItem).where(
                StudyItem.user_id == user.id,
                StudyItem.deleted_at.is_(None),
                StudyItem.stem == bq.stem,
            )
        )
        study_item = existing_res.scalars().first()
        if study_item is None:
            tags = [t for t in [bq.tag, bq.chapter, bank.name] if t and str(t).strip()][:4]
            study_item = StudyItem(
                id=new_id(),
                user_id=user.id,
                item_type="question",
                source_status="linked",
                title=(bq.stem[:18] + "…") if len(bq.stem) > 18 else bq.stem,
                stem=bq.stem,
                options_json=bq.options_json or [],
                question_type=bq.question_type,
                ai_suggested_answer=bq.answer if bq.answer != "待确认" else None,
                confirmed_answer=bq.answer if bq.answer != "待确认" else None,
                explanation=bq.explanation,
                subject=bank.subject or "题库",
                chapter=bq.chapter,
                tags_json=tags,
                review_state="ready",
            )
            db.add(study_item)
            await db.flush()
        study_item_id = study_item.id
        m_out = await add_manual_mistake(db, user, study_item.id, ["题库刷题答错"])
        mistake_id = m_out.get("id")
        added_to_mistakes = True

    return {
        "question_id": bq.id,
        "is_correct": is_correct,
        "correct_answer": bq.answer,
        "explanation": bq.explanation,
        "added_to_mistakes": added_to_mistakes,
        "study_item_id": study_item_id,
        "mistake_id": mistake_id,
    }


async def delete_user_bank(db: AsyncSession, user: User, bank_id: str) -> dict[str, Any]:
    res = await db.execute(
        select(QuestionBank).where(QuestionBank.id == bank_id, QuestionBank.user_id == user.id)
    )
    bank = res.scalar_one_or_none()
    if bank is None:
        raise HTTPException(status_code=404, detail="题库不存在")
    await db.execute(delete(BankQuestion).where(BankQuestion.bank_id == bank_id))
    await db.delete(bank)
    await db.commit()
    return {"deleted_bank_id": bank_id}
