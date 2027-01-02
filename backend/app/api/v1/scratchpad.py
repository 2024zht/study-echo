from typing import Literal

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services.scratchpad_grading_service import grade_scratchpad_image

router = APIRouter(prefix="/scratchpad", tags=["scratchpad"])

_ALLOWED_IMAGE_MIMES = {
    "image/png",
    "image/jpeg",
    "image/jpg",
    "image/webp",
}
_MAX_IMAGE_BYTES = 20 * 1024 * 1024


class ScratchpadGradeStepOut(BaseModel):
    step_no: int
    expression: str
    status: Literal["ok", "error", "hint"]
    comment: str


class ScratchpadGradeOut(BaseModel):
    is_correct: bool
    verdict: Literal["correct", "partial", "wrong"]
    score_percent: int
    first_error_step: int | None = None
    first_error_summary: str | None = None
    steps: list[ScratchpadGradeStepOut] = Field(default_factory=list)
    mistake_reason_tag: str | None = None
    summary: str
    corrected_solution: str | None = None
    recorded_to_mistake: bool = False


def _detect_image_mime(content_type: str | None, data: bytes, filename: str | None) -> str:
    ct = (content_type or "").split(";", 1)[0].strip().lower()
    if ct in _ALLOWED_IMAGE_MIMES:
        return "image/jpeg" if ct == "image/jpg" else ct
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    fname = (filename or "").lower()
    if ct in ("", "application/octet-stream"):
        if fname.endswith(".png"):
            return "image/png"
        if fname.endswith((".jpg", ".jpeg")):
            return "image/jpeg"
    raise HTTPException(
        status_code=400,
        detail="仅支持 PNG 或 JPEG 格式的草稿图片",
    )


@router.post("/grade", response_model=ScratchpadGradeOut)
async def grade_scratchpad(
    image: UploadFile = File(...),
    study_item_id: str | None = Form(default=None),
    stem: str | None = Form(default=None),
    confirmed_answer: str | None = Form(default=None),
    explanation: str | None = Form(default=None),
    auto_record_reason: bool = Form(default=True),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    data = await image.read()
    if not data:
        raise HTTPException(status_code=400, detail="上传的草稿图片为空")
    if len(data) > _MAX_IMAGE_BYTES:
        raise HTTPException(status_code=400, detail="草稿图片过大（上限 20MB）")

    mime_type = _detect_image_mime(image.content_type, data, image.filename)

    return await grade_scratchpad_image(
        db=db,
        user=user,
        image_bytes=data,
        mime_type=mime_type,
        filename=image.filename,
        study_item_id=study_item_id,
        stem=stem,
        confirmed_answer=confirmed_answer,
        explanation=explanation,
        auto_record_reason=auto_record_reason,
    )
