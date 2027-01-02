import base64
from datetime import datetime, timezone
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings, get_settings
from app.db.models import MistakeEntry, StudyItem, User
from app.providers.factory import get_ocr_provider, resolve_user_api_key
from app.providers.openai_compat import (
    OpenAICompatVisionProvider,
    _parse_json_loose,
    normalize_latex_text,
)

VALID_VERDICTS = ("correct", "partial", "wrong")
VALID_STEP_STATUSES = ("ok", "error", "hint")


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _normalize_grading_payload(raw_data: dict[str, Any]) -> dict[str, Any]:
    """Sanitize and normalize VLM JSON output into the strict grading contract."""
    raw_steps = raw_data.get("steps")
    steps: list[dict[str, Any]] = []
    if isinstance(raw_steps, list):
        for idx, row in enumerate(raw_steps, start=1):
            if not isinstance(row, dict):
                continue
            try:
                step_no = int(row.get("step_no") or idx)
            except (TypeError, ValueError):
                step_no = idx
            expression = normalize_latex_text(str(row.get("expression") or "").strip())
            status = str(row.get("status") or "ok").strip().lower()
            if status not in VALID_STEP_STATUSES:
                status = "ok"
            comment = normalize_latex_text(str(row.get("comment") or "").strip())
            if not expression and not comment:
                continue
            steps.append(
                {
                    "step_no": step_no,
                    "expression": expression or f"第 {step_no} 步",
                    "status": status,
                    "comment": comment or ("步骤推导正确。" if status == "ok" else "请核对该步骤推导。"),
                }
            )

    raw_verdict = str(raw_data.get("verdict") or "").strip().lower()
    raw_is_correct = raw_data.get("is_correct")
    if raw_verdict not in VALID_VERDICTS:
        if raw_is_correct is True:
            verdict = "correct"
        elif any(s["status"] == "ok" for s in steps) and any(s["status"] == "error" for s in steps):
            verdict = "partial"
        else:
            verdict = "wrong"
    else:
        verdict = raw_verdict

    is_correct = verdict == "correct"

    default_score = 100 if verdict == "correct" else (60 if verdict == "partial" else 25)
    try:
        score_percent = int(round(float(raw_data.get("score_percent", default_score))))
    except (TypeError, ValueError):
        score_percent = default_score
    score_percent = max(0, min(100, score_percent))
    if is_correct and score_percent < 100:
        score_percent = 100

    first_error_step: int | None = None
    first_error_summary: str | None = None
    mistake_reason_tag: str | None = None
    corrected_solution: str | None = None

    if not is_correct:
        raw_first = raw_data.get("first_error_step")
        if raw_first is not None:
            try:
                parsed_first = int(raw_first)
                if parsed_first >= 1:
                    first_error_step = parsed_first
            except (TypeError, ValueError):
                first_error_step = None
        if first_error_step is None:
            for s in steps:
                if s["status"] == "error":
                    first_error_step = s["step_no"]
                    break

        fes = normalize_latex_text(str(raw_data.get("first_error_summary") or "").strip())
        if not fes and first_error_step is not None:
            for s in steps:
                if s["step_no"] == first_error_step:
                    fes = s["comment"]
                    break
        first_error_summary = fes or None

        tag_raw = str(raw_data.get("mistake_reason_tag") or "").strip().lstrip("#").strip()
        mistake_reason_tag = tag_raw[:32] if tag_raw else None

        corr_raw = normalize_latex_text(str(raw_data.get("corrected_solution") or "").strip())
        corrected_solution = corr_raw or None

    summary = normalize_latex_text(str(raw_data.get("summary") or "").strip())
    if not summary:
        if is_correct:
            summary = "演算步骤清晰完整，推导与最终结果均正确。"
        elif first_error_step is not None:
            summary = f"解题前半段思路合理，但在第 {first_error_step} 步出现偏差，请对照订正步骤复查。"
        else:
            summary = "演算过程存在关键错误，建议参考下方订正步骤重新推导。"

    return {
        "is_correct": is_correct,
        "verdict": verdict,
        "score_percent": score_percent,
        "first_error_step": first_error_step,
        "first_error_summary": first_error_summary,
        "steps": steps,
        "mistake_reason_tag": mistake_reason_tag,
        "summary": summary,
        "corrected_solution": corrected_solution,
        "recorded_to_mistake": False,
    }


def _mock_grade_scratchpad(
    *,
    image_bytes: bytes,
    filename: str | None = None,
    stem: str | None = None,
    confirmed_answer: str | None = None,
    explanation: str | None = None,
) -> dict[str, Any]:
    """Deterministic realistic step-by-step grading for offline/pytest mode."""
    fname = (filename or "").lower()
    ans_hint = (confirmed_answer or "").strip()

    if "correct" in fname or "perfect" in fname or b"CORRECT" in image_bytes:
        final_expr = (
            f"$\\text{{最终结果：}}{ans_hint}$"
            if ans_hint and "$" not in ans_hint
            else (ans_hint or r"$\text{最终结果：}-\frac{2}{3}$")
        )
        return _normalize_grading_payload(
            {
                "is_correct": True,
                "verdict": "correct",
                "score_percent": 100,
                "first_error_step": None,
                "first_error_summary": None,
                "steps": [
                    {
                        "step_no": 1,
                        "expression": r"$\int_0^1 (x^2 - 2x)\,dx = \left[\frac{x^3}{3} - x^2\right]_0^1$",
                        "status": "ok",
                        "comment": "原函数计算准确，公式使用规范。",
                    },
                    {
                        "step_no": 2,
                        "expression": r"$= \left(\frac{1}{3} - 1\right) - 0 = -\frac{2}{3}$",
                        "status": "ok",
                        "comment": "牛顿-莱布尼茨公式上下限代入与符号运算完全正确。",
                    },
                    {
                        "step_no": 3,
                        "expression": final_expr,
                        "status": "ok",
                        "comment": "最终结论与参考答案一致，书写条理清晰。",
                    },
                ],
                "mistake_reason_tag": None,
                "summary": "全部演算步骤推导严谨、计算准确，答案完全正确！",
                "corrected_solution": None,
            }
        )

    if "wrong" in fname or b"WRONG" in image_bytes:
        corr = (
            f"正确解法参考：\n1. 先核对题干条件与核心公式，避免漏掉负号或系数。\n2. 正确结论：{ans_hint}"
            if ans_hint
            else "正确解法参考：\n1. $\\int_0^1 (x^2 - 2x)\\,dx = \\left[\\frac{x^3}{3} - x^2\\right]_0^1$。\n2. 代入上下限得 $\\frac{1}{3} - 1 = -\\frac{2}{3}$。"
        )
        return _normalize_grading_payload(
            {
                "is_correct": False,
                "verdict": "wrong",
                "score_percent": 25,
                "first_error_step": 1,
                "first_error_summary": "第 1 步套用基础公式有误，幂函数积分指数与分母未同步加 1。",
                "steps": [
                    {
                        "step_no": 1,
                        "expression": r"$\int_0^1 x^2\,dx = \left[\frac{x^2}{2}\right]_0^1$",
                        "status": "error",
                        "comment": r"幂函数积分公式应为 $\int x^n\,dx = \frac{x^{n+1}}{n+1} + C$，此处误把 $x^2$ 积成了 $\frac{x^2}{2}$。",
                    },
                    {
                        "step_no": 2,
                        "expression": r"$\text{应修正为 }\left[\frac{x^3}{3}\right]_0^1 = \frac{1}{3}$",
                        "status": "hint",
                        "comment": "建议重新复习基本初等函数积分表后再完成后续代入。",
                    },
                ],
                "mistake_reason_tag": "公式记忆偏差",
                "summary": "第 1 步基本积分公式使用错误，导致后续结果整体偏离。",
                "corrected_solution": corr,
            }
        )

    # Default deterministic realistic partial-credit grading
    stem_ctx = f"（题干核对：{stem[:28]}…）" if stem and len(stem) > 28 else ""
    corr_tail = f"\n3. 与参考答案一致：{ans_hint}" if ans_hint else ""
    expl_tail = f"\n提示：{explanation.strip()[:120]}" if explanation and explanation.strip() else ""
    return _normalize_grading_payload(
        {
            "is_correct": False,
            "verdict": "partial",
            "score_percent": 60,
            "first_error_step": 2,
            "first_error_summary": "第 2 步代入上限计算时出现移项/符号错误，将 $-x^2$ 误写为 $+1$。",
            "steps": [
                {
                    "step_no": 1,
                    "expression": r"$\int_0^1 (x^2 - 2x)\,dx = \left[\frac{x^3}{3} - x^2\right]_0^1$",
                    "status": "ok",
                    "comment": f"原函数求解与定积分拆解步骤完全正确{stem_ctx}。",
                },
                {
                    "step_no": 2,
                    "expression": r"$= \frac{1}{3} + 1 = \frac{4}{3}$",
                    "status": "error",
                    "comment": r"此处符号出错：代入 $x=1$ 时应为 $\frac{1}{3} - 1$，误将减号写成了加号。",
                },
                {
                    "step_no": 3,
                    "expression": r"$\text{订正后：}\frac{1}{3} - 1 = -\frac{2}{3}$",
                    "status": "hint",
                    "comment": "修正第 2 步正负号即可得到正确结果，注意检查每步符号延续性。",
                },
            ],
            "mistake_reason_tag": "计算符号错误",
            "summary": "整体解题思路与第 1 步推导正确，但在第 2 步代入化简时发生符号失误，属于典型的计算粗心丢分。",
            "corrected_solution": (
                "从第 2 步起正确推导：\n"
                "1. 代入上下限：$F(1) - F(0) = \\left(\\frac{1^3}{3} - 1^2\\right) - (0 - 0)$。\n"
                f"2. 合并化简：$\\frac{{1}}{{3}} - 1 = -\\frac{{2}}{{3}}$。{corr_tail}{expl_tail}"
            ),
        }
    )


async def _live_grade_scratchpad(
    provider: OpenAICompatVisionProvider,
    *,
    image_bytes: bytes,
    mime_type: str,
    stem: str | None = None,
    confirmed_answer: str | None = None,
    explanation: str | None = None,
) -> dict[str, Any]:
    """Call OpenAICompatVisionProvider (Qwen3.6-Plus) to grade handwritten scratchpad steps."""
    b64 = base64.b64encode(image_bytes).decode("ascii")

    context_lines: list[str] = []
    if stem and stem.strip():
        context_lines.append(f"【原题题干】\n{stem.strip()}")
    if confirmed_answer and confirmed_answer.strip():
        context_lines.append(f"【参考答案】\n{confirmed_answer.strip()}")
    if explanation and explanation.strip():
        context_lines.append(f"【参考解析】\n{explanation.strip()}")
    context_block = "\n\n".join(context_lines) if context_lines else "（用户未提供原题文字，请直接根据草稿纸手写演算过程本身进行逐步检查与批改。）"

    prompt = (
        "你是严谨的考研/理工科数学与专业课手写草稿批改导师。请仔细查看用户上传的草稿纸手写演算图片，逐行识别用户的手写推导步骤并精准定位最早出错的那一步。\n\n"
        f"{context_block}\n\n"
        "批改要求：\n"
        "1. 按草稿从上到下、从左到右的推导顺序，将用户手写的每一步还原为清晰的 LaTeX 公式（行内用 $...$，独立公式用 $$...$$）。注意 JSON 字符串内反斜杠必须正确转义（如 \\\\frac、\\\\int、\\\\begin、\\\\end、\\\\left、\\\\right）。\n"
        "2. 逐一步骤判断正误：status 取值为 \"ok\"（该步正确）、\"error\"（该步出现数学/逻辑/符号/抄写错误）、\"hint\"（补充提示或跳步建议）。\n"
        "3. 如果有错误，必须精准定位首次出错的步骤编号 first_error_step（从 1 开始的整数），并在 first_error_summary 中一针见血地说明错因；同时给出 4~10 字的中文错因标签 mistake_reason_tag（如 \"计算符号错误\"、\"移项变号失误\"、\"公式记忆偏差\"、\"等价无穷小误用\"、\"审题漏条件\"）。\n"
        "4. 如果全部正确，verdict=\"correct\"，is_correct=true，score_percent=100，first_error_step=null，first_error_summary=null，mistake_reason_tag=null，corrected_solution=null。\n"
        "5. 如果部分步骤正确但后续出错，verdict=\"partial\"，is_correct=false，score_percent 按完成度给 30~85 分；如果一开始思路或公式就错了，verdict=\"wrong\"，is_correct=false，score_percent 给 0~35 分。出错时务必提供简洁清晰的 corrected_solution（从出错步起的正确 LaTeX 推导）。\n"
        "6. 请严格只输出一个 JSON 对象，字段如下：\n"
        "{\n"
        '  "is_correct": boolean,\n'
        '  "verdict": "correct" | "partial" | "wrong",\n'
        '  "score_percent": integer (0~100),\n'
        '  "first_error_step": integer | null,\n'
        '  "first_error_summary": string | null,\n'
        '  "steps": [{"step_no": integer, "expression": string, "status": "ok" | "error" | "hint", "comment": string}],\n'
        '  "mistake_reason_tag": string | null,\n'
        '  "summary": string,\n'
        '  "corrected_solution": string | null\n'
        "}"
    )

    messages: list[dict[str, Any]] = [
        {
            "role": "user",
            "content": [
                {"type": "text", "text": prompt},
                {
                    "type": "image_url",
                    "image_url": {"url": f"data:{mime_type};base64,{b64}"},
                },
            ],
        }
    ]

    extra_kwargs: dict[str, Any] = {}
    if "dashscope" in (provider.base_url or "").lower() and (
        provider.model.startswith("qwen3") or provider.model.startswith("qwen-3")
    ):
        extra_kwargs["extra_body"] = {"enable_thinking": False}

    try:
        resp = await provider.client.chat.completions.create(
            model=provider.model,
            response_format={"type": "json_object"},
            messages=messages,
            **extra_kwargs,
        )
    except Exception:
        try:
            resp = await provider.client.chat.completions.create(
                model=provider.model,
                messages=messages,
                **extra_kwargs,
            )
        except Exception:
            resp = await provider.client.chat.completions.create(
                model=provider.model,
                messages=messages,
            )

    raw_text = resp.choices[0].message.content or "{}"
    parsed = _parse_json_loose(raw_text)
    return _normalize_grading_payload(parsed)


async def grade_scratchpad_image(
    db: AsyncSession,
    user: User,
    *,
    image_bytes: bytes,
    mime_type: str = "image/png",
    filename: str | None = None,
    study_item_id: str | None = None,
    stem: str | None = None,
    confirmed_answer: str | None = None,
    explanation: str | None = None,
    auto_record_reason: bool = True,
    settings: Settings | None = None,
) -> dict[str, Any]:
    """Grade handwritten scratchpad calculation image step-by-step and optionally log mistake reason."""
    cfg = settings or get_settings()

    effective_stem = (stem or "").strip() or None
    effective_answer = (confirmed_answer or "").strip() or None
    effective_explanation = (explanation or "").strip() or None

    cleaned_item_id = (study_item_id or "").strip() or None
    if cleaned_item_id and (not effective_stem or not effective_answer or not effective_explanation):
        item_res = await db.execute(
            select(StudyItem).where(
                StudyItem.id == cleaned_item_id,
                StudyItem.user_id == user.id,
                StudyItem.deleted_at.is_(None),
            )
        )
        item = item_res.scalar_one_or_none()
        if item is not None:
            effective_stem = effective_stem or item.stem
            effective_answer = effective_answer or item.confirmed_answer or item.ai_suggested_answer
            effective_explanation = effective_explanation or item.explanation

    user_key = await resolve_user_api_key(db, user, cfg)
    ocr_provider = get_ocr_provider(cfg, api_key=user_key, require_live_key=True)
    live_provider: OpenAICompatVisionProvider | None = None
    if isinstance(ocr_provider, OpenAICompatVisionProvider):
        live_provider = ocr_provider
    elif cfg.provider_mode == "live" and user_key:
        live_provider = OpenAICompatVisionProvider(
            cfg.model_copy(update={"vlm_api_key": user_key, "dashscope_api_key": user_key})
        )

    if live_provider is not None:
        result = await _live_grade_scratchpad(
            live_provider,
            image_bytes=image_bytes,
            mime_type=mime_type,
            stem=effective_stem,
            confirmed_answer=effective_answer,
            explanation=effective_explanation,
        )
    else:
        result = _mock_grade_scratchpad(
            image_bytes=image_bytes,
            filename=filename,
            stem=effective_stem,
            confirmed_answer=effective_answer,
            explanation=effective_explanation,
        )

    recorded_to_mistake = False
    reason_tag = result.get("mistake_reason_tag")
    if (
        cleaned_item_id
        and result.get("verdict") != "correct"
        and auto_record_reason
        and reason_tag
    ):
        m_res = await db.execute(
            select(MistakeEntry).where(
                MistakeEntry.user_id == user.id,
                MistakeEntry.study_item_id == cleaned_item_id,
            )
        )
        entry = m_res.scalar_one_or_none()
        if entry is not None:
            existing = list(entry.mistake_reasons_json or [])
            if reason_tag not in existing:
                entry.mistake_reasons_json = existing + [reason_tag]
                entry.version += 1
                entry.updated_at = _utcnow()
                await db.commit()
            recorded_to_mistake = True

    result["recorded_to_mistake"] = recorded_to_mistake
    return result
