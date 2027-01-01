from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import get_settings
from app.core.config import get_settings
from app.core.security import create_access_token, get_current_user, hash_password, verify_password
from app.db.models import Device, User, new_id
from app.db.session import get_db

router = APIRouter(prefix="/auth", tags=["auth"])
settings = get_settings()
settings = get_settings()


class RegisterIn(BaseModel):
    email: str = Field(min_length=3, max_length=255)
    password: str = Field(min_length=6, max_length=128)
    display_name: str = Field(min_length=1, max_length=100)
    device_id: str | None = None
    device_name: str = "当前设备"
    platform: str = "android"


class LoginIn(BaseModel):
    email: str
    password: str
    device_id: str | None = None
    device_name: str = "当前设备"
    platform: str = "android"


class DevQuickLoginIn(BaseModel):
    email: str = "na@gmail.com"
    device_id: str | None = None
    device_name: str = "当前设备"
    platform: str = "android"


def _user_dict(user: User) -> dict:
    return {
        "id": user.id,
        "email": user.email,
        "display_name": user.display_name,
        "cloud_ai_consent": user.cloud_ai_consent,
        "cloud_consent_at": user.cloud_consent_at.isoformat() if user.cloud_consent_at else None,
        "created_at": user.created_at.isoformat(),
    }


@router.post("/register", status_code=status.HTTP_201_CREATED)
async def register(payload: RegisterIn, db: AsyncSession = Depends(get_db)):
    email = payload.email.strip().lower()
    exists = await db.execute(select(User).where(User.email == email))
    if exists.scalar_one_or_none() is not None:
        raise HTTPException(status_code=409, detail="该邮箱已注册")
    user = User(
        id=new_id(),
        email=email,
        display_name=payload.display_name.strip(),
        password_hash=hash_password(payload.password),
    )
    db.add(user)
    await db.flush()
    if payload.device_id:
        dev_res = await db.execute(select(Device).where(Device.id == payload.device_id))
        dev = dev_res.scalar_one_or_none()
        if dev is None:
            db.add(
                Device(
                    id=payload.device_id,
                    user_id=user.id,
                    device_name=payload.device_name,
                    platform=payload.platform,
                    last_seen_at=datetime.now(timezone.utc),
                )
            )
        else:
            # Reassign device to new account and clear prior account's continuity state (A12)
            dev.user_id = user.id
            dev.device_name = payload.device_name
            dev.platform = payload.platform
            dev.continuity_json = None
            dev.last_seen_at = datetime.now(timezone.utc)
    await db.commit()
    await db.refresh(user)
    token = create_access_token(user.id)
    return {"access_token": token, "token_type": "bearer", "user": _user_dict(user)}


@router.post("/login")
async def login(payload: LoginIn, db: AsyncSession = Depends(get_db)):
    email = payload.email.strip().lower()
    res = await db.execute(select(User).where(User.email == email))
    user = res.scalar_one_or_none()
    if user is None or not verify_password(payload.password, user.password_hash):
        raise HTTPException(status_code=401, detail="邮箱或密码错误")

    if payload.device_id:
        dev_res = await db.execute(select(Device).where(Device.id == payload.device_id))
        dev = dev_res.scalar_one_or_none()
        if dev is None:
            db.add(
                Device(
                    id=payload.device_id,
                    user_id=user.id,
                    device_name=payload.device_name,
                    platform=payload.platform,
                    last_seen_at=datetime.now(timezone.utc),
                )
            )
        else:
            dev.user_id = user.id
            dev.device_name = payload.device_name
            dev.platform = payload.platform
            dev.last_seen_at = datetime.now(timezone.utc)
        await db.commit()

    token = create_access_token(user.id)
    return {"access_token": token, "token_type": "bearer", "user": _user_dict(user)}


@router.post("/dev-quick-login")
async def dev_quick_login(payload: DevQuickLoginIn, db: AsyncSession = Depends(get_db)):
    """Local development convenience endpoint (disabled outside mock/dev mode)."""
    if settings.provider_mode != "mock" and not settings.debug:
        raise HTTPException(status_code=404, detail="Not found")

    email = payload.email.strip().lower()
    res = await db.execute(select(User).where(User.email == email))
    user = res.scalar_one_or_none()
    if user is None:
        res = await db.execute(select(User).where(User.display_name == "test"))
        user = res.scalar_one_or_none()
    if user is None:
        raise HTTPException(status_code=404, detail="测试账号不存在")

    if payload.device_id:
        dev_res = await db.execute(select(Device).where(Device.id == payload.device_id))
        dev = dev_res.scalar_one_or_none()
        if dev is None:
            db.add(
                Device(
                    id=payload.device_id,
                    user_id=user.id,
                    device_name=payload.device_name,
                    platform=payload.platform,
                    last_seen_at=datetime.now(timezone.utc),
                )
            )
        else:
            dev.user_id = user.id
            dev.device_name = payload.device_name
            dev.platform = payload.platform
            dev.last_seen_at = datetime.now(timezone.utc)
        await db.commit()

    token = create_access_token(user.id)
    return {"access_token": token, "token_type": "bearer", "user": _user_dict(user)}


@router.get("/me")
async def me(user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    dev_res = await db.execute(select(Device).where(Device.user_id == user.id))
    devices = [
        {
            "id": d.id,
            "device_name": d.device_name,
            "platform": d.platform,
            "last_seen_at": d.last_seen_at.isoformat(),
            "continuity": d.continuity_json,
        }
        for d in dev_res.scalars().all()
    ]
    return {"user": _user_dict(user), "devices": devices}
