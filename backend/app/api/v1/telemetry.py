from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services.telemetry_service import (
    TelemetryEventIn,
    compute_beta_metrics,
    record_telemetry_event,
)

router = APIRouter(prefix="/telemetry", tags=["telemetry"])


@router.post("/events", status_code=201)
async def ingest_event(
    payload: TelemetryEventIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    try:
        return await record_telemetry_event(db, user, payload)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.get("/metrics")
async def get_metrics(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await compute_beta_metrics(db, user)
