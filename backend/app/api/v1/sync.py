from typing import Any

from fastapi import APIRouter, Depends, Query, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import decode_access_token, get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services.sync_service import (
    list_conflicts,
    pull_changes,
    push_mutations,
    resolve_conflict,
    upsert_device_continuity,
    ws_manager,
)

router = APIRouter(prefix="/sync", tags=["sync"])


class PushIn(BaseModel):
    device_id: str | None = None
    mutations: list[dict[str, Any]] = Field(default_factory=list)


class ResolveConflictIn(BaseModel):
    choice: str  # keep_local | keep_server | merged
    merged_payload: dict[str, Any] | None = None
    device_id: str | None = None


class ContinuityIn(BaseModel):
    device_id: str
    device_name: str = "我的设备"
    platform: str = "android"
    continuity: dict[str, Any]


@router.post("/push")
async def sync_push(
    payload: PushIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await push_mutations(db, user, payload.device_id, payload.mutations)


@router.get("/pull")
async def sync_pull(
    since_seq: int = Query(0, ge=0),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await pull_changes(db, user, since_seq=since_seq)


@router.get("/conflicts")
async def get_conflicts(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return {"conflicts": await list_conflicts(db, user)}


@router.post("/conflicts/{conflict_id}/resolve")
async def resolve(
    conflict_id: str,
    payload: ResolveConflictIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await resolve_conflict(
        db=db,
        user=user,
        conflict_id=conflict_id,
        choice=payload.choice,
        merged_payload=payload.merged_payload,
        device_id=payload.device_id,
    )


@router.post("/continuity")
async def update_continuity(
    payload: ContinuityIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await upsert_device_continuity(
        db, user, payload.device_id, payload.device_name, payload.platform, payload.continuity
    )


@router.websocket("/ws")
async def sync_websocket(
    websocket: WebSocket,
    token: str = Query(...),
    device_id: str | None = Query(None),
):
    try:
        claims = decode_access_token(token)
        user_id = claims.get("sub")
        if not user_id:
            await websocket.close(code=4401)
            return
    except Exception:
        await websocket.close(code=4401)
        return

    await ws_manager.connect(user_id, device_id, websocket)
    try:
        while True:
            msg = await websocket.receive_text()
            if msg == "ping":
                await websocket.send_json({"type": "pong"})
    except WebSocketDisconnect:
        ws_manager.disconnect(user_id, websocket)
