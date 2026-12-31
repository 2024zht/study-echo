from datetime import datetime, timezone
from typing import Any

from fastapi import HTTPException, WebSocket
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import (
    Device,
    PdfAnnotation,
    StudyItem,
    SyncChangelog,
    SyncConflict,
    User,
    new_id,
)
from app.services.ocr_pipeline import serialize_item
from app.services.pdf_service import serialize_annotation


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


class ConnectionManager:
    """In-memory per-user WebSocket broadcaster for <5s multi-device sync hints."""

    def __init__(self) -> None:
        self._connections: dict[str, list[tuple[str | None, WebSocket]]] = {}

    async def connect(self, user_id: str, device_id: str | None, ws: WebSocket) -> None:
        await ws.accept()
        self._connections.setdefault(user_id, []).append((device_id, ws))

    def disconnect(self, user_id: str, ws: WebSocket) -> None:
        conns = self._connections.get(user_id, [])
        self._connections[user_id] = [(did, sock) for did, sock in conns if sock is not ws]
        if not self._connections[user_id]:
            self._connections.pop(user_id, None)

    async def broadcast_sync_hint(
        self, user_id: str, latest_seq: int, exclude_device_id: str | None = None
    ) -> None:
        conns = list(self._connections.get(user_id, []))
        dead: list[WebSocket] = []
        message = {"type": "sync_hint", "latest_seq": latest_seq}
        for did, ws in conns:
            if exclude_device_id and did == exclude_device_id:
                continue
            try:
                await ws.send_json(message)
            except Exception:
                dead.append(ws)
        for ws in dead:
            self.disconnect(user_id, ws)


ws_manager = ConnectionManager()


async def _append_changelog(
    db: AsyncSession,
    user_id: str,
    entity_type: str,
    entity_id: str,
    operation: str,
    payload: dict[str, Any],
    version: int,
    client_mutation_id: str | None,
    origin_device_id: str | None,
) -> int:
    entry = SyncChangelog(
        user_id=user_id,
        entity_type=entity_type,
        entity_id=entity_id,
        operation=operation,
        payload_json=payload,
        version=version,
        client_mutation_id=client_mutation_id,
        origin_device_id=origin_device_id,
    )
    db.add(entry)
    await db.flush()
    return entry.seq


def _apply_item_fields(item: StudyItem, payload: dict[str, Any]) -> bool:
    """Apply sync payload onto StudyItem and return True if spoken content changed."""
    content_changed = False
    mapping = {
        "item_type": "item_type",
        "title": "title",
        "stem": "stem",
        "options": "options_json",
        "question_type": "question_type",
        "confirmed_answer": "confirmed_answer",
        "ai_suggested_answer": "ai_suggested_answer",
        "explanation": "explanation",
        "personal_note": "personal_note",
        "needs_visual": "needs_visual",
        "spoken_script_override": "spoken_script_override",
        "is_disputed": "is_disputed",
        "dispute_reason": "dispute_reason",
        "is_favorited": "is_favorited",
        "subject": "subject",
        "chapter": "chapter",
        "tags": "tags_json",
        "review_state": "review_state",
        "source_anchor": "source_anchor_json",
        "source_status": "source_status",
    }
    spoken_keys = {"title", "stem", "options", "confirmed_answer", "explanation", "spoken_script_override"}
    for k, attr in mapping.items():
        if k in payload:
            old = getattr(item, attr)
            if old != payload[k]:
                setattr(item, attr, payload[k])
                if k in spoken_keys:
                    content_changed = True
    return content_changed


async def push_mutations(
    db: AsyncSession,
    user: User,
    device_id: str | None,
    mutations: list[dict[str, Any]],
) -> dict[str, Any]:
    """Process client offline outbox mutations with optimistic locking & dual-version conflict capture."""
    acks: list[dict[str, Any]] = []
    conflicts: list[dict[str, Any]] = []
    latest_seq = 0

    for mut in mutations:
        mut_id = mut.get("client_mutation_id")
        entity_type = mut["entity_type"]
        entity_id = mut["entity_id"]
        op = mut.get("operation", "upsert")
        base_version = mut.get("base_version")
        payload = mut.get("payload") or {}

        # Idempotency check on client_mutation_id
        if mut_id:
            dup_res = await db.execute(
                select(SyncChangelog).where(
                    SyncChangelog.user_id == user.id,
                    SyncChangelog.client_mutation_id == mut_id,
                )
            )
            dup = dup_res.scalar_one_or_none()
            if dup is not None:
                acks.append(
                    {
                        "client_mutation_id": mut_id,
                        "entity_id": entity_id,
                        "status": "duplicate_ack",
                        "version": dup.version,
                        "seq": dup.seq,
                    }
                )
                latest_seq = max(latest_seq, dup.seq)
                continue

        if entity_type == "study_item":
            res = await db.execute(
                select(StudyItem).where(StudyItem.id == entity_id, StudyItem.user_id == user.id)
            )
            item = res.scalar_one_or_none()

            if item is None:
                if op == "delete":
                    acks.append({"client_mutation_id": mut_id, "entity_id": entity_id, "status": "ok", "version": 0})
                    continue
                item = StudyItem(
                    id=entity_id,
                    user_id=user.id,
                    item_type=payload.get("item_type", "knowledge_card"),
                    stem=payload.get("stem", ""),
                    source_status=payload.get("source_status", "manual"),
                )
                _apply_item_fields(item, payload)
                db.add(item)
                await db.flush()
                serialized = serialize_item(item)
                seq = await _append_changelog(
                    db, user.id, entity_type, item.id, "upsert", serialized, item.version, mut_id, device_id
                )
                latest_seq = max(latest_seq, seq)
                acks.append({"client_mutation_id": mut_id, "entity_id": item.id, "status": "ok", "version": item.version, "seq": seq})
            else:
                # Optimistic concurrency conflict check (A07)
                version_mismatch = base_version is not None and base_version < item.version
                delete_vs_edit = (item.deleted_at is not None and op == "upsert") or (
                    op == "delete" and base_version is not None and base_version < item.version
                )
                if version_mismatch or delete_vs_edit:
                    conflict = SyncConflict(
                        id=new_id(),
                        user_id=user.id,
                        entity_type=entity_type,
                        entity_id=entity_id,
                        conflict_kind="delete_vs_edit" if delete_vs_edit else "concurrent_edit",
                        local_payload_json=payload,
                        server_payload_json=serialize_item(item),
                        base_version=base_version or 0,
                        server_version=item.version,
                    )
                    db.add(conflict)
                    await db.flush()
                    conflicts.append(
                        {
                            "conflict_id": conflict.id,
                            "client_mutation_id": mut_id,
                            "entity_type": entity_type,
                            "entity_id": entity_id,
                            "conflict_kind": conflict.conflict_kind,
                            "local_payload": conflict.local_payload_json,
                            "server_payload": conflict.server_payload_json,
                            "server_version": conflict.server_version,
                        }
                    )
                    continue

                if op == "delete":
                    item.deleted_at = _utcnow()
                    item.version += 1
                    serialized = serialize_item(item)
                    seq = await _append_changelog(
                        db, user.id, entity_type, item.id, "delete", serialized, item.version, mut_id, device_id
                    )
                else:
                    if _apply_item_fields(item, payload):
                        item.content_version += 1
                    item.version += 1
                    item.updated_at = _utcnow()
                    serialized = serialize_item(item)
                    seq = await _append_changelog(
                        db, user.id, entity_type, item.id, "upsert", serialized, item.version, mut_id, device_id
                    )
                latest_seq = max(latest_seq, seq)
                acks.append({"client_mutation_id": mut_id, "entity_id": item.id, "status": "ok", "version": item.version, "seq": seq})

        elif entity_type == "pdf_annotation":
            # Different UUID annotations naturally merge without conflict (F05)
            res = await db.execute(
                select(PdfAnnotation).where(
                    PdfAnnotation.id == entity_id, PdfAnnotation.user_id == user.id
                )
            )
            ann = res.scalar_one_or_none()
            if ann is None and op == "upsert":
                ann = PdfAnnotation(
                    id=entity_id,
                    user_id=user.id,
                    textbook_id=payload["textbook_id"],
                    page_index=int(payload["page_index"]),
                    kind=payload.get("kind", "highlight"),
                    color_hex=payload.get("color_hex", "#F59E0B"),
                    norm_rects_json=payload.get("norm_rects", []),
                    ink_strokes_json=payload.get("ink_strokes", []),
                    extracted_text=payload.get("extracted_text"),
                    matched_block_ids_json=payload.get("matched_block_ids", []),
                    excluded_block_ids_json=payload.get("excluded_block_ids", []),
                    note_text=payload.get("note_text"),
                    chapter_label=payload.get("chapter_label"),
                )
                db.add(ann)
                await db.flush()
                serialized = serialize_annotation(ann)
                seq = await _append_changelog(
                    db, user.id, entity_type, ann.id, "upsert", serialized, ann.version, mut_id, device_id
                )
                latest_seq = max(latest_seq, seq)
                acks.append({"client_mutation_id": mut_id, "entity_id": ann.id, "status": "ok", "version": ann.version, "seq": seq})
            elif ann is not None:
                if op == "delete":
                    ann.deleted_at = _utcnow()
                else:
                    for k, attr in (
                        ("extracted_text", "extracted_text"),
                        ("note_text", "note_text"),
                        ("color_hex", "color_hex"),
                        ("norm_rects", "norm_rects_json"),
                        ("ink_strokes", "ink_strokes_json"),
                        ("excluded_block_ids", "excluded_block_ids_json"),
                    ):
                        if k in payload:
                            setattr(ann, attr, payload[k])
                ann.version += 1
                ann.updated_at = _utcnow()
                serialized = serialize_annotation(ann)
                seq = await _append_changelog(
                    db, user.id, entity_type, ann.id, op, serialized, ann.version, mut_id, device_id
                )
                latest_seq = max(latest_seq, seq)
                acks.append({"client_mutation_id": mut_id, "entity_id": ann.id, "status": "ok", "version": ann.version, "seq": seq})

    await db.commit()
    if latest_seq > 0:
        await ws_manager.broadcast_sync_hint(user.id, latest_seq, exclude_device_id=device_id)

    return {"acks": acks, "conflicts": conflicts, "latest_seq": latest_seq}


async def pull_changes(db: AsyncSession, user: User, since_seq: int = 0) -> dict[str, Any]:
    res = await db.execute(
        select(SyncChangelog)
        .where(SyncChangelog.user_id == user.id, SyncChangelog.seq > since_seq)
        .order_by(SyncChangelog.seq.asc())
        .limit(500)
    )
    rows = list(res.scalars().all())
    latest = rows[-1].seq if rows else since_seq
    return {
        "since_seq": since_seq,
        "latest_seq": latest,
        "changes": [
            {
                "seq": r.seq,
                "entity_type": r.entity_type,
                "entity_id": r.entity_id,
                "operation": r.operation,
                "payload": r.payload_json,
                "version": r.version,
                "origin_device_id": r.origin_device_id,
                "created_at": r.created_at.isoformat(),
            }
            for r in rows
        ],
    }


async def list_conflicts(db: AsyncSession, user: User) -> list[dict[str, Any]]:
    res = await db.execute(
        select(SyncConflict)
        .where(SyncConflict.user_id == user.id, SyncConflict.resolution_status == "pending")
        .order_by(SyncConflict.created_at.desc())
    )
    return [
        {
            "id": c.id,
            "entity_type": c.entity_type,
            "entity_id": c.entity_id,
            "conflict_kind": c.conflict_kind,
            "local_payload": c.local_payload_json,
            "server_payload": c.server_payload_json,
            "base_version": c.base_version,
            "server_version": c.server_version,
            "resolution_status": c.resolution_status,
            "created_at": c.created_at.isoformat(),
        }
        for c in res.scalars().all()
    ]


async def resolve_conflict(
    db: AsyncSession,
    user: User,
    conflict_id: str,
    choice: str,  # keep_local | keep_server | merged
    merged_payload: dict[str, Any] | None = None,
    device_id: str | None = None,
) -> dict[str, Any]:
    res = await db.execute(
        select(SyncConflict).where(SyncConflict.id == conflict_id, SyncConflict.user_id == user.id)
    )
    conflict = res.scalar_one_or_none()
    if conflict is None:
        raise HTTPException(status_code=404, detail="冲突记录不存在")

    latest_seq = 0
    if conflict.entity_type == "study_item":
        item_res = await db.execute(
            select(StudyItem).where(StudyItem.id == conflict.entity_id, StudyItem.user_id == user.id)
        )
        item = item_res.scalar_one_or_none()
        if item is not None:
            if choice == "keep_local":
                if _apply_item_fields(item, conflict.local_payload_json):
                    item.content_version += 1
                item.deleted_at = None
                item.version += 1
            elif choice == "merged" and merged_payload:
                if _apply_item_fields(item, merged_payload):
                    item.content_version += 1
                item.deleted_at = None
                item.version += 1
            else:
                # keep_server leaves server item untouched, still bumps changelog so clients align
                item.version += 1
            serialized = serialize_item(item)
            latest_seq = await _append_changelog(
                db, user.id, "study_item", item.id, "upsert", serialized, item.version, f"resolve:{conflict.id}", device_id
            )

    conflict.resolution_status = "resolved"
    conflict.resolved_choice = choice
    conflict.resolved_at = _utcnow()
    await db.commit()
    if latest_seq > 0:
        await ws_manager.broadcast_sync_hint(user.id, latest_seq)
    return {"conflict_id": conflict.id, "resolved_choice": choice, "latest_seq": latest_seq}


async def upsert_device_continuity(
    db: AsyncSession,
    user: User,
    device_id: str,
    device_name: str,
    platform: str,
    continuity: dict[str, Any],
) -> dict[str, Any]:
    res = await db.execute(
        select(Device).where(Device.id == device_id, Device.user_id == user.id)
    )
    dev = res.scalar_one_or_none()
    if dev is None:
        dev = Device(
            id=device_id,
            user_id=user.id,
            device_name=device_name,
            platform=platform,
            continuity_json=continuity,
            last_seen_at=_utcnow(),
        )
        db.add(dev)
    else:
        dev.device_name = device_name
        dev.platform = platform
        dev.continuity_json = continuity
        dev.last_seen_at = _utcnow()
    await db.commit()
    return {"device_id": dev.id, "continuity": dev.continuity_json, "last_seen_at": dev.last_seen_at.isoformat()}
