from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.services.question_bank_service import (
    delete_user_bank,
    import_question_bank_from_rows,
    list_user_banks,
    match_bank_questions_for_excerpts,
    parse_uploaded_bank_bytes,
)

router = APIRouter(prefix="/question-banks", tags=["question-banks"])


class MatchBankIn(BaseModel):
    query_text: str = Field(min_length=2)
    question_types: list[str] = Field(default_factory=lambda: ["single", "multi", "judge", "short_answer"])
    requested_count: int = Field(default=5, ge=1, le=30)
    bank_ids: list[str] | None = None


@router.get("")
async def get_question_banks(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await list_user_banks(db, user)


@router.post("/import", status_code=201)
async def import_question_bank(
    file: UploadFile = File(...),
    name: str | None = Form(None),
    subject: str | None = Form(None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="上传的题库文件为空")
    filename = file.filename or "question_bank.json"
    fmt, rows = parse_uploaded_bank_bytes(filename, data)
    clean_name = name or filename.rsplit(".", 1)[0]
    return await import_question_bank_from_rows(
        db=db,
        user=user,
        name=clean_name,
        rows=rows,
        source_format=fmt,
        subject=subject,
    )


@router.post("/match")
async def match_bank(
    payload: MatchBankIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    hits = await match_bank_questions_for_excerpts(
        db=db,
        user=user,
        excerpts=[{"annotation_id": "query", "page_index": 0, "text": payload.query_text}],
        question_types=payload.question_types,
        requested_count=payload.requested_count,
        bank_ids=payload.bank_ids,
    )
    return {
        "matches": [
            {
                "id": h["bank_question"].id,
                "bank_name": h["bank_name"],
                "chapter": h["bank_question"].chapter,
                "question_type": h["bank_question"].question_type,
                "stem": h["bank_question"].stem,
                "options": h["bank_question"].options_json or [],
                "answer": h["bank_question"].answer,
                "explanation": h["bank_question"].explanation,
                "source_label": h["bank_question"].source_label,
                "tag": h["bank_question"].tag,
                "match_score": h["match_score"],
                "matched_keywords": h["matched_keywords"],
            }
            for h in hits
        ]
    }


@router.delete("/{bank_id}")
async def remove_question_bank(
    bank_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await delete_user_bank(db, user, bank_id)
