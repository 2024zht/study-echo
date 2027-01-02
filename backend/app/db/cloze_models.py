from datetime import datetime, timezone
from typing import Any
from uuid import uuid4

from sqlalchemy import JSON, DateTime, ForeignKey, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base


def _new_id() -> str:
    return str(uuid4())


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


class StudyItemCloze(Base):
    """Per-user text cloze deletion & image occlusion masks for a StudyItem."""

    __tablename__ = "study_item_clozes"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_new_id)
    user_id: Mapped[str] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    study_item_id: Mapped[str] = mapped_column(
        ForeignKey("study_items.id", ondelete="CASCADE"), index=True, nullable=False
    )
    cloze_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    occlusion_rects_json: Mapped[list[dict[str, Any]]] = mapped_column(
        JSON, default=list, nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=_utcnow, onupdate=_utcnow, nullable=False
    )

    __table_args__ = (
        UniqueConstraint("user_id", "study_item_id", name="uq_study_item_cloze_user_item"),
    )
