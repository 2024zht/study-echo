from typing import Any, Protocol

from pydantic import BaseModel, Field


class UncertainSpan(BaseModel):
    field: str  # "stem" | "options" | "formula"
    text: str
    reason: str  # "negation_word" | "low_confidence_option" | "formula"


class ExtractedItemDraft(BaseModel):
    item_type: str = "question"  # "knowledge_card" | "question"
    title: str | None = None
    stem: str
    options: list[str] = Field(default_factory=list)
    question_type: str | None = None  # "single" | "judge" | "short_answer"
    # Strictly separated from confirmed_answer
    ai_suggested_answer: str | None = None
    explanation: str | None = None
    needs_visual: bool = False
    crop_rect: list[float] | None = None  # normalized [x0, y0, x1, y1]
    uncertain_spans: list[UncertainSpan] = Field(default_factory=list)
    subject: str | None = None
    tags: list[str] = Field(default_factory=list)


class GeneratedQuestionDraft(BaseModel):
    question_type: str  # "single" | "judge" | "short_answer"
    stem: str
    options: list[str] = Field(default_factory=list)
    confirmed_answer: str | None = None
    ai_suggested_answer: str
    explanation: str
    evidence_annotation_id: str
    evidence_page_index: int
    evidence_quote: str
    difficulty: str = "medium"


class QuestionGenResult(BaseModel):
    questions: list[GeneratedQuestionDraft]
    requested_count: int
    generated_count: int
    shortfall_reason: str | None = None


class VisionOCRProvider(Protocol):
    async def extract_from_image(
        self,
        image_bytes: bytes,
        mime_type: str,
        filename: str | None = None,
        custom_prompt: str | None = None,
    ) -> list[ExtractedItemDraft]: ...


class QuestionGenProvider(Protocol):
    async def generate_from_excerpts(
        self,
        excerpts: list[dict[str, Any]],
        question_types: list[str],
        requested_count: int,
        difficulty: str,
    ) -> QuestionGenResult: ...


class TTSProvider(Protocol):
    async def synthesize(
        self,
        text: str,
        voice: str = "zh-CN-XiaoxiaoNeural",
        speed: float = 1.0,
    ) -> tuple[bytes, int]: ...  # (audio_bytes, duration_ms)
