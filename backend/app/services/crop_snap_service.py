"""Pixel-exact question crop snapping using cached local RapidOCR line boxes.

VLMs like Qwen excel at reading dense multi-question exam pages and LaTeX math,
but their estimated bounding-box coordinates often drift by 1 question (~5-8%) on
10+ question sheets. This module runs local zero-token RapidOCR once per uploaded
image (cached next to the image), then snaps each question's crop box tightly to
its exact printed text lines — falling back cleanly to the VLM's crop_rect for
cursive handwritten pages where local OCR has low recall.
"""

from __future__ import annotations

import io
import json
import re
from pathlib import Path
from typing import Any

from PIL import Image, ImageOps

_OCR_INSTANCE = None
_MEM_CACHE: dict[str, list[dict[str, Any]]] = {}

# Question-start patterns like "8.设...", "14.设...", "(5)设...", "17.(本题..."
_Q_START_RE = re.compile(r"^\s*(?:\(?\d{1,2}\)?[\.．、\)]|【例\s*\d)")


def _get_rapidocr():
    global _OCR_INSTANCE
    if _OCR_INSTANCE is None:
        from rapidocr_onnxruntime import RapidOCR

        _OCR_INSTANCE = RapidOCR()
    return _OCR_INSTANCE


def _clean_text_for_match(text: str) -> str:
    """Strip LaTeX commands, punctuation, and whitespace to compare pure content characters."""
    s = text or ""
    s = re.sub(r"\\[A-Za-z]+", "", s)
    s = re.sub(r"[^0-9A-Za-z\u4e00-\u9fff]+", "", s)
    return s.lower()


def _cjk_only(text: str) -> str:
    return "".join(re.findall(r"[\u4e00-\u9fff]+", text or ""))


def _bigrams(s: str) -> set[str]:
    if len(s) < 2:
        return {s} if s else set()
    return {s[i : i + 2] for i in range(len(s) - 1)}


def get_or_extract_ocr_lines(
    asset_id: str,
    raw_bytes: bytes,
    cache_path: Path | None = None,
) -> list[dict[str, Any]]:
    """Return normalized [0..1] text lines for an image, cached in memory and on disk."""
    if asset_id in _MEM_CACHE:
        return _MEM_CACHE[asset_id]

    if cache_path and cache_path.exists():
        try:
            data = json.loads(cache_path.read_text(encoding="utf-8"))
            if isinstance(data, list):
                _MEM_CACHE[asset_id] = data
                return data
        except Exception:
            pass

    try:
        import numpy as np

        with Image.open(io.BytesIO(raw_bytes)) as im:
            im = ImageOps.exif_transpose(im).convert("RGB")
            w, h = im.size
            arr = np.array(im)

        result, _ = _get_rapidocr()(arr)
        lines: list[dict[str, Any]] = []
        for box, txt, score in result or []:
            if not txt or float(score) < 0.45:
                continue
            xs = [float(p[0]) for p in box]
            ys = [float(p[1]) for p in box]
            lines.append(
                {
                    "x0": round(max(0.0, min(xs) / w), 4),
                    "y0": round(max(0.0, min(ys) / h), 4),
                    "x1": round(min(1.0, max(xs) / w), 4),
                    "y1": round(min(1.0, max(ys) / h), 4),
                    "text": str(txt).strip(),
                }
            )
        lines.sort(key=lambda r: (r["y0"], r["x0"]))
        _MEM_CACHE[asset_id] = lines
        if cache_path:
            try:
                cache_path.parent.mkdir(parents=True, exist_ok=True)
                cache_path.write_text(
                    json.dumps(lines, ensure_ascii=False), encoding="utf-8"
                )
            except Exception:
                pass
        return lines
    except Exception:
        return []


def _line_match_score(line_text: str, item_cjk: str, item_clean: str) -> float:
    """Compute how strongly an OCR line belongs to the target item's stem/options."""
    lcjk = _cjk_only(line_text)
    lclean = _clean_text_for_match(line_text)
    if len(lclean) < 2:
        return 0.0

    if len(lcjk) >= 3 and len(item_cjk) >= 3:
        lb = _bigrams(lcjk)
        ib = _bigrams(item_cjk)
        if lb:
            overlap = len(lb & ib)
            precision = overlap / len(lb)
            if overlap >= 2 and precision >= 0.45:
                return precision + min(0.5, overlap * 0.06)

    if len(lclean) >= 4 and len(item_clean) >= 4:
        lb = _bigrams(lclean)
        ib = _bigrams(item_clean)
        if lb:
            overlap = len(lb & ib)
            precision = overlap / len(lb)
            if overlap >= 3 and precision >= 0.55:
                return precision * 0.85 + min(0.35, overlap * 0.04)

    return 0.0


def snap_crop_rect_to_ocr_lines(
    *,
    stem: str,
    options: list[str],
    ocr_lines: list[dict[str, Any]],
    fallback_rect: list[float] | None = None,
) -> list[float] | None:
    """Snap a question's normalized crop_rect [x0, y0, x1, y1] onto exact OCR lines."""
    if not ocr_lines or not (stem or "").strip():
        return fallback_rect

    stem_cjk = _cjk_only(stem)
    stem_clean = _clean_text_for_match(stem)
    full_text = f"{stem}\n" + "\n".join(options or [])
    full_cjk = _cjk_only(full_text)
    full_clean = _clean_text_for_match(full_text)

    if len(full_clean) < 4:
        return fallback_rect

    scored: list[tuple[int, float, float, dict[str, Any]]] = []
    for idx, line in enumerate(ocr_lines):
        if line["x1"] < 0.12 or line["x0"] > 0.85:
            continue
        s_stem = _line_match_score(line["text"], stem_cjk, stem_clean)
        s_full = _line_match_score(line["text"], full_cjk, full_clean)
        best = max(s_stem, s_full)
        if best > 0.0:
            scored.append((idx, s_stem, best, line))

    if not scored:
        return fallback_rect

    anchor_idx, anchor_stem_score, anchor_best_score, anchor_line = max(
        scored, key=lambda t: (t[1], t[2])
    )
    if anchor_best_score < 0.55:
        return fallback_rect

    ay = anchor_line["y0"]
    # Find nearest numbered question boundaries above and below anchor line
    prev_q_y = 0.0
    next_q_y = 1.0
    for ln in ocr_lines:
        if ln["x0"] >= 0.30 or not _Q_START_RE.match(ln["text"]):
            continue
        if ln["y0"] < ay - 0.015:
            prev_q_y = max(prev_q_y, ln["y1"])
        elif ln["y0"] > ay + 0.015 and next_q_y == 1.0:
            # Make sure it's not a sub-item of the same question like (1) or ①
            if not re.match(r"^\s*\(\d+\)", ln["text"]):
                next_q_y = ln["y0"]
                break

    cluster = [
        (idx, s_stem, s_full, ln)
        for (idx, s_stem, s_full, ln) in scored
        if (ln["y0"] >= prev_q_y - 0.005)
        and (ln["y0"] < next_q_y - 0.005)
        and abs(ln["y0"] - ay) <= 0.13
    ]
    if not cluster:
        cluster = [(anchor_idx, anchor_stem_score, anchor_best_score, anchor_line)]

    y0 = min(ln["y0"] for _, _, _, ln in cluster)
    y1 = max(ln["y1"] for _, _, _, ln in cluster)

    if options:
        opt_y_limit = min(next_q_y - 0.005, y1 + 0.11)
        for ln in ocr_lines:
            if ln["y0"] < y0 - 0.005 or ln["y0"] > opt_y_limit:
                continue
            if ln["x1"] < 0.12 or ln["x0"] > 0.85:
                continue
            txt = ln["text"].strip()
            if re.match(r"^[A-D][\.．、\)\s]", txt):
                y1 = max(y1, ln["y1"])

    # Include any formula/second line right below y1 up to just above the next numbered question
    if next_q_y < 1.0 and 0.015 < (next_q_y - y1) < 0.095:
        y1 = max(y1, next_q_y - 0.008)

    pad_top = min(0.016, max(0.004, (y0 - prev_q_y) * 0.45))
    pad_bottom = min(0.018, max(0.005, (next_q_y - y1) * 0.45))
    final_y0 = max(0.0, y0 - pad_top)
    final_y1 = min(1.0, y1 + pad_bottom)

    x0 = max(0.02, min(ln["x0"] for _, _, _, ln in cluster) - 0.04)
    x1 = min(0.98, max(0.92, max(ln["x1"] for _, _, _, ln in cluster) + 0.05))

    return [round(x0, 4), round(final_y0, 4), round(x1, 4), round(final_y1, 4)]
