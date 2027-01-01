from app.core.config import Settings, get_settings
from app.providers.base import QuestionGenProvider, TTSProvider, VisionOCRProvider
from app.providers.dashscope_tts_provider import DashScopeTTSProvider
from app.providers.edge_tts_provider import EdgeTTSProvider, OpenAITTSProvider
from app.providers.mock_provider import (
    MockQuestionGenProvider,
    MockTTSProvider,
    MockVisionOCRProvider,
)
from app.providers.openai_compat import (
    OpenAICompatQuestionGenProvider,
    OpenAICompatVisionProvider,
)


def get_ocr_provider(settings: Settings | None = None) -> VisionOCRProvider:
    cfg = settings or get_settings()
    if cfg.provider_mode == "live" and cfg.vlm_api_key:
        return OpenAICompatVisionProvider(cfg)
    return MockVisionOCRProvider()


def get_question_gen_provider(settings: Settings | None = None) -> QuestionGenProvider:
    cfg = settings or get_settings()
    if cfg.provider_mode == "live" and cfg.vlm_api_key:
        return OpenAICompatQuestionGenProvider(cfg)
    return MockQuestionGenProvider()


def get_tts_provider(
    settings: Settings | None = None,
    *,
    dashscope_api_key: str | None = None,
    voice_id: str | None = None,
) -> TTSProvider:
    cfg = settings or get_settings()
    effective_ds_key = (dashscope_api_key or cfg.dashscope_api_key or "").strip()
    if effective_ds_key and (cfg.tts_provider == "dashscope" or dashscope_api_key):
        return DashScopeTTSProvider(
            api_key=effective_ds_key,
            model=cfg.dashscope_tts_model,
            default_voice=voice_id or cfg.dashscope_default_voice,
        )
    if cfg.tts_provider == "edge":
        return EdgeTTSProvider(voice_id or cfg.tts_voice)
    if cfg.tts_provider == "openai" and cfg.vlm_api_key:
        return OpenAITTSProvider(cfg)
    return MockTTSProvider()
