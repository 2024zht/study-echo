"""Alibaba Cloud DashScope CosyVoice v2 TTS synthesis and instant Voice Cloning provider."""

from __future__ import annotations

import asyncio
import base64
import mimetypes
import re
import tempfile
from pathlib import Path
from typing import Any

from app.providers.base import TTSProvider

DASHSCOPE_PRESET_VOICES: list[dict[str, str]] = [
    {
        "id": "longxiaochun_v2",
        "name": "龙小淳",
        "style": "温润知性女声",
        "scene": "睡前助眠推荐",
        "gender": "女",
        "model": "cosyvoice-v2",
        "provider": "dashscope",
        "kind": "preset",
    },
    {
        "id": "longxiaoxia_v2",
        "name": "龙小夏",
        "style": "沉稳权威女声",
        "scene": "教材概念精讲",
        "gender": "女",
        "model": "cosyvoice-v2",
        "provider": "dashscope",
        "kind": "preset",
    },
    {
        "id": "longwan_v2",
        "name": "龙婉",
        "style": "清雅播报女声",
        "scene": "字正腔圆听题",
        "gender": "女",
        "model": "cosyvoice-v2",
        "provider": "dashscope",
        "kind": "preset",
    },
    {
        "id": "longcheng_v2",
        "name": "龙橙",
        "style": "温和阳光男声",
        "scene": "日常刷题伴读",
        "gender": "男",
        "model": "cosyvoice-v2",
        "provider": "dashscope",
        "kind": "preset",
    },
    {
        "id": "longshu_v2",
        "name": "龙书",
        "style": "沉稳说书男声",
        "scene": "政治/历史大段论述",
        "gender": "男",
        "model": "cosyvoice-v2",
        "provider": "dashscope",
        "kind": "preset",
    },
    {
        "id": "longyumi_v2",
        "name": "YUMI",
        "style": "干练年轻女声",
        "scene": "轻快碎片记忆",
        "gender": "女",
        "model": "cosyvoice-v2",
        "provider": "dashscope",
        "kind": "preset",
    },
]


def _estimate_duration_ms(text: str, speed: float = 1.0) -> int:
    chars = max(1, len(text.strip()))
    return max(900, int((chars / (4.4 * max(0.5, speed))) * 1000))


class DashScopeTTSProvider(TTSProvider):
    """Alibaba Cloud DashScope CosyVoice v2 SpeechSynthesizer provider (supports preset & cloned voices)."""

    def __init__(
        self,
        api_key: str,
        model: str = "cosyvoice-v2",
        default_voice: str = "longxiaochun_v2",
    ) -> None:
        self.api_key = api_key.strip()
        self.model = model
        self.default_voice = default_voice

    def _synthesize_sync(self, text: str, voice: str, speed: float) -> bytes:
        import dashscope
        from dashscope.audio.tts_v2 import AudioFormat, SpeechSynthesizer

        dashscope.api_key = self.api_key
        # CosyVoice v2 speech_rate supports [0.5, 2.0]; use 48kHz 256kbps studio MP3
        # instead of the SDK's default 22.05kHz low-sample-rate format.
        rate = max(0.5, min(2.0, float(speed)))
        synthesizer = SpeechSynthesizer(
            model=self.model,
            voice=voice,
            format=AudioFormat.MP3_48000HZ_MONO_256KBPS,
            speech_rate=rate,
        )
        audio_bytes = synthesizer.call(text)
        if not audio_bytes or not isinstance(audio_bytes, (bytes, bytearray)):
            req_id = getattr(synthesizer, "get_last_request_id", lambda: "")()
            raise RuntimeError(f"阿里云 CosyVoice 合成返回空音频（request_id={req_id}）")
        return bytes(audio_bytes)

    async def synthesize(
        self,
        text: str,
        voice: str = "",
        speed: float = 1.0,
    ) -> tuple[bytes, int]:
        chosen_voice = (voice or self.default_voice).strip()
        audio_bytes = await asyncio.to_thread(self._synthesize_sync, text, chosen_voice, speed)
        return audio_bytes, _estimate_duration_ms(text, speed)


def _sanitize_prefix(raw: str) -> str:
    """DashScope requires lowercase alphanumeric prefix <= 10 chars."""
    clean = re.sub(r"[^a-z0-9]", "", raw.lower())
    if not clean:
        clean = "echo"
    return clean[:10]


def _clone_voice_sync(
    api_key: str,
    target_model: str,
    prefix: str,
    audio_bytes: bytes | None,
    filename: str | None,
    audio_url: str | None,
) -> dict[str, Any]:
    import dashscope
    from dashscope.audio.tts_v2 import AudioFormat, SpeechSynthesizer, VoiceEnrollmentService

    dashscope.api_key = api_key.strip()
    effective_url = (audio_url or "").strip()

    if not effective_url:
        if not audio_bytes:
            raise ValueError("请上传 5–15 秒清晰人声录音文件，或提供公网可访问的音频 URL。")

        suffix = Path(filename or "sample.wav").suffix.lower() or ".wav"
        mime = mimetypes.guess_type(filename or f"sample{suffix}")[0] or "audio/wav"

        # Strategy 1: Try DashScope Files.upload temporary URL first (official recommended flow)
        tmp_path: Path | None = None
        try:
            with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as tf:
                tf.write(audio_bytes)
                tmp_path = Path(tf.name)
            try:
                from dashscope import Files

                up_resp = Files.upload(file_path=str(tmp_path), purpose="voice_clone")
                output = getattr(up_resp, "output", None) or {}
                uploaded = output.get("uploaded_files") or []
                if uploaded and uploaded[0].get("file_id"):
                    info = Files.get(uploaded[0]["file_id"])
                    info_out = getattr(info, "output", None) or {}
                    if info_out.get("url"):
                        effective_url = str(info_out["url"])
            except Exception:
                effective_url = ""
        finally:
            if tmp_path is not None and tmp_path.exists():
                try:
                    tmp_path.unlink()
                except Exception:
                    pass

        # Strategy 2: Fall back to Base64 Data URI when Files.upload is unavailable
        if not effective_url:
            b64 = base64.b64encode(audio_bytes).decode("ascii")
            effective_url = f"data:{mime};base64,{b64}"

    service = VoiceEnrollmentService()
    provider_voice_id = service.create_voice(
        target_model=target_model,
        prefix=_sanitize_prefix(prefix),
        url=effective_url,
    )
    if not provider_voice_id:
        raise RuntimeError("阿里云声音复刻未返回有效 voice_id，请检查录音格式（建议 5-15 秒清晰 wav/mp3）与 API Key。")

    # Immediately synthesize a short sample preview in the newly cloned voice
    sample_text = "你好，这是知响为你复刻的专属学习音色。今晚我们一起轻松复习重点，睡前安静听题。"
    sample_bytes: bytes | None = None
    try:
        synth = SpeechSynthesizer(
            model=target_model,
            voice=str(provider_voice_id),
            format=AudioFormat.MP3_48000HZ_MONO_256KBPS,
        )
        raw = synth.call(sample_text)
        if raw and isinstance(raw, (bytes, bytearray)):
            sample_bytes = bytes(raw)
    except Exception:
        sample_bytes = None

    return {
        "provider_voice_id": str(provider_voice_id),
        "request_id": getattr(service, "get_last_request_id", lambda: None)(),
        "sample_bytes": sample_bytes,
    }


async def clone_voice_with_dashscope(
    api_key: str,
    target_model: str = "cosyvoice-v2",
    prefix: str = "studyecho",
    audio_bytes: bytes | None = None,
    filename: str | None = None,
    audio_url: str | None = None,
) -> dict[str, Any]:
    return await asyncio.to_thread(
        _clone_voice_sync,
        api_key,
        target_model,
        prefix,
        audio_bytes,
        filename,
        audio_url,
    )


def _delete_voice_sync(api_key: str, provider_voice_id: str) -> None:
    import dashscope
    from dashscope.audio.tts_v2 import VoiceEnrollmentService

    dashscope.api_key = api_key.strip()
    service = VoiceEnrollmentService()
    service.delete_voice(provider_voice_id)


async def delete_dashscope_voice(api_key: str, provider_voice_id: str) -> None:
    await asyncio.to_thread(_delete_voice_sync, api_key, provider_voice_id)
