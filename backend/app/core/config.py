from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "知响 StudyEcho API"
    api_v1_prefix: str = "/api/v1"
    debug: bool = False

    database_url: str = "sqlite+aiosqlite:///./data/studyecho.db"
    storage_dir: str = "./data/storage"

    jwt_secret: str = "dev-secret-studyecho-change-in-production-2026"
    jwt_algorithm: str = "HS256"
    jwt_expire_minutes: int = 60 * 24 * 7  # 7 days

    provider_mode: Literal["mock", "live"] = "mock"
    vlm_api_base: str = ""
    vlm_api_key: str = ""
    vlm_model: str = "qwen3.6-plus"
    llm_model: str = "qwen-plus"

    tts_provider: Literal["mock", "edge", "openai", "dashscope"] = "mock"
    tts_voice: str = "zh-CN-XiaoxiaoNeural"
    openai_tts_model: str = "tts-1"
    openai_tts_voice: str = "alloy"
    dashscope_api_key: str = ""
    dashscope_tts_model: str = "cosyvoice-v2"
    dashscope_default_voice: str = "longxiaochun_v2"

    cors_origins: list[str] = ["*"]

    @property
    def storage_path(self) -> Path:
        p = Path(self.storage_dir)
        p.mkdir(parents=True, exist_ok=True)
        return p


@lru_cache
def get_settings() -> Settings:
    return Settings()
