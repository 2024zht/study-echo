import base64
import json
from typing import Any

from openai import AsyncOpenAI

from app.core.config import Settings
from app.providers.base import (
    ExtractedItemDraft,
    GeneratedQuestionDraft,
    QuestionGenResult,
    UncertainSpan,
)
from app.providers.mock_provider import detect_uncertain_spans


class OpenAICompatVisionProvider:
    """OpenAI-compatible multimodal VLM provider (Gemini / Qwen-VL / GPT-4o)."""

    def __init__(self, settings: Settings):
        self.model = settings.vlm_model
        self.client = AsyncOpenAI(
            api_key=settings.vlm_api_key or "missing-key",
            base_url=settings.vlm_api_base or None,
        )

    async def extract_from_image(
        self,
        image_bytes: bytes,
        mime_type: str,
        filename: str | None = None,
    ) -> list[ExtractedItemDraft]:
        b64 = base64.b64encode(image_bytes).decode("ascii")
        prompt = (
            "你是学习资料识别助手。请从图片中提取所有独立的知识点或题目。"
            "严格返回 JSON 对象 {\"items\": [...]}，每项包含: "
            "item_type ('question'|'knowledge_card'), title, stem, options (字符串数组), "
            "question_type ('single'|'judge'|'short_answer'|null), ai_suggested_answer (可空，不要编造确定答案), "
            "explanation (可空), needs_visual (boolean，是否依赖图表/几何图), "
            "crop_rect ([x0,y0,x1,y1] 归一化0-1), subject (可空)。"
        )
        resp = await self.client.chat.completions.create(
            model=self.model,
            response_format={"type": "json_object"},
            messages=[
                {
                    "role": "user",
                    "content": [
                        {"type": "text", "text": prompt},
                        {
                            "type": "image_url",
                            "image_url": {"url": f"data:{mime_type};base64,{b64}"},
                        },
                    ],
                }
            ],
        )
        raw = resp.choices[0].message.content or "{}"
        data = json.loads(raw)
        drafts: list[ExtractedItemDraft] = []
        for row in data.get("items", []):
            stem = str(row.get("stem") or "").strip()
            if not stem:
                continue
            options = [str(o) for o in (row.get("options") or [])]
            spans = detect_uncertain_spans(stem, options)
            drafts.append(
                ExtractedItemDraft(
                    item_type=row.get("item_type") or "question",
                    title=row.get("title"),
                    stem=stem,
                    options=options,
                    question_type=row.get("question_type"),
                    ai_suggested_answer=row.get("ai_suggested_answer"),
                    explanation=row.get("explanation"),
                    needs_visual=bool(row.get("needs_visual", False)),
                    crop_rect=row.get("crop_rect"),
                    uncertain_spans=spans,
                    subject=row.get("subject"),
                )
            )
        return drafts


class OpenAICompatQuestionGenProvider:
    """Grounded question generator enforcing excerpt-only evidence quotes."""

    def __init__(self, settings: Settings):
        self.model = settings.vlm_model
        self.client = AsyncOpenAI(
            api_key=settings.vlm_api_key or "missing-key",
            base_url=settings.vlm_api_base or None,
        )

    async def generate_from_excerpts(
        self,
        excerpts: list[dict[str, Any]],
        question_types: list[str],
        requested_count: int,
        difficulty: str,
    ) -> QuestionGenResult:
        prompt = (
            f"请严格仅基于以下摘录生成最多 {requested_count} 道独立题目（题型范围：{question_types}，难度：{difficulty}）。"
            "如果材料信息量不足以支撑全部题量，请诚实少出题并说明 shortfall_reason，绝对不要重复改写凑数。"
            "每题必须包含 evidence_annotation_id、evidence_page_index 和原文逐字引用 evidence_quote。"
            "返回 JSON: {\"questions\": [...], \"shortfall_reason\": null|string}。\n"
            f"摘录：{json.dumps(excerpts, ensure_ascii=False)}"
        )
        resp = await self.client.chat.completions.create(
            model=self.model,
            response_format={"type": "json_object"},
            messages=[{"role": "user", "content": prompt}],
        )
        data = json.loads(resp.choices[0].message.content or "{}")
        valid_ids = {ex["annotation_id"]: ex for ex in excerpts}
        questions: list[GeneratedQuestionDraft] = []
        for q in data.get("questions", []):
            ann_id = q.get("evidence_annotation_id")
            if ann_id not in valid_ids:
                continue
            questions.append(
                GeneratedQuestionDraft(
                    question_type=q.get("question_type", "short_answer"),
                    stem=str(q.get("stem", "")).strip(),
                    options=[str(o) for o in (q.get("options") or [])],
                    confirmed_answer=None,
                    ai_suggested_answer=str(q.get("ai_suggested_answer", "")).strip(),
                    explanation=str(q.get("explanation", "")).strip(),
                    evidence_annotation_id=ann_id,
                    evidence_page_index=int(valid_ids[ann_id].get("page_index", 0)),
                    evidence_quote=str(q.get("evidence_quote", "")).strip(),
                    difficulty=difficulty,
                )
            )
        shortfall = data.get("shortfall_reason")
        if len(questions) < requested_count and not shortfall:
            shortfall = f"选中内容只支持 {len(questions)} 道独立题目，已生成 {len(questions)}/{requested_count} 道。"
        return QuestionGenResult(
            questions=questions,
            requested_count=requested_count,
            generated_count=len(questions),
            shortfall_reason=shortfall,
        )
