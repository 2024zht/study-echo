import io

import edge_tts
from openai import AsyncOpenAI

from app.core.config import Settings


class EdgeTTSProvider:
    """Free Chinese neural TTS via Microsoft Edge Read Aloud."""

    def __init__(self, default_voice: str = "zh-CN-XiaoxiaoNeural"):
        self.default_voice = default_voice

    async def synthesize(
        self,
        text: str,
        voice: str | None = None,
        speed: float = 1.0,
    ) -> tuple[bytes, int]:
        rate_pct = int(round((speed - 1.0) * 100))
        rate_str = f"{rate_pct:+d}%"
        communicate = edge_tts.Communicate(
            text=text,
            voice=voice or self.default_voice,
            rate=rate_str,
        )
        buf = io.BytesIO()
        async for chunk in communicate.stream():
            if chunk["type"] == "audio":
                buf.write(chunk["data"])
        audio_bytes = buf.getvalue()
        est_ms = max(500, int((max(1, len(text)) / (4.5 * max(0.5, speed))) * 1000))
        return audio_bytes, est_ms


class OpenAITTSProvider:
    def __init__(self, settings: Settings):
        self.model = settings.openai_tts_model
        self.default_voice = settings.openai_tts_voice
        self.client = AsyncOpenAI(
            api_key=settings.vlm_api_key or "missing-key",
            base_url=settings.vlm_api_base or None,
        )

    async def synthesize(
        self,
        text: str,
        voice: str | None = None,
        speed: float = 1.0,
    ) -> tuple[bytes, int]:
        resp = await self.client.audio.speech.create(
            model=self.model,
            voice=voice or self.default_voice,
            input=text,
            speed=max(0.25, min(4.0, speed)),
        )
        audio_bytes = resp.content
        est_ms = max(500, int((max(1, len(text)) / (4.5 * max(0.5, speed))) * 1000))
        return audio_bytes, est_ms
