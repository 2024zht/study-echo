from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings, get_settings
from app.db.models import User, VoicePreference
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

MISSING_USER_KEY_MSG = (
    "尚未配置阿里云百炼 API Key，请先到「我的 → AI 模型与 API Key」中填入你自己的 Key 后再试。"
)


async def resolve_user_api_key(
    db: AsyncSession,
    user: User,
    settings: Settings | None = None,
) -> str:
    """Resolve effective DashScope/VLM API key: user's personal BYOK key takes priority over server .env."""
    pref = (
        await db.execute(select(VoicePreference).where(VoicePreference.user_id == user.id))
    ).scalar_one_or_none()
    if pref and pref.dashscope_api_key_override and pref.dashscope_api_key_override.strip():
        return pref.dashscope_api_key_override.strip()
    cfg = settings or get_settings()
    return (cfg.vlm_api_key or cfg.dashscope_api_key or "").strip()


def _settings_with_key(cfg: Settings, api_key: str) -> Settings:
    return cfg.model_copy(
        update={
            "vlm_api_key": api_key,
            "dashscope_api_key": api_key,
        }
    )


def get_ocr_provider(
    settings: Settings | None = None,
    *,
    api_key: str | None = None,
    require_live_key: bool = False,
) -> VisionOCRProvider:
    cfg = settings or get_settings()
    effective_key = (api_key or cfg.vlm_api_key or cfg.dashscope_api_key or "").strip()
    if cfg.provider_mode == "live":
        if effective_key:
            return OpenAICompatVisionProvider(_settings_with_key(cfg, effective_key))
        if require_live_key:
            raise HTTPException(status_code=400, detail=MISSING_USER_KEY_MSG)
    return MockVisionOCRProvider()


def get_question_gen_provider(
    settings: Settings | None = None,
    *,
    api_key: str | None = None,
    require_live_key: bool = False,
) -> QuestionGenProvider:
    cfg = settings or get_settings()
    effective_key = (api_key or cfg.vlm_api_key or cfg.dashscope_api_key or "").strip()
    if cfg.provider_mode == "live":
        if effective_key:
            return OpenAICompatQuestionGenProvider(_settings_with_key(cfg, effective_key))
        if require_live_key:
            raise HTTPException(status_code=400, detail=MISSING_USER_KEY_MSG)
    return MockQuestionGenProvider()


def get_tts_provider(
    settings: Settings | None = None,
    *,
    dashscope_api_key: str | None = None,
    voice_id: str | None = None,
    require_live_key: bool = False,
) -> TTSProvider:
    cfg = settings or get_settings()
    effective_ds_key = (dashscope_api_key or cfg.dashscope_api_key or "").strip()
    if effective_ds_key and (cfg.tts_provider == "dashscope" or dashscope_api_key):
        return DashScopeTTSProvider(
            api_key=effective_ds_key,
            model=cfg.dashscope_tts_model,
            default_voice=voice_id or cfg.dashscope_default_voice,
        )
    if require_live_key and cfg.provider_mode == "live" and cfg.tts_provider == "dashscope" and not effective_ds_key:
        raise HTTPException(status_code=400, detail=MISSING_USER_KEY_MSG)
    if cfg.tts_provider == "edge":
        return EdgeTTSProvider(voice_id or cfg.tts_voice)
    if cfg.tts_provider == "openai" and cfg.vlm_api_key:
        return OpenAITTSProvider(cfg)
    return MockTTSProvider()
