"""Alibaba Cloud DashScope CosyVoice v2 preset voices, voice cloning, preview, and API key config endpoints."""

from __future__ import annotations

from fastapi import APIRouter, Depends, File, Form, HTTPException, Response, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import get_settings
from app.core.security import get_current_user
from app.db.models import User, VoicePreference, VoiceProfile, new_id
from app.db.session import get_db
from app.providers.dashscope_tts_provider import (
    DASHSCOPE_PRESET_VOICES,
    clone_voice_with_dashscope,
    delete_dashscope_voice,
)
from app.providers.factory import get_tts_provider
from app.storage.local_storage import get_storage

router = APIRouter(prefix="/voices", tags=["voices"])


class VoiceConfigIn(BaseModel):
    dashscope_api_key: str = Field(min_length=8, max_length=256)


class VoiceSelectIn(BaseModel):
    voice_id: str = Field(min_length=1, max_length=160)


def _serialize_cloned(vp: VoiceProfile) -> dict:
    return {
        "id": vp.provider_voice_id,
        "profile_id": vp.id,
        "name": vp.name,
        "style": vp.description or "专属克隆音色",
        "scene": "声音复刻 · CosyVoice v2",
        "gender": "专属",
        "model": vp.model,
        "provider": vp.provider,
        "kind": "cloned",
        "status": vp.status,
        "has_sample": bool(vp.sample_audio_key),
        "created_at": vp.created_at.isoformat(),
    }


async def _get_or_create_pref(db: AsyncSession, user: User) -> VoicePreference:
    pref = (
        await db.execute(select(VoicePreference).where(VoicePreference.user_id == user.id))
    ).scalar_one_or_none()
    if pref is None:
        settings = get_settings()
        pref = VoicePreference(
            user_id=user.id,
            active_voice_id=settings.dashscope_default_voice,
        )
        db.add(pref)
        await db.commit()
        await db.refresh(pref)
    return pref


def _effective_dashscope_key(pref: VoicePreference | None) -> str:
    settings = get_settings()
    if pref and pref.dashscope_api_key_override:
        return pref.dashscope_api_key_override.strip()
    return (settings.dashscope_api_key or "").strip()


def _mask_key(key: str) -> str | None:
    if not key:
        return None
    if len(key) <= 10:
        return "sk-***"
    return f"{key[:6]}...{key[-4:]}"


@router.get("")
async def list_voices(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    pref = await _get_or_create_pref(db, user)
    res = await db.execute(
        select(VoiceProfile)
        .where(VoiceProfile.user_id == user.id)
        .order_by(VoiceProfile.created_at.desc())
    )
    cloned = [_serialize_cloned(v) for v in res.scalars().all()]
    key = _effective_dashscope_key(pref)

    # Resolve friendly name for active voice
    all_voices = DASHSCOPE_PRESET_VOICES + cloned
    active_meta = next((v for v in all_voices if v["id"] == pref.active_voice_id), DASHSCOPE_PRESET_VOICES[0])

    settings = get_settings()
    server_default_ok = bool((settings.dashscope_api_key or settings.vlm_api_key or "").strip())
    return {
        "presets": DASHSCOPE_PRESET_VOICES,
        "cloned": cloned,
        "active_voice_id": active_meta["id"],
        "active_voice_name": active_meta["name"],
        "dashscope_configured": bool(key),
        "dashscope_key_masked": _mask_key(key),
        "has_personal_key": bool(pref.dashscope_api_key_override and pref.dashscope_api_key_override.strip()),
        "server_default_configured": server_default_ok,
        "model": settings.dashscope_tts_model,
    }


@router.post("/config")
async def save_dashscope_config(
    payload: VoiceConfigIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    pref = await _get_or_create_pref(db, user)
    cleaned = payload.dashscope_api_key.strip()
    pref.dashscope_api_key_override = cleaned
    await db.commit()
    return {
        "dashscope_configured": True,
        "has_personal_key": True,
        "dashscope_key_masked": _mask_key(cleaned),
        "message": "阿里云百炼 API Key 已保存，拍照识图、AI 改公式、草稿纸批改、PDF 转题库与 CosyVoice 高清语音均已启用。",
    }


@router.delete("/config")
async def clear_dashscope_config(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    pref = await _get_or_create_pref(db, user)
    pref.dashscope_api_key_override = None
    await db.commit()
    key = _effective_dashscope_key(pref)
    return {
        "dashscope_configured": bool(key),
        "has_personal_key": False,
        "dashscope_key_masked": _mask_key(key),
        "message": "已清除个人 API Key。",
    }


@router.post("/select")
async def select_active_voice(
    payload: VoiceSelectIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    pref = await _get_or_create_pref(db, user)
    pref.active_voice_id = payload.voice_id.strip()
    await db.commit()
    return {"active_voice_id": pref.active_voice_id}


@router.post("/clone", status_code=201)
async def clone_voice(
    name: str = Form(...),
    consent_confirmed: bool = Form(False),
    audio_url: str | None = Form(None),
    description: str | None = Form(None),
    file: UploadFile | None = File(None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if not consent_confirmed:
        raise HTTPException(
            status_code=400,
            detail="请先勾选声纹使用授权确认（仅用于本人学习播报）。",
        )
    audio_bytes: bytes | None = None
    filename: str | None = None
    if file is not None:
        audio_bytes = await file.read()
        filename = file.filename
    if not audio_bytes and not (audio_url and audio_url.strip()):
        raise HTTPException(
            status_code=400,
            detail="请上传 5–15 秒清晰人声录音（wav/mp3/m4a），或填写公网音频链接。",
        )

    pref = await _get_or_create_pref(db, user)
    key = _effective_dashscope_key(pref)
    if not key:
        raise HTTPException(
            status_code=400,
            detail="尚未配置阿里云百炼 DASHSCOPE_API_KEY。请先在上方填入您的阿里云 API Key 后再进行声音复刻。",
        )

    storage = get_storage()
    profile_id = new_id()
    ref_key: str | None = None
    if audio_bytes:
        ext = (filename or "ref.wav").rsplit(".", 1)[-1].lower()
        ref_key = storage.put_bytes(user.id, "voices", f"{profile_id}_ref.{ext}", audio_bytes)

    settings = get_settings()
    try:
        res = await clone_voice_with_dashscope(
            api_key=key,
            target_model=settings.dashscope_tts_model,
            prefix=f"echo{profile_id[:5]}",
            audio_bytes=audio_bytes,
            filename=filename,
            audio_url=audio_url,
        )
    except Exception as exc:
        if ref_key:
            storage.delete_key(ref_key)
        raise HTTPException(status_code=502, detail=f"阿里云 CosyVoice 声音复刻失败：{exc}") from exc

    sample_key: str | None = None
    if res.get("sample_bytes"):
        sample_key = storage.put_bytes(user.id, "voices", f"{profile_id}_sample.mp3", res["sample_bytes"])

    vp = VoiceProfile(
        id=profile_id,
        user_id=user.id,
        name=name.strip()[:80] or "我的克隆音色",
        provider="dashscope",
        model=settings.dashscope_tts_model,
        provider_voice_id=res["provider_voice_id"],
        ref_audio_key=ref_key,
        sample_audio_key=sample_key,
        status="ready",
        description=(description or "阿里云 CosyVoice v2 声音复刻").strip(),
    )
    db.add(vp)
    pref.active_voice_id = vp.provider_voice_id
    await db.commit()
    await db.refresh(vp)
    return {"voice": _serialize_cloned(vp), "active_voice_id": pref.active_voice_id}


@router.post("/{voice_id}/preview")
async def preview_voice(
    voice_id: str,
    text: str | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    pref = await _get_or_create_pref(db, user)
    storage = get_storage()

    # Check if cloned voice already has a cached sample
    vp = (
        await db.execute(
            select(VoiceProfile).where(
                VoiceProfile.user_id == user.id,
                VoiceProfile.provider_voice_id == voice_id,
            )
        )
    ).scalar_one_or_none()
    if vp and vp.sample_audio_key and not text and storage.exists(vp.sample_audio_key):
        data = storage.get_bytes(vp.sample_audio_key)
        media = "audio/wav" if data[:4] == b"RIFF" else "audio/mpeg"
        return Response(content=data, media_type=media)

    sample_text = (text or "你好，这是知响学习播报试听。实事求是是毛泽东思想的精髓。").strip()[:120]
    ds_key = _effective_dashscope_key(pref)
    tts = get_tts_provider(dashscope_api_key=ds_key or None, voice_id=voice_id)
    try:
        audio_bytes, _dur = await tts.synthesize(text=sample_text, voice=voice_id, speed=1.0)
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"语音试听合成失败：{exc}") from exc

    media = "audio/wav" if audio_bytes[:4] == b"RIFF" else "audio/mpeg"
    return Response(content=audio_bytes, media_type=media)


@router.delete("/{profile_id}")
async def remove_cloned_voice(
    profile_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    vp = (
        await db.execute(
            select(VoiceProfile).where(
                VoiceProfile.user_id == user.id,
                (VoiceProfile.id == profile_id) | (VoiceProfile.provider_voice_id == profile_id),
            )
        )
    ).scalar_one_or_none()
    if vp is None:
        raise HTTPException(status_code=404, detail="克隆音色不存在")

    pref = await _get_or_create_pref(db, user)
    ds_key = _effective_dashscope_key(pref)
    if ds_key and vp.provider == "dashscope":
        try:
            await delete_dashscope_voice(ds_key, vp.provider_voice_id)
        except Exception:
            pass

    storage = get_storage()
    if vp.ref_audio_key:
        storage.delete_key(vp.ref_audio_key)
    if vp.sample_audio_key:
        storage.delete_key(vp.sample_audio_key)

    if pref.active_voice_id == vp.provider_voice_id:
        pref.active_voice_id = get_settings().dashscope_default_voice

    await db.delete(vp)
    await db.commit()
    return {"deleted_profile_id": vp.id, "active_voice_id": pref.active_voice_id}
