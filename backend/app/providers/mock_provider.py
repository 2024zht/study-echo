import io
import math
import re
import struct
import wave
from typing import Any

from app.providers.base import (
    ExtractedItemDraft,
    GeneratedQuestionDraft,
    QuestionGenResult,
    UncertainSpan,
)

NEGATION_WORDS = ("不是", "并非", "不能", "不会", "错误", "不正确", "除外", "无", "不")


def detect_uncertain_spans(stem: str, options: list[str]) -> list[UncertainSpan]:
    spans: list[UncertainSpan] = []
    seen: set[tuple[str, str]] = set()
    for word in ("不是", "并非", "不能", "不会", "不正确", "除外", "错误"):
        if word in stem and ("stem", word) not in seen:
            spans.append(UncertainSpan(field="stem", text=word, reason="negation_word"))
            seen.add(("stem", word))
    for opt in options:
        if any(tok in opt for tok in ("∑", "∫", "√", "≤", "≥", "O(", "^")):
            spans.append(UncertainSpan(field="options", text=opt[:24], reason="formula"))
    return spans


def generate_pcm_wav(duration_ms: int = 1200, freq_hz: float = 440.0, silent: bool = True) -> bytes:
    """Generate a valid mono 16kHz 16-bit PCM WAV file for offline/mock playback."""
    sample_rate = 16000
    n_samples = max(1, int(sample_rate * duration_ms / 1000))
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        if silent:
            wf.writeframes(b"\x00\x00" * n_samples)
        else:
            frames = bytearray()
            amp = 1600
            for i in range(n_samples):
                val = int(amp * math.sin(2.0 * math.pi * freq_hz * i / sample_rate))
                frames.extend(struct.pack("<h", val))
            wf.writeframes(bytes(frames))
    return buf.getvalue()


class MockVisionOCRProvider:
    """Deterministic OCR provider for zero-key development and automated acceptance tests."""

    async def extract_from_image(
        self,
        image_bytes: bytes,
        mime_type: str,
        filename: str | None = None,
        custom_prompt: str | None = None,
    ) -> list[ExtractedItemDraft]:
        lower_name = (filename or "").lower()
        if "fail" in lower_name or b"__MOCK_OCR_FAIL__" in image_bytes:
            raise RuntimeError("模拟识别失败：图片模糊或网络超时，请重试或手动录入")

        if "408" in lower_name or "chart" in lower_name or "diagram" in lower_name:
            stem = "如图所示二叉树的中序遍历结果不可能是下列哪一项？"
            options = ["A. DBEAC", "B. DEBAC", "C. ABCDE", "D. EDCBA"]
            return [
                ExtractedItemDraft(
                    item_type="question",
                    title="408 二叉树遍历示意图题",
                    stem=stem,
                    options=options,
                    question_type="single",
                    ai_suggested_answer="B",
                    explanation="本题依赖图中结点拓扑结构，请对照原图确认左右子树关系。",
                    needs_visual=True,
                    crop_rect=[0.04, 0.06, 0.96, 0.92],
                    uncertain_spans=detect_uncertain_spans(stem, options),
                    subject="408",
                    tags=["二叉树", "中序遍历"],
                )
            ]

        # Default: 2-question Marxism screenshot (directly supports A01)
        q1_stem = "判断正误：只要某种认识得到了多数人的赞同，就能证明它是真理。"
        q2_stem = "马克思主义认识论认为，实践不是检验真理的唯一标准。"
        q2_options = ["A. 正确", "B. 错误"]
        items = [
            ExtractedItemDraft(
                item_type="question",
                title="真理的检验标准（第1题）",
                stem=q1_stem,
                options=["A. 正确", "B. 错误"],
                question_type="judge",
                ai_suggested_answer="B",
                explanation="判断认识是否具有真理性，唯一依据是实践。多数人赞同本身不能证明认识正确。",
                needs_visual=False,
                crop_rect=[0.04, 0.05, 0.96, 0.48],
                uncertain_spans=[
                    UncertainSpan(field="stem", text="只要…就…", reason="negation_word")
                ],
                subject="马原",
                tags=["真理标准", "认识论"],
            ),
            ExtractedItemDraft(
                item_type="question",
                title="实践与真理标准（第2题）",
                stem=q2_stem,
                options=q2_options,
                question_type="judge",
                ai_suggested_answer="B",
                explanation="实践是检验真理的唯一标准，题干出现否定词“不是”，故表述错误。",
                needs_visual=False,
                crop_rect=[0.04, 0.51, 0.96, 0.94],
                uncertain_spans=detect_uncertain_spans(q2_stem, q2_options),
                subject="马原",
                tags=["实践标准", "否定词辨析"],
            ),
        ]
        if custom_prompt and ("第1题" in custom_prompt or "第 1 题" in custom_prompt):
            return items[:1]
        if custom_prompt and ("第2题" in custom_prompt or "第 2 题" in custom_prompt):
            return items[1:]
        return items


class MockQuestionGenProvider:
    """Grounded question generator that strictly refuses to pad unsupported questions (A10)."""

    async def generate_from_excerpts(
        self,
        excerpts: list[dict[str, Any]],
        question_types: list[str],
        requested_count: int,
        difficulty: str,
    ) -> QuestionGenResult:
        requested = max(1, min(requested_count, 20))
        allowed_types = question_types or ["single", "judge", "short_answer"]
        generated: list[GeneratedQuestionDraft] = []

        total_chars = sum(len((ex.get("text") or "").strip()) for ex in excerpts)
        # Split excerpts into distinct informational sentences
        segments: list[tuple[dict[str, Any], str]] = []
        for ex in excerpts:
            txt = (ex.get("text") or "").strip()
            parts = [p.strip() for p in re.split(r"[。；;\n]+", txt) if len(p.strip()) >= 6]
            if not parts and txt:
                parts = [txt]
            for p in parts:
                segments.append((ex, p))

        # Estimate how many genuinely independent questions the text can support
        if total_chars < 60:
            max_supported = min(2, len(segments))
        elif total_chars < 150:
            max_supported = min(3, max(1, len(segments)))
        else:
            max_supported = max(2, len(segments) * 2)

        target = min(requested, max_supported)
        for idx in range(target):
            ex, sentence = segments[idx % len(segments)]
            qtype = allowed_types[idx % len(allowed_types)]
            ann_id = ex["annotation_id"]
            page_idx = int(ex.get("page_index", 0))
            quote = sentence[:80]
            if qtype == "judge":
                stem = f"判断正误：{sentence}。"
                options = ["A. 正确", "B. 错误"]
                ans = "A"
                expl = f"依据第 {page_idx + 1} 页摘录原文：“{quote}”。"
            elif qtype == "single":
                stem = f"根据所选教材摘录，下列哪一项表述与“{sentence[:22]}”一致？"
                options = [
                    f"A. {sentence[:36]}",
                    "B. 与原文完全相反的表述",
                    "C. 原文未提及的无关推论",
                    "D. 仅适用于自然科学的特殊例外",
                ]
                ans = "A"
                expl = f"原文依据（第 {page_idx + 1} 页）：“{quote}”。"
            elif qtype == "multi":
                stem = f"【多选】关于“{sentence[:20]}”，下列理解正确的有（ ）。"
                options = [
                    f"A. {sentence[:32]}",
                    f"B. 应紧扣第 {page_idx + 1} 页所强调的核心论断把握其内涵",
                    "C. 脱离历史条件和现实实践照搬教条",
                    "D. 原文明确否定的错误倾向",
                ]
                ans = "AB"
                expl = f"多项正确依据（第 {page_idx + 1} 页）：“{quote}”，C、D 与原文立场相悖。"
            else:
                stem = f"请结合所选教材内容，简述“{sentence[:20]}”的核心含义。"
                options = []
                ans = sentence
                expl = f"参考要点直接来自第 {page_idx + 1} 页证据摘录：“{quote}”。"

            generated.append(
                GeneratedQuestionDraft(
                    question_type=qtype,
                    stem=stem,
                    options=options,
                    confirmed_answer=None,
                    ai_suggested_answer=ans,
                    explanation=expl,
                    evidence_annotation_id=ann_id,
                    evidence_page_index=page_idx,
                    evidence_quote=quote,
                    difficulty=difficulty,
                )
            )

        shortfall = None
        if len(generated) < requested:
            shortfall = (
                f"选中内容只支持 {len(generated)} 道独立题目，已生成 "
                f"{len(generated)}/{requested} 道，请补充更多标注材料。"
            )
        return QuestionGenResult(
            questions=generated,
            requested_count=requested,
            generated_count=len(generated),
            shortfall_reason=shortfall,
        )


class MockTTSProvider:
    """Offline mock TTS synthesizer returning valid WAV bytes and speech-rate duration."""

    async def synthesize(
        self,
        text: str,
        voice: str = "zh-CN-XiaoxiaoNeural",
        speed: float = 1.0,
    ) -> tuple[bytes, int]:
        if "__MOCK_TTS_FAIL__" in text:
            raise RuntimeError("模拟语音合成失败：服务暂时不可用")
        char_count = max(1, len(text.strip()))
        # Approx 4.5 Chinese chars per second adjusted by speed, capped short for fast test files
        real_duration_ms = int((char_count / (4.5 * max(0.5, speed))) * 1000)
        # Keep mock WAV binary lightweight (~300ms header/payload) while returning accurate duration_ms
        audio_bytes = generate_pcm_wav(duration_ms=min(max(real_duration_ms, 200), 1500), silent=False)
        return audio_bytes, max(500, real_duration_ms)
