import re
from typing import Any

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import Playlist, PlaylistItem, StudyItem, TtsAudioAsset, User, new_id
from app.providers.base import TTSProvider
from app.services.ocr_pipeline import serialize_item
from app.storage.local_storage import LocalStorage


def _clean_for_speech(text: str) -> str:
    """Strip Markdown/arrow markup so TTS reads notes naturally."""
    out = (text or "").strip()
    out = re.sub(r"\*\*(.+?)\*\*", r"\1", out)
    out = re.sub(r"\$\\rightarrow\$|\\rightarrow|->", "，对应", out)
    out = re.sub(r"(^|\n)[ \t]*[\*\-•][ \t]+", r"\1", out)
    out = out.replace("~", "。")
    out = re.sub(r"\s+", " ", out).strip()
    return out


def _build_spoken_segments(item: StudyItem, mode: str, include_explanation: bool) -> dict[str, str]:
    base_text = _clean_for_speech(item.spoken_script_override or item.stem)
    effective_mode = "verbatim" if item.item_type == "knowledge_card" else mode
    if effective_mode == "verbatim":
        prefix = f"{item.title}。" if item.title else ""
        return {"title_body": f"{prefix}{base_text}"}

    opts = item.options_json or []
    opt_text = " ".join(_clean_for_speech(o) for o in opts) if opts else ""
    stem_text = f"{base_text} {opt_text}".strip()
    segments: dict[str, str] = {"question_stem": stem_text}
    if effective_mode == "pause_qa" and item.confirmed_answer:
        segments["answer"] = f"答案，{_clean_for_speech(item.confirmed_answer)}。"
        if include_explanation and item.explanation:
            segments["explanation"] = _clean_for_speech(item.explanation)
    return segments


def _estimate_text_ms(text: str, speed: float = 1.0) -> int:
    return max(800, int((max(1, len(text.strip())) / (4.5 * max(0.5, speed))) * 1000))


async def serialize_playlist(db: AsyncSession, playlist: Playlist) -> dict[str, Any]:
    res = await db.execute(
        select(PlaylistItem, StudyItem)
        .join(StudyItem, PlaylistItem.study_item_id == StudyItem.id)
        .where(
            PlaylistItem.playlist_id == playlist.id,
            StudyItem.deleted_at.is_(None),
        )
        .order_by(PlaylistItem.sort_order.asc())
    )
    rows = res.all()
    item_ids = [item.id for _, item in rows]
    audio_map: dict[tuple[str, str], TtsAudioAsset] = {}
    if item_ids:
        a_res = await db.execute(
            select(TtsAudioAsset).where(TtsAudioAsset.study_item_id.in_(item_ids))
        )
        for a in a_res.scalars().all():
            audio_map[(a.study_item_id, a.segment_type)] = a

    items_out: list[dict[str, Any]] = []
    for p_item, item in rows:
        related_audio = [
            {
                "segment_type": seg.segment_type,
                "content_version": seg.content_version,
                "duration_ms": seg.duration_ms,
                "status": seg.status,
                "is_stale": seg.content_version < item.content_version,
                "remote_key": seg.remote_key,
                "error_message": seg.error_message,
            }
            for (sid, _), seg in audio_map.items()
            if sid == item.id
        ]
        items_out.append(
            {
                "playlist_item_id": p_item.id,
                "study_item_id": item.id,
                "sort_order": p_item.sort_order,
                "mode_override": p_item.mode_override,
                "has_stale_audio": any(a["is_stale"] for a in related_audio),
                "audio_segments": related_audio,
                "item": serialize_item(item),
            }
        )

    return {
        "id": playlist.id,
        "name": playlist.name,
        "default_mode": playlist.default_mode,
        "default_pause_sec": playlist.default_pause_sec,
        "include_explanation": playlist.include_explanation,
        "last_played_item_id": playlist.last_played_item_id,
        "last_position_ms": playlist.last_position_ms,
        "version": playlist.version,
        "items": items_out,
        "updated_at": playlist.updated_at.isoformat(),
    }


async def preflight_playlist(
    db: AsyncSession,
    user: User,
    playlist_id: str,
    mode_override: str | None = None,
    pause_sec_override: int | None = None,
    include_explanation: bool | None = None,
) -> dict[str, Any]:
    """Validate playlist items before bedtime playback (A04 & A11)."""
    p_res = await db.execute(
        select(Playlist).where(Playlist.id == playlist_id, Playlist.user_id == user.id)
    )
    playlist = p_res.scalar_one_or_none()
    if playlist is None:
        raise HTTPException(status_code=404, detail="听单不存在")

    mode = mode_override or playlist.default_mode
    pause_sec = pause_sec_override if pause_sec_override is not None else playlist.default_pause_sec
    inc_expl = playlist.include_explanation if include_explanation is None else include_explanation

    res = await db.execute(
        select(PlaylistItem, StudyItem)
        .join(StudyItem, PlaylistItem.study_item_id == StudyItem.id)
        .where(
            PlaylistItem.playlist_id == playlist.id,
            StudyItem.deleted_at.is_(None),
        )
        .order_by(PlaylistItem.sort_order.asc())
    )
    rows = res.all()
    item_ids = [it.id for _, it in rows]
    audio_by_item: dict[str, list[TtsAudioAsset]] = {}
    if item_ids:
        a_res = await db.execute(
            select(TtsAudioAsset).where(TtsAudioAsset.study_item_id.in_(item_ids))
        )
        for seg in a_res.scalars().all():
            audio_by_item.setdefault(seg.study_item_id, []).append(seg)

    playable: list[dict[str, Any]] = []
    blocked: list[dict[str, Any]] = []
    total_duration_ms = 0

    for p_item, item in rows:
        item_mode = p_item.mode_override or mode
        if item.review_state == "needs_review":
            blocked.append(
                {
                    "study_item_id": item.id,
                    "title": item.title or item.stem[:20],
                    "reason_code": "needs_review",
                    "reason_label": "待校对文字默认跳过",
                    "suggested_action": "review_item",
                }
            )
            continue

        if (
            item.needs_visual
            and not item.spoken_script_override
            and not (item.item_type == "knowledge_card" and len((item.stem or "").strip()) >= 15)
        ):
            blocked.append(
                {
                    "study_item_id": item.id,
                    "title": item.title or item.stem[:20],
                    "reason_code": "needs_visual",
                    "reason_label": "需要看图（依赖图片/图表/复杂公式）",
                    "suggested_action": "add_spoken_script",
                }
            )
            continue

        if item.item_type == "knowledge_card":
            item_mode = "verbatim"

        if item_mode == "pause_qa" and not item.confirmed_answer:
            blocked.append(
                {
                    "study_item_id": item.id,
                    "title": item.title or item.stem[:20],
                    "reason_code": "missing_confirmed_answer",
                    "reason_label": "没有已确认答案，仅允许「仅听问题」模式",
                    "suggested_action": "switch_to_question_only",
                }
            )
            continue

        segments = _build_spoken_segments(item, item_mode, inc_expl)
        existing_audio = audio_by_item.get(item.id, [])
        is_stale = any(a.content_version < item.content_version for a in existing_audio)
        est_ms = sum(_estimate_text_ms(txt) for txt in segments.values())
        if item_mode in ("pause_qa", "question_only"):
            est_ms += pause_sec * 1000
        total_duration_ms += est_ms

        playable.append(
            {
                "study_item_id": item.id,
                "title": item.title or item.stem[:24],
                "mode": item_mode,
                "pause_sec": pause_sec,
                "segments_preview": segments,
                "estimated_duration_ms": est_ms,
                "has_stale_audio": is_stale,
                "content_version": item.content_version,
            }
        )

    return {
        "playlist_id": playlist.id,
        "mode": mode,
        "pause_sec": pause_sec,
        "playable_count": len(playable),
        "blocked_count": len(blocked),
        "estimated_total_duration_ms": total_duration_ms,
        "playable": playable,
        "blocked": blocked,
        "has_stale_audio": any(p["has_stale_audio"] for p in playable),
    }


async def synthesize_playlist_audio(
    db: AsyncSession,
    storage: LocalStorage,
    tts_provider: TTSProvider,
    user: User,
    playlist_id: str,
    speed: float = 1.0,
    only_stale_or_missing: bool = True,
    voice_id: str | None = None,
) -> dict[str, Any]:
    """Synthesize TTS segments with per-item failure isolation, voice_id awareness, and content_version tracking."""
    pf = await preflight_playlist(db, user, playlist_id)
    results: list[dict[str, Any]] = []
    failed: list[dict[str, Any]] = []
    voice_tag = (voice_id or "default").replace("/", "_")

    for entry in pf["playable"]:
        item_id = entry["study_item_id"]
        cv = entry["content_version"]
        segments: dict[str, str] = entry["segments_preview"]
        item_ok = True

        for seg_type, text in segments.items():
            existing_res = await db.execute(
                select(TtsAudioAsset).where(
                    TtsAudioAsset.study_item_id == item_id,
                    TtsAudioAsset.segment_type == seg_type,
                )
            )
            seg_row = existing_res.scalar_one_or_none()
            if (
                only_stale_or_missing
                and seg_row is not None
                and seg_row.status == "ready"
                and seg_row.content_version == cv
                and seg_row.remote_key
                and f"_{voice_tag}_hd48k." in seg_row.remote_key
            ):
                results.append(
                    {
                        "study_item_id": item_id,
                        "segment_type": seg_type,
                        "status": "cached",
                        "content_version": cv,
                        "duration_ms": seg_row.duration_ms,
                        "remote_key": seg_row.remote_key,
                    }
                )
                continue

            try:
                audio_bytes, dur_ms = await tts_provider.synthesize(
                    text=text,
                    voice=voice_id or "",
                    speed=speed,
                )
                ext = "wav" if audio_bytes[:4] == b"RIFF" else "mp3"
                key = storage.put_bytes(
                    user.id, "audio", f"{item_id}_{seg_type}_v{cv}_{voice_tag}_hd48k.{ext}", audio_bytes
                )
                if seg_row is None:
                    seg_row = TtsAudioAsset(
                        id=new_id(),
                        user_id=user.id,
                        study_item_id=item_id,
                        segment_type=seg_type,
                        content_version=cv,
                        remote_key=key,
                        duration_ms=dur_ms,
                        status="ready",
                        error_message=None,
                    )
                    db.add(seg_row)
                else:
                    seg_row.content_version = cv
                    seg_row.remote_key = key
                    seg_row.duration_ms = dur_ms
                    seg_row.status = "ready"
                    seg_row.error_message = None
                await db.commit()
                results.append(
                    {
                        "study_item_id": item_id,
                        "segment_type": seg_type,
                        "status": "generated",
                        "content_version": cv,
                        "duration_ms": dur_ms,
                        "remote_key": key,
                    }
                )
            except Exception as exc:
                item_ok = False
                if seg_row is None:
                    seg_row = TtsAudioAsset(
                        id=new_id(),
                        user_id=user.id,
                        study_item_id=item_id,
                        segment_type=seg_type,
                        content_version=cv,
                        status="failed",
                        error_message=str(exc),
                    )
                    db.add(seg_row)
                else:
                    seg_row.status = "failed"
                    seg_row.error_message = str(exc)
                await db.commit()
                failed.append(
                    {
                        "study_item_id": item_id,
                        "segment_type": seg_type,
                        "error": str(exc),
                    }
                )
        if not item_ok:
            continue

    return {
        "playlist_id": playlist_id,
        "generated_or_cached": results,
        "failed": failed,
        "blocked_by_preflight": pf["blocked"],
    }
