from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, Field
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import Playlist, PlaylistItem, TtsAudioAsset, User, VoicePreference, new_id
from app.db.session import get_db
from app.providers.factory import get_tts_provider
from app.services.tts_service import (
    preflight_playlist,
    serialize_playlist,
    synthesize_playlist_audio,
)
from app.storage.local_storage import get_storage

router = APIRouter(prefix="/playlists", tags=["playlists"])


class PlaylistCreateIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    default_mode: str = "pause_qa"
    default_pause_sec: int = 8
    include_explanation: bool = True
    study_item_ids: list[str] = Field(default_factory=list)


class PlaylistUpdateIn(BaseModel):
    name: str | None = None
    default_mode: str | None = None
    default_pause_sec: int | None = None
    include_explanation: bool | None = None
    ordered_item_ids: list[str] | None = None
    last_played_item_id: str | None = None
    last_position_ms: int | None = None


@router.get("")
async def list_playlists(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(Playlist).where(Playlist.user_id == user.id).order_by(Playlist.updated_at.desc())
    )
    playlists = list(res.scalars().all())
    return {"playlists": [await serialize_playlist(db, p) for p in playlists]}


@router.post("", status_code=201)
async def create_playlist(
    payload: PlaylistCreateIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    pl = Playlist(
        id=new_id(),
        user_id=user.id,
        name=payload.name.strip(),
        default_mode=payload.default_mode,
        default_pause_sec=payload.default_pause_sec,
        include_explanation=payload.include_explanation,
    )
    db.add(pl)
    await db.flush()
    seen: set[str] = set()
    order = 0
    for sid in payload.study_item_ids:
        if sid in seen:
            continue
        seen.add(sid)
        db.add(PlaylistItem(id=new_id(), playlist_id=pl.id, study_item_id=sid, sort_order=order))
        order += 1
    await db.commit()
    await db.refresh(pl)
    return await serialize_playlist(db, pl)


@router.get("/{playlist_id}")
async def get_playlist(
    playlist_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(Playlist).where(Playlist.id == playlist_id, Playlist.user_id == user.id)
    )
    pl = res.scalar_one_or_none()
    if pl is None:
        raise HTTPException(status_code=404, detail="听单不存在")
    return await serialize_playlist(db, pl)


@router.patch("/{playlist_id}")
async def update_playlist(
    playlist_id: str,
    payload: PlaylistUpdateIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(Playlist).where(Playlist.id == playlist_id, Playlist.user_id == user.id)
    )
    pl = res.scalar_one_or_none()
    if pl is None:
        raise HTTPException(status_code=404, detail="听单不存在")

    if payload.name is not None:
        pl.name = payload.name
    if payload.default_mode is not None:
        pl.default_mode = payload.default_mode
    if payload.default_pause_sec is not None:
        pl.default_pause_sec = payload.default_pause_sec
    if payload.include_explanation is not None:
        pl.include_explanation = payload.include_explanation
    if payload.last_played_item_id is not None:
        pl.last_played_item_id = payload.last_played_item_id
    if payload.last_position_ms is not None:
        pl.last_position_ms = payload.last_position_ms

    if payload.ordered_item_ids is not None:
        # Deduplicate preserving order; removing from playlist NEVER deletes the underlying StudyItem
        await db.execute(delete(PlaylistItem).where(PlaylistItem.playlist_id == pl.id))
        seen: set[str] = set()
        for idx, sid in enumerate(payload.ordered_item_ids):
            if sid in seen:
                continue
            seen.add(sid)
            db.add(PlaylistItem(id=new_id(), playlist_id=pl.id, study_item_id=sid, sort_order=idx))

    pl.version += 1
    await db.commit()
    await db.refresh(pl)
    return await serialize_playlist(db, pl)


@router.post("/{playlist_id}/preflight")
async def preflight(
    playlist_id: str,
    mode: str | None = None,
    pause_sec: int | None = None,
    include_explanation: bool | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await preflight_playlist(
        db=db,
        user=user,
        playlist_id=playlist_id,
        mode_override=mode,
        pause_sec_override=pause_sec,
        include_explanation=include_explanation,
    )


@router.post("/{playlist_id}/synthesize")
async def synthesize(
    playlist_id: str,
    speed: float = 1.0,
    voice_id: str | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    storage = get_storage()
    pref = (
        await db.execute(select(VoicePreference).where(VoicePreference.user_id == user.id))
    ).scalar_one_or_none()
    chosen_voice = voice_id or (pref.active_voice_id if pref else None)
    ds_key = pref.dashscope_api_key_override if pref else None
    tts = get_tts_provider(
        dashscope_api_key=ds_key,
        voice_id=chosen_voice,
        require_live_key=True,
    )
    return await synthesize_playlist_audio(
        db=db,
        storage=storage,
        tts_provider=tts,
        user=user,
        playlist_id=playlist_id,
        speed=speed,
        voice_id=chosen_voice,
    )


@router.get("/audio/{study_item_id}/{segment_type}")
async def download_audio_segment(
    study_item_id: str,
    segment_type: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    res = await db.execute(
        select(TtsAudioAsset).where(
            TtsAudioAsset.user_id == user.id,
            TtsAudioAsset.study_item_id == study_item_id,
            TtsAudioAsset.segment_type == segment_type,
        )
    )
    seg = res.scalar_one_or_none()
    if seg is None or not seg.remote_key:
        raise HTTPException(status_code=404, detail="音频片段不存在")
    storage = get_storage()
    data = storage.get_bytes(seg.remote_key)
    media = "audio/wav" if data[:4] == b"RIFF" or seg.remote_key.endswith(".wav") else "audio/mpeg"
    return Response(content=data, media_type=media)
