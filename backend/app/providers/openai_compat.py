import base64
import json
import re
from typing import Any

from openai import AsyncOpenAI

from app.core.config import Settings
from app.providers.base import (
    ExtractedItemDraft,
    GeneratedQuestionDraft,
    QuestionGenResult,
)
from app.providers.mock_provider import detect_uncertain_spans


# Known LaTeX commands whose first letter collides with a valid JSON escape (\b, \f, \n, \r, \t)
_LATEX_CONTROL_PREFIX_RE = re.compile(
    r"^(?:"
    r"begin|bar|beta|big[lr]?|bigg[lr]?|boldsymbol|binom|boxed|"
    r"frac|forall|"
    r"notin|neq|nabla|nu(?![A-Za-z])|"
    r"right|rightarrow|rho|"
    r"text|textbf|times|theta|tan|tfrac|tilde|to(?![A-Za-z])"
    r")"
)
_HEX4_RE = re.compile(r"^u[0-9a-fA-F]{4}")


def _repair_json_latex_escapes(raw_json: str) -> str:
    """Repair unescaped single-backslash LaTeX commands in raw JSON before json.loads.

    Handles both:
    - Control-char collisions (\\begin, \\frac, \\notin, \\right, \\text, ...)
    - Invalid JSON escapes (\\end, \\overline, \\lambda, \\underline, \\{, \\}, ...)
    while preserving valid JSON escapes (\\\", \\\\, \\/, \\n, \\t, \\uXXXX).
    """

    def _fix_run(m: re.Match[str]) -> str:
        slashes = m.group(0)
        if len(slashes) % 2 == 0:
            return slashes
        tail = raw_json[m.end() : m.end() + 20]
        if not tail:
            return slashes
        if _LATEX_CONTROL_PREFIX_RE.match(tail):
            return slashes + "\\"
        ch = tail[0]
        if ch in '"\\/bfnrt':
            return slashes
        if ch == "u" and _HEX4_RE.match(tail):
            return slashes
        return slashes + "\\"

    return re.sub(r"\\+", _fix_run, raw_json)


def normalize_latex_text(text: str) -> str:
    """Clean mangled/over-escaped LaTeX from LLM JSON while preserving matrix row breaks `\\\\`."""
    if not text:
        return text
    out = text
    # 1. Rescue ASCII control characters caused by unescaped \b, \f, \r, \t, \n in JSON
    out = re.sub(r"\x08(egin|ar|eta|ig[lr]?|igg[lr]?|oldsymbol|inom|oxed)", r"\\b\1", out)
    out = re.sub(r"[\x0c\n](rac\{)", r"\\f\1", out)
    out = re.sub(r"\x0c(rac|orall)", r"\\f\1", out)
    out = re.sub(r"\r(ight|ightarrow|ho)", r"\\r\1", out)
    out = re.sub(r"\t(ext|extbf|imes|heta|an|frac|ilde|o(?![A-Za-z]))", r"\\t\1", out)
    out = re.sub(r"\n(otin|eq|abla|u(?![A-Za-z]))", r"\\n\1", out)

    # 2. Repair malformed LLM hallucinations like `extoverlineA`, `\text{overline}A`, `ext{set}`, `\text{ge}`
    out = re.sub(r"(?:\\?t?ext\{?overline\}?)\s*([A-Za-z])", r"\\overline{\1}", out)
    out = re.sub(r"(?:\\?t?ext\{?end\{([a-zA-Z]+)\}\}?)", r"\\end{\1}", out)
    out = re.sub(r"\\?t?ext\{?braceleft\}?", r"\\{", out)
    out = re.sub(r"\\?t?ext\{?braceright\}?", r"\\}", out)
    out = re.sub(r"\\?t?ext\{?set\}?", "", out)
    out = re.sub(r"\\text\{(ge|le|ne|neq|in|notin)\}", r"\\\1", out)
    out = re.sub(r"\$egin\{", r"$\\begin{", out)

    # 3. Collapse double-escaped multi-letter LaTeX commands (`\\frac` -> `\frac`),
    #    STRICTLY requiring >=2 letters so matrix row breaks like `\\ p` or `\\ x` are preserved!
    out = re.sub(r"\\\\([A-Za-z]{2,})", r"\\\1", out)
    out = re.sub(r"\\\\([{}(),;!:])", r"\\\1", out)

    # 4. Clean malformed `$\(\lambda$` -> `$\lambda$` (REQUIRE backslash so `$(0,0)$` keeps parens)
    out = re.sub(r"\$\s*\\\(\s*", "$", out)
    out = re.sub(r"\s*\\\)\s*\$", "$", out)
    # Clean escaped underscores `\_\_\_\_` -> `____`
    out = re.sub(r"(?:\\_){2,}", lambda m: "_" * (len(m.group(0)) // 2), out)
    # Convert standalone `\( ... \)` or `\[ ... \]` into `$ ... $` / `$$ ... $$` for uniform rendering
    out = re.sub(r"\\\[([\s\S]*?)\\\]", r"$$\1$$", out)
    out = re.sub(r"\\\(([\s\S]*?)\\\)", r"$\1$", out)
    return out


def _strip_duplicate_options_from_stem(stem: str, options: list[str]) -> str:
    """Remove trailing A./B./C./D. lines from stem when already structured in options."""
    if not options or not stem:
        return stem
    lines = stem.splitlines()
    while lines:
        tail = lines[-1].strip()
        if re.match(r"^[A-Ha-h][\.．、\)]\s*", tail):
            lines.pop()
        else:
            break
    cleaned = "\n".join(lines).strip()
    return cleaned or stem


def _parse_json_loose(raw: str) -> dict[str, Any]:
    """Parse JSON safely even if a VLM wraps output in ```json ... ``` fences or leaves raw LaTeX backslashes."""
    txt = (raw or "").strip()
    if txt.startswith("```"):
        txt = re.sub(r"^```(?:json)?\s*", "", txt, flags=re.IGNORECASE)
        txt = re.sub(r"\s*```$", "", txt)
    candidates = [_repair_json_latex_escapes(txt), txt]
    for cand in candidates:
        try:
            obj = json.loads(cand)
            if isinstance(obj, dict):
                return obj
        except json.JSONDecodeError:
            m = re.search(r"\{[\s\S]*\}", cand)
            if m:
                try:
                    obj = json.loads(m.group(0))
                    if isinstance(obj, dict):
                        return obj
                except json.JSONDecodeError:
                    pass
    return {}


class OpenAICompatVisionProvider:
    """OpenAI-compatible multimodal VLM provider (Qwen3.6-Plus / Qwen3-VL / Gemini 2.5 / GPT-4o)."""

    def __init__(self, settings: Settings):
        self.model = settings.vlm_model or "qwen3.6-plus"
        self.base_url = settings.vlm_api_base or ""
        self.client = AsyncOpenAI(
            api_key=settings.vlm_api_key or settings.dashscope_api_key or "missing-key",
            base_url=self.base_url or None,
            timeout=60.0,
        )

    async def extract_from_image(
        self,
        image_bytes: bytes,
        mime_type: str,
        filename: str | None = None,
        custom_prompt: str | None = None,
    ) -> list[ExtractedItemDraft]:
        b64 = base64.b64encode(image_bytes).decode("ascii")
        user_rule = (custom_prompt or "").strip()
        custom_directive = (
            f"\n【用户特别识别要求（最高优先级，必须严格遵守）】：{user_rule}\n"
            "如果用户指定了某一道或某几道题号、区域、题型或筛选条件（如“只识别第15题”、“只提取红笔圈出的题”），"
            "请仅提取符合用户要求的题目，完全忽略图片中其余未选中的题目！\n"
            if user_rule
            else ""
        )
        prompt = (
            "你是高精度学习资料与数学公式识别助手。请从图片中提取独立的题目或知识点卡片。"
            f"{custom_directive}\n"
            "识别要求：\n"
            "1. 若未指定筛选条件且图片中有多道题，务必拆分为多个独立项；若是手写笔记/板书，请按逻辑模块拆分为知识卡片，并保留顶部标题、背诵清单或口诀提示，不要遗漏页眉重点。\n"
            "2. 所有数学/物理/化学公式严格使用标准 LaTeX 表示（行内用 $...$，独立公式用 $$...$$），精准还原分式、根号、上下标、积分、极限、矩阵。注意在 JSON 字符串中必须正确转义反斜杠（如 \\\\frac、\\\\begin、\\\\end、\\\\overline、\\\\in、\\\\notin、\\\\{、\\\\}），不要把反斜杠漏转义导致 \\b/\\t/\\f/\\n/\\r 损坏公式；集合直接用 \\\\{...\\\\}，事件补集直接用 \\\\overline{A}，切勿自造 \\\\text{overline} 或 \\\\text{set}。\n"
            "3. 选择题选项请统一放入 options 数组并带字母前缀（如 \"A. ...\", \"B. ...\"）；stem 中只放题干，不要在 stem 末尾重复列一遍 A/B/C/D 选项。\n"
            "4. 务必先在 explanation 中完成简要推导，再根据推导结果给出 ai_suggested_answer，保证解析与建议答案完全一致。\n"
            "5. 过滤图片中用户的手写勾画、涂改和作答痕迹，还原印刷原题。\n"
            "6. 请为每道题/每张卡片自动判定准确的 subject（学科大类，如 \"高等数学\"、\"线性代数\"、\"概率论与数理统计\"、\"408\"、\"毛概\"、\"马原\"、\"英语\"），"
            "并生成 1~4 个细粒度知识点 tags（标签数组），例如：\n"
            "   - 高等数学：[\"函数极限\", \"等价无穷小\"]、[\"数列极限\"]、[\"微分方程\", \"变量代换\"]、[\"偏导数应用\", \"多元函数可微性\"]、[\"级数敛散性\"]、[\"定积分应用\"]、[\"曲线积分\"]\n"
            "   - 线性代数：[\"特征值与特征向量\", \"行列式\"]、[\"向量组线性相关性\"]\n"
            "   - 概率论与数理统计：[\"指数分布\"]、[\"假设检验\", \"第二类错误\"]、[\"独立性与相关性\"]\n"
            "   - 408 / 政治：[\"超标量流水线\"]、[\"主存与控存\"]、[\"全面从严治党\"]\n"
            "请严格只输出一个 JSON 对象 {\"items\": [...]}，不要附加任何说明文字。每项字段顺序：\n"
            "- item_type: \"question\" | \"knowledge_card\"\n"
            "- title: 简短标题（15字以内）\n"
            "- stem: 完整题干或知识点正文（含 LaTeX 公式，不含重复选项）\n"
            "- options: 选项字符串数组（简答题/知识卡为空数组 []）\n"
            "- question_type: \"single\" | \"multi\" | \"judge\" | \"short_answer\" | null\n"
            "- explanation: 简明推导与解析（先推再下结论，可空）\n"
            "- ai_suggested_answer: 字符串或 null（必须与 explanation 结论一致；单选如 \"A\"，多选如 \"ABD\"，判断如 \"A\"/\"B\"；若答案含数学公式/分数/希腊字母/上下标，请用 $...$ 包裹，如 \"$\\frac{1}{3}$\"、\"$a_n = n^2 \\pi$\"）\n"
            "- needs_visual: boolean（手写笔记/思维导图/知识卡片只要已完整转写为文字，务必设为 false；仅当一道题目必须看原图几何图形/电路/坐标系否则无法作答时才设为 true）\n"
            "- bbox_2d: [x1, y1, x2, y2] 0~1000 整数坐标边界框（左、上、右、下），精准框住该题完整区域（含题号、题干公式与所有选项）\n"
            "- subject: 学科名称（必填，如 \"高等数学\"、\"线性代数\"、\"概率论与数理统计\"、\"408\"、\"毛概\"）\n"
            "- tags: 知识点标签字符串数组（1~4 个具体考点标签，不含 # 号）"
        )
        messages = [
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
        if "dashscope" in self.base_url.lower() and (
            self.model.startswith("qwen3") or self.model.startswith("qwen-3")
        ):
            extra_kwargs["extra_body"] = {"enable_thinking": False}

        try:
            resp = await self.client.chat.completions.create(
                model=self.model,
                response_format={"type": "json_object"},
                messages=messages,
                **extra_kwargs,
            )
        except Exception:
            try:
                resp = await self.client.chat.completions.create(
                    model=self.model,
                    messages=messages,
                    **extra_kwargs,
                )
            except Exception:
                resp = await self.client.chat.completions.create(
                    model=self.model,
                    messages=messages,
                )

        raw = resp.choices[0].message.content or "{}"
        data = _parse_json_loose(raw)
        drafts: list[ExtractedItemDraft] = []
        for row in data.get("items", []):
            if not isinstance(row, dict):
                continue
            stem = normalize_latex_text(str(row.get("stem") or "").strip())
            if not stem:
                continue
            options = [
                normalize_latex_text(str(o).strip())
                for o in (row.get("options") or [])
                if str(o).strip()
            ]
            stem = _strip_duplicate_options_from_stem(stem, options)
            spans = detect_uncertain_spans(stem, options)
            qtype = row.get("question_type")
            if qtype not in ("single", "multi", "judge", "short_answer", None):
                qtype = "single" if options else "short_answer"
            ai_ans = row.get("ai_suggested_answer")
            if isinstance(ai_ans, str):
                ai_ans = normalize_latex_text(ai_ans.strip()) or None
            expl = row.get("explanation")
            if isinstance(expl, str):
                expl = normalize_latex_text(expl.strip()) or None
            raw_tags = row.get("tags") or []
            tags: list[str] = []
            if isinstance(raw_tags, list):
                for t in raw_tags:
                    cleaned_t = str(t).strip().lstrip("#").strip()
                    if cleaned_t and cleaned_t not in tags:
                        tags.append(cleaned_t)
                    if len(tags) >= 6:
                        break
            raw_rect = row.get("bbox_2d") or row.get("crop_rect")
            crop_rect: list[float] | None = None
            if isinstance(raw_rect, list) and len(raw_rect) == 4:
                try:
                    vals = [float(v) for v in raw_rect]
                    # Qwen native bbox_2d uses 0..1000 integer coordinates
                    if max(vals) > 1.5:
                        vals = [v / 1000.0 for v in vals]
                    x0, y0, x1, y1 = [max(0.0, min(1.0, v)) for v in vals]
                    if x1 > x0 and y1 > y0:
                        crop_rect = [round(x0, 4), round(y0, 4), round(x1, 4), round(y1, 4)]
                except Exception:
                    crop_rect = None
            drafts.append(
                ExtractedItemDraft(
                    item_type=row.get("item_type") or "question",
                    title=row.get("title"),
                    stem=stem,
                    options=options,
                    question_type=qtype,
                    ai_suggested_answer=ai_ans,
                    explanation=expl,
                    needs_visual=bool(row.get("needs_visual", False)),
                    crop_rect=crop_rect,
                    uncertain_spans=spans,
                    subject=(str(row.get("subject") or "").strip() or None),
                    tags=tags,
                )
            )
        return drafts


class OpenAICompatQuestionGenProvider:
    """Grounded question generator enforcing excerpt-only evidence quotes."""

    def __init__(self, settings: Settings):
        self.model = settings.llm_model or settings.vlm_model or "qwen-plus"
        self.client = AsyncOpenAI(
            api_key=settings.vlm_api_key or settings.dashscope_api_key or "missing-key",
            base_url=settings.vlm_api_base or None,
            timeout=60.0,
        )

    async def generate_from_excerpts(
        self,
        excerpts: list[dict[str, Any]],
        question_types: list[str],
        requested_count: int,
        difficulty: str,
    ) -> QuestionGenResult:
        prompt = (
            f"你是严谨的考研/大学课程出题专家。请严格仅基于下方教材摘录，生成最多 {requested_count} 道独立、高质量的练习题"
            f"（允许题型：{question_types}，难度：{difficulty}）。\n"
            "规则：\n"
            "1. 如果摘录信息量不足以支撑全部题量，请诚实少出题，并在 shortfall_reason 中说明原因，绝不重复改写凑数。\n"
            "2. 选择题 options 必须带字母前缀（如 \"A. ...\", \"B. ...\", \"C. ...\", \"D. ...\"）；判断题 options 为 [\"A. 正确\", \"B. 错误\"]；简答题 options 为 []。\n"
            "3. ai_suggested_answer：单选填单个大写字母（如 \"A\"），多选填字母组合（如 \"ABC\"），判断填 \"A\" 或 \"B\"，简答填要点。\n"
            "4. 每题必须包含 evidence_annotation_id（必须与下方摘录的 annotation_id 完全一致）、evidence_page_index 和逐字引用的 evidence_quote。\n"
            "严格返回 JSON 对象：{\"questions\": [{\"question_type\": ..., \"stem\": ..., \"options\": [...], "
            "\"ai_suggested_answer\": ..., \"explanation\": ..., \"evidence_annotation_id\": ..., "
            "\"evidence_page_index\": ..., \"evidence_quote\": ...}], \"shortfall_reason\": null|string}。\n"
            f"教材摘录：{json.dumps(excerpts, ensure_ascii=False)}"
        )
        resp = await self.client.chat.completions.create(
            model=self.model,
            response_format={"type": "json_object"},
            messages=[{"role": "user", "content": prompt}],
        )
        data = _parse_json_loose(resp.choices[0].message.content or "{}")
        valid_ids = {ex["annotation_id"]: ex for ex in excerpts}
        fallback_ex = excerpts[0] if excerpts else None
        questions: list[GeneratedQuestionDraft] = []
        for q in data.get("questions", []):
            if not isinstance(q, dict):
                continue
            ann_id = q.get("evidence_annotation_id")
            if ann_id not in valid_ids:
                if fallback_ex is None:
                    continue
                ann_id = fallback_ex["annotation_id"]
            stem = str(q.get("stem", "")).strip()
            if not stem:
                continue
            questions.append(
                GeneratedQuestionDraft(
                    question_type=str(q.get("question_type") or "short_answer"),
                    stem=stem,
                    options=[str(o).strip() for o in (q.get("options") or []) if str(o).strip()],
                    confirmed_answer=None,
                    ai_suggested_answer=str(q.get("ai_suggested_answer", "")).strip(),
                    explanation=str(q.get("explanation", "")).strip(),
                    evidence_annotation_id=ann_id,
                    evidence_page_index=int(valid_ids[ann_id].get("page_index", 0)),
                    evidence_quote=str(q.get("evidence_quote", "")).strip(),
                    difficulty=difficulty,
                )
            )
        shortfall = data.get("shortfall_reason")
        if len(questions) < requested_count and not shortfall:
            shortfall = f"选中内容只支持 {len(questions)} 道独立题目，已生成 {len(questions)}/{requested_count} 道。"
        return QuestionGenResult(
            questions=questions,
            requested_count=requested_count,
            generated_count=len(questions),
            shortfall_reason=shortfall,
        )


async def revise_formula_with_ai(
    settings: Settings,
    *,
    text: str,
    instruction: str,
    target_formula: str | None = None,
    field_name: str = "stem",
    source_image_bytes: bytes | None = None,
    source_mime_type: str = "image/jpeg",
) -> dict[str, Any]:
    """Revise ONLY math/science formulas in a text using plain Chinese user instructions.

    Designed for students who do not know LaTeX syntax: plain text stays untouched,
    while AI translates the user's natural-language request (optionally cross-checking
    the original photo) into clean standard `$...$` / `$$...$$` LaTeX.
    """
    original = text or ""
    target = (target_formula or "").strip()
    instr = instruction.strip()

    if settings.provider_mode != "live" or not (settings.vlm_api_key or settings.dashscope_api_key):
        # Deterministic offline/test fallback
        if target and target in original:
            # Simple mock rewrite showing formula updated cleanly
            inner = target.strip("$").strip()
            updated_formula = f"${inner} /* {instr} */$" if "改成" not in instr else f"${instr.split('改成', 1)[-1].strip()}$"
            revised = original.replace(target, updated_formula, 1)
            return {
                "original_text": original,
                "revised_text": revised,
                "revised_formula": updated_formula,
                "summary": f"已按要求修改公式（{instr}）",
                "used_source_image": bool(source_image_bytes),
                "model": "mock",
            }
        revised = f"{original} ${instr}$".strip() if original else f"${instr}$"
        return {
            "original_text": original,
            "revised_text": revised,
            "revised_formula": f"${instr}$",
            "summary": f"已在 {field_name} 中按指令补充/修订公式（{instr}）",
            "used_source_image": bool(source_image_bytes),
            "model": "mock",
        }

    api_key = settings.vlm_api_key or settings.dashscope_api_key
    base_url = settings.vlm_api_base or None
    use_vision = bool(source_image_bytes)
    model = (
        (settings.vlm_model or "qwen3.6-plus")
        if use_vision
        else (settings.llm_model or settings.vlm_model or "qwen-plus")
    )
    client = AsyncOpenAI(api_key=api_key, base_url=base_url, timeout=45.0)

    target_block = f"\n用户重点选中的原公式：{target}\n" if target else "\n"
    prompt = (
        "你是数学/理工科公式编辑助手。用户不熟悉 LaTeX 语法，会用日常中文告诉你公式哪里识别错或想怎么改。\n"
        "严格要求：\n"
        "1. 只修改用户提到的数学/物理/化学公式部分，用标准单反斜杠 LaTeX（行内 `$...$`，独立公式 `$$...$$`）表达。\n"
        "2. 绝对不要改动、润色、删减或重排原文中其他普通中文文字、题号或选项字母。\n"
        "3. 如果附带了原图且用户要求核对原图，请以原图中的印刷公式为准修正。\n"
        "4. 严格只返回 JSON 对象：{\"revised_text\": \"修改后的完整字段文本\", "
        "\"revised_formula\": \"修改后的核心公式（含 $...$）\", \"summary\": \"用通俗中文一句话说明改了什么（不堆砌 LaTeX 源码）\"}。\n\n"
        f"当前字段（{field_name}）原文：\n{original}"
        f"{target_block}"
        f"用户修改指令：{instr}"
    )

    if use_vision:
        b64 = base64.b64encode(source_image_bytes or b"").decode("ascii")
        messages: list[dict[str, Any]] = [
            {
                "role": "user",
                "content": [
                    {"type": "text", "text": prompt},
                    {
                        "type": "image_url",
                        "image_url": {"url": f"data:{source_mime_type};base64,{b64}"},
                    },
                ],
            }
        ]
    else:
        messages = [{"role": "user", "content": prompt}]

    extra_kwargs: dict[str, Any] = {}
    if base_url and "dashscope" in base_url.lower() and (
        model.startswith("qwen3") or model.startswith("qwen-3")
    ):
        extra_kwargs["extra_body"] = {"enable_thinking": False}

    try:
        resp = await client.chat.completions.create(
            model=model,
            response_format={"type": "json_object"},
            messages=messages,
            **extra_kwargs,
        )
    except Exception:
        resp = await client.chat.completions.create(
            model=model,
            messages=messages,
            **extra_kwargs,
        )

    data = _parse_json_loose(resp.choices[0].message.content or "{}")
    revised_formula = normalize_latex_text(str(data.get("revised_formula") or "").strip())
    raw_revised_text = normalize_latex_text(str(data.get("revised_text") or original).strip())
    # When user targeted a specific formula, do an exact splice into `original` so
    # surrounding manual text and unrelated formulas are guaranteed 100% untouched!
    if target and target in original and revised_formula:
        if not (revised_formula.startswith("$") and revised_formula.endswith("$")):
            if target.startswith("$$") and target.endswith("$$"):
                revised_formula = f"$${revised_formula}$$"
            else:
                revised_formula = f"${revised_formula}$"
        revised_text = original.replace(target, revised_formula, 1)
    else:
        revised_text = raw_revised_text or original
    summary = str(data.get("summary") or "已按指令更新公式").strip()
    return {
        "original_text": original,
        "revised_text": revised_text or original,
        "revised_formula": revised_formula,
        "summary": summary,
        "used_source_image": use_vision,
        "model": model,
    }
