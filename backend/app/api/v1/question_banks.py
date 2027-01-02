from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import get_current_user
from app.db.models import User
from app.db.session import get_db
from app.providers.factory import get_ocr_provider, resolve_user_api_key
from app.services.question_bank_service import (
    delete_user_bank,
    export_bank_payload,
    import_question_bank_from_rows,
    list_bank_questions,
    list_user_banks,
    match_bank_questions_for_excerpts,
    parse_uploaded_bank_bytes_async,
    submit_bank_question_answer,
)

router = APIRouter(prefix="/question-banks", tags=["question-banks"])


class MatchBankIn(BaseModel):
    query_text: str = Field(min_length=2)
    question_types: list[str] = Field(default_factory=lambda: ["single", "multi", "judge", "short_answer"])
    requested_count: int = Field(default=5, ge=1, le=30)
    bank_ids: list[str] | None = None


class SubmitBankAnswerIn(BaseModel):
    user_answer: str | None = None
    self_rating: str | None = None
    add_to_mistakes_if_wrong: bool = True
    force_add_to_mistakes: bool = False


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
    parse_mode: str = Form("auto"),
    page_start: int | None = Form(None),
    page_end: int | None = Form(None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="上传的题库文件为空")
    filename = file.filename or "question_bank.json"
    user_key = await resolve_user_api_key(db, user)
    vision_provider = get_ocr_provider(
        api_key=user_key,
        require_live_key=(parse_mode.strip().lower() == "ai"),
    )
    fmt, rows, parse_meta = await parse_uploaded_bank_bytes_async(
        filename=filename,
        data=data,
        parse_mode=parse_mode,
        page_start=page_start,
        page_end=page_end,
        vision_provider=vision_provider,
    )
    clean_name = name or filename.rsplit(".", 1)[0]
    res = await import_question_bank_from_rows(
        db=db,
        user=user,
        name=clean_name,
        rows=rows,
        source_format=fmt,
        subject=subject,
    )
    res["parse_meta"] = parse_meta
    return res


@router.get("/{bank_id}/questions")
async def get_bank_questions(
    bank_id: str,
    question_type: str | None = Query(None),
    chapter: str | None = Query(None),
    keyword: str | None = Query(None),
    shuffle: bool = Query(False),
    limit: int | None = Query(None, ge=1, le=500),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await list_bank_questions(
        db=db,
        user=user,
        bank_id=bank_id,
        question_type=question_type,
        chapter=chapter,
        keyword=keyword,
        shuffle=shuffle,
        limit=limit,
    )


@router.get("/{bank_id}/export")
async def export_question_bank(
    bank_id: str,
    fmt: str = Query("markdown"),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await export_bank_payload(db=db, user=user, bank_id=bank_id, fmt=fmt)


@router.post("/{bank_id}/questions/{question_id}/submit")
async def submit_bank_answer(
    bank_id: str,
    question_id: str,
    payload: SubmitBankAnswerIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await submit_bank_question_answer(
        db=db,
        user=user,
        bank_id=bank_id,
        question_id=question_id,
        user_answer=payload.user_answer,
        self_rating=payload.self_rating,
        add_to_mistakes_if_wrong=payload.add_to_mistakes_if_wrong,
        force_add_to_mistakes=payload.force_add_to_mistakes,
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
