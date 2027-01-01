from datetime import date, datetime, timezone
from typing import Any
from uuid import uuid4

from sqlalchemy import (
    JSON,
    Boolean,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.session import Base


def new_id() -> str:
    return str(uuid4())


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class User(Base):
    __tablename__ = "users"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True, nullable=False)
    display_name: Mapped[str] = mapped_column(String(100), nullable=False)
    password_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    cloud_ai_consent: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    cloud_consent_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)

    devices: Mapped[list["Device"]] = relationship(back_populates="user", cascade="all, delete-orphan")


class Device(Base):
    __tablename__ = "devices"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    device_name: Mapped[str] = mapped_column(String(120), nullable=False, default="未知设备")
    platform: Mapped[str] = mapped_column(String(32), nullable=False, default="android")
    last_seen_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    continuity_json: Mapped[dict[str, Any] | None] = mapped_column(JSON, nullable=True)

    user: Mapped["User"] = relationship(back_populates="devices")


class SourceAsset(Base):
    __tablename__ = "source_assets"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    asset_type: Mapped[str] = mapped_column(String(24), nullable=False)  # image | link | text | pdf
    original_filename: Mapped[str | None] = mapped_column(String(255), nullable=True)
    mime_type: Mapped[str | None] = mapped_column(String(100), nullable=True)
    sha256: Mapped[str | None] = mapped_column(String(64), index=True, nullable=True)
    remote_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    raw_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    raw_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    ocr_status: Mapped[str] = mapped_column(
        String(32), default="pending_ocr", nullable=False
    )  # pending_ocr | processing | needs_review | ready | failed | needs_screenshot
    ocr_in_progress: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    ocr_attempt_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    error_message: Mapped[str | None] = mapped_column(Text, nullable=True)
    duplicate_of_id: Mapped[str | None] = mapped_column(String(36), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )


class StudyItem(Base):
    """Single source of truth for knowledge cards and questions."""

    __tablename__ = "study_items"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    item_type: Mapped[str] = mapped_column(String(24), nullable=False)  # knowledge_card | question
    source_asset_id: Mapped[str | None] = mapped_column(
        ForeignKey("source_assets.id", ondelete="SET NULL"), index=True, nullable=True
    )
    parent_item_id: Mapped[str | None] = mapped_column(String(36), index=True, nullable=True)
    source_anchor_json: Mapped[dict[str, Any] | None] = mapped_column(JSON, nullable=True)
    source_status: Mapped[str] = mapped_column(
        String(24), default="linked", nullable=False
    )  # linked | source_modified | source_deleted | manual

    title: Mapped[str | None] = mapped_column(String(255), nullable=True)
    stem: Mapped[str] = mapped_column(Text, nullable=False)
    options_json: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    question_type: Mapped[str | None] = mapped_column(String(24), nullable=True)  # single | judge | short_answer

    # Strict separation: AI suggestions NEVER auto-enter confirmed_answer
    confirmed_answer: Mapped[str | None] = mapped_column(Text, nullable=True)
    ai_suggested_answer: Mapped[str | None] = mapped_column(Text, nullable=True)
    explanation: Mapped[str | None] = mapped_column(Text, nullable=True)
    personal_note: Mapped[str | None] = mapped_column(Text, nullable=True)

    uncertain_spans_json: Mapped[list[dict[str, Any]]] = mapped_column(JSON, default=list, nullable=False)
    user_edited_fields_json: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)

    needs_visual: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    spoken_script_override: Mapped[str | None] = mapped_column(Text, nullable=True)
    is_disputed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    dispute_reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    is_favorited: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)

    subject: Mapped[str | None] = mapped_column(String(64), index=True, nullable=True)
    chapter: Mapped[str | None] = mapped_column(String(128), nullable=True)
    tags_json: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)

    review_state: Mapped[str] = mapped_column(
        String(24), default="needs_review", nullable=False
    )  # needs_review | ready

    # content_version increments when spoken text/answer/explanation changes (marks TTS audio stale)
    content_version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    # version increments on every mutation (optimistic locking for sync)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )

    __table_args__ = (
        Index("ix_study_items_user_updated", "user_id", "updated_at"),
    )


class MistakeEntry(Base):
    __tablename__ = "mistake_entries"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    study_item_id: Mapped[str] = mapped_column(
        ForeignKey("study_items.id", ondelete="CASCADE"), nullable=False
    )
    mastery_status: Mapped[str] = mapped_column(
        String(24), default="to_correct", nullable=False
    )  # to_correct | to_consolidate | mastered
    suggested_mastered: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    error_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    mistake_reasons_json: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    independent_correct_dates_json: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    is_archived_from_book: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    last_wrong_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )

    __table_args__ = (
        UniqueConstraint("user_id", "study_item_id", name="uq_mistake_user_item"),
    )


class AttemptRecord(Base):
    __tablename__ = "attempt_records"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    study_item_id: Mapped[str] = mapped_column(
        ForeignKey("study_items.id", ondelete="CASCADE"), index=True, nullable=False
    )
    device_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    item_snapshot_json: Mapped[dict[str, Any]] = mapped_column(JSON, nullable=False)
    user_answer: Mapped[str | None] = mapped_column(Text, nullable=True)
    is_skipped: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    is_correct: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    self_rating: Mapped[str | None] = mapped_column(String(24), nullable=True)
    hint_viewed: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    source_origin: Mapped[str] = mapped_column(String(32), default="mistake_redo", nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)


class ReviewSchedule(Base):
    __tablename__ = "review_schedules"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    study_item_id: Mapped[str] = mapped_column(
        ForeignKey("study_items.id", ondelete="CASCADE"), nullable=False
    )
    due_date: Mapped[date] = mapped_column(Date, index=True, nullable=False)
    reason: Mapped[str] = mapped_column(
        String(32), default="tomorrow_practice", nullable=False
    )  # tomorrow_practice | to_correct | spaced_review
    postponed_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )

    __table_args__ = (
        UniqueConstraint("user_id", "study_item_id", name="uq_review_schedule_user_item"),
    )


class Playlist(Base):
    __tablename__ = "playlists"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    default_mode: Mapped[str] = mapped_column(
        String(24), default="pause_qa", nullable=False
    )  # verbatim | pause_qa | question_only
    default_pause_sec: Mapped[int] = mapped_column(Integer, default=8, nullable=False)
    include_explanation: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    last_played_item_id: Mapped[str | None] = mapped_column(String(36), nullable=True)
    last_position_ms: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )


class PlaylistItem(Base):
    __tablename__ = "playlist_items"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    playlist_id: Mapped[str] = mapped_column(
        ForeignKey("playlists.id", ondelete="CASCADE"), index=True, nullable=False
    )
    study_item_id: Mapped[str] = mapped_column(
        ForeignKey("study_items.id", ondelete="CASCADE"), nullable=False
    )
    sort_order: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    mode_override: Mapped[str | None] = mapped_column(String(24), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)

    __table_args__ = (
        UniqueConstraint("playlist_id", "study_item_id", name="uq_playlist_item"),
    )


class TtsAudioAsset(Base):
    __tablename__ = "tts_audio_assets"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    study_item_id: Mapped[str] = mapped_column(
        ForeignKey("study_items.id", ondelete="CASCADE"), index=True, nullable=False
    )
    segment_type: Mapped[str] = mapped_column(
        String(24), nullable=False
    )  # title_body | question_stem | answer | explanation
    content_version: Mapped[int] = mapped_column(Integer, nullable=False)
    remote_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    duration_ms: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    status: Mapped[str] = mapped_column(String(24), default="ready", nullable=False)  # ready | failed
    error_message: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)

    __table_args__ = (
        UniqueConstraint("study_item_id", "segment_type", name="uq_tts_item_segment"),
    )


class Textbook(Base):
    __tablename__ = "textbooks"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    title: Mapped[str] = mapped_column(String(255), nullable=False)
    subject: Mapped[str | None] = mapped_column(String(64), nullable=True)
    file_key: Mapped[str] = mapped_column(String(512), nullable=False)
    cover_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    page_layout_index_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    page_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    has_scanned_pages: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    parse_status: Mapped[str] = mapped_column(
        String(24), default="pending", nullable=False
    )  # pending | parsing | ready | failed
    error_message: Mapped[str | None] = mapped_column(Text, nullable=True)
    toc_json: Mapped[list[dict[str, Any]]] = mapped_column(JSON, default=list, nullable=False)
    bookmarks_json: Mapped[list[int]] = mapped_column(JSON, default=list, nullable=False)
    last_page_index: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )


class PdfAnnotation(Base):
    __tablename__ = "pdf_annotations"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    textbook_id: Mapped[str] = mapped_column(
        ForeignKey("textbooks.id", ondelete="CASCADE"), index=True, nullable=False
    )
    page_index: Mapped[int] = mapped_column(Integer, index=True, nullable=False)
    kind: Mapped[str] = mapped_column(
        String(24), nullable=False
    )  # highlight | lasso | freehand_note
    color_hex: Mapped[str] = mapped_column(String(16), default="#F59E0B", nullable=False)
    norm_rects_json: Mapped[list[list[float]]] = mapped_column(JSON, default=list, nullable=False)
    ink_strokes_json: Mapped[list[list[list[float]]]] = mapped_column(JSON, default=list, nullable=False)
    extracted_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    matched_block_ids_json: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    excluded_block_ids_json: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    note_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    chapter_label: Mapped[str | None] = mapped_column(String(128), nullable=True)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )


class SyncChangelog(Base):
    __tablename__ = "sync_changelog"

    seq: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    entity_type: Mapped[str] = mapped_column(String(40), nullable=False)
    entity_id: Mapped[str] = mapped_column(String(64), nullable=False)
    operation: Mapped[str] = mapped_column(String(24), nullable=False)  # upsert | delete
    payload_json: Mapped[dict[str, Any]] = mapped_column(JSON, nullable=False)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    client_mutation_id: Mapped[str | None] = mapped_column(String(64), nullable=True, index=True)
    origin_device_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)


class SyncConflict(Base):
    __tablename__ = "sync_conflicts"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    entity_type: Mapped[str] = mapped_column(String(40), nullable=False)
    entity_id: Mapped[str] = mapped_column(String(64), nullable=False)
    conflict_kind: Mapped[str] = mapped_column(
        String(32), default="concurrent_edit", nullable=False
    )  # concurrent_edit | delete_vs_edit
    local_payload_json: Mapped[dict[str, Any]] = mapped_column(JSON, nullable=False)
    server_payload_json: Mapped[dict[str, Any]] = mapped_column(JSON, nullable=False)
    base_version: Mapped[int] = mapped_column(Integer, nullable=False)
    server_version: Mapped[int] = mapped_column(Integer, nullable=False)
    resolution_status: Mapped[str] = mapped_column(
        String(24), default="pending", nullable=False
    )  # pending | resolved
    resolved_choice: Mapped[str | None] = mapped_column(String(24), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class TelemetryEvent(Base):
    """Privacy-safe structured metrics ONLY (zero raw question/note/book text)."""

    __tablename__ = "telemetry_events"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    event_name: Mapped[str] = mapped_column(String(64), index=True, nullable=False)
    item_id_hash: Mapped[str | None] = mapped_column(String(64), nullable=True)
    device_platform: Mapped[str | None] = mapped_column(String(32), nullable=True)
    duration_ms: Mapped[int | None] = mapped_column(Integer, nullable=True)
    is_correct: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    hint_viewed: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    continuity_success: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    edited_field_count: Mapped[int | None] = mapped_column(Integer, nullable=True)
    skip_reason: Mapped[str | None] = mapped_column(String(64), nullable=True)
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)


class QuestionBank(Base):
    """User-uploaded external question bank (JSON/ZIP/CSV/MD/PDF) for zero-token topic matching."""

    __tablename__ = "question_banks"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    name: Mapped[str] = mapped_column(String(255), nullable=False)
    subject: Mapped[str | None] = mapped_column(String(64), nullable=True)
    source_format: Mapped[str] = mapped_column(String(24), default="json", nullable=False)
    question_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )


class BankQuestion(Base):
    """Individual structured question stored inside a user's QuestionBank."""

    __tablename__ = "bank_questions"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    bank_id: Mapped[str] = mapped_column(
        ForeignKey("question_banks.id", ondelete="CASCADE"), index=True, nullable=False
    )
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    external_id: Mapped[str | None] = mapped_column(String(128), nullable=True)
    chapter: Mapped[str | None] = mapped_column(String(128), nullable=True)
    question_type: Mapped[str] = mapped_column(
        String(24), default="single", nullable=False
    )  # single | multi | judge | short_answer
    stem: Mapped[str] = mapped_column(Text, nullable=False)
    options_json: Mapped[list[str]] = mapped_column(JSON, default=list, nullable=False)
    answer: Mapped[str] = mapped_column(Text, nullable=False)
    explanation: Mapped[str | None] = mapped_column(Text, nullable=True)
    source_label: Mapped[str | None] = mapped_column(String(255), nullable=True)
    tag: Mapped[str | None] = mapped_column(String(128), nullable=True)
    search_text: Mapped[str] = mapped_column(Text, default="", nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)

    __table_args__ = (
        Index("ix_bank_questions_user_type", "user_id", "question_type"),
    )


class VoicePreference(Base):
    """Per-user active TTS voice selection and optional local DashScope API key override."""

    __tablename__ = "voice_preferences"

    user_id: Mapped[str] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    active_voice_id: Mapped[str] = mapped_column(
        String(128), default="longxiaochun_v2", nullable=False
    )
    dashscope_api_key_override: Mapped[str | None] = mapped_column(Text, nullable=True)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )


class VoiceProfile(Base):
    """User-cloned custom voices created via Alibaba Cloud DashScope CosyVoice v2."""

    __tablename__ = "voice_profiles"

    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=new_id)
    user_id: Mapped[str] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    provider: Mapped[str] = mapped_column(String(32), default="dashscope", nullable=False)
    model: Mapped[str] = mapped_column(String(64), default="cosyvoice-v2", nullable=False)
    provider_voice_id: Mapped[str] = mapped_column(String(160), nullable=False)
    ref_audio_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    sample_audio_key: Mapped[str | None] = mapped_column(String(512), nullable=True)
    status: Mapped[str] = mapped_column(String(24), default="ready", nullable=False)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False
    )
