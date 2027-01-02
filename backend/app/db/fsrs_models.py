from datetime import date, datetime, timezone
from uuid import uuid4

from sqlalchemy import (
    Boolean,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base


def _new_id() -> str:
    return str(uuid4())


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


class UserStudyGoal(Base):
    """Per-user exam countdown target & FSRS sprint-compression settings."""

    __tablename__ = "user_study_goals"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_new_id)
    user_id: Mapped[str] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"),
        unique=True,
        index=True,
        nullable=False,
    )
    exam_name: Mapped[str] = mapped_column(
        String(120), default="考研冲刺", nullable=False
    )
    exam_target_date: Mapped[date | None] = mapped_column(Date, nullable=True)
    daily_review_cap: Mapped[int] = mapped_column(Integer, default=30, nullable=False)
    sprint_mode: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=_utcnow, onupdate=_utcnow, nullable=False
    )


class FsrsCard(Base):
    """FSRS-5 spaced repetition memory state for a user's StudyItem."""

    __tablename__ = "fsrs_cards"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=_new_id)
    user_id: Mapped[str] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    study_item_id: Mapped[str] = mapped_column(
        ForeignKey("study_items.id", ondelete="CASCADE"), index=True, nullable=False
    )
    stability: Mapped[float] = mapped_column(Float, default=0.0, nullable=False)
    difficulty: Mapped[float] = mapped_column(Float, default=0.0, nullable=False)
    elapsed_days: Mapped[float] = mapped_column(Float, default=0.0, nullable=False)
    scheduled_days: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    reps: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    lapses: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    state: Mapped[str] = mapped_column(
        String(20), default="new", nullable=False
    )  # new | learning | review | relearning
    last_review_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    due_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=_utcnow, index=True, nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=_utcnow, onupdate=_utcnow, nullable=False
    )

    __table_args__ = (
        UniqueConstraint("user_id", "study_item_id", name="uq_fsrs_card_user_item"),
        Index("ix_fsrs_cards_user_due", "user_id", "due_at"),
    )
