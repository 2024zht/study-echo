import io
from types import SimpleNamespace

import pytest
from PIL import Image

from app.providers.openai_compat import OpenAICompatVisionProvider
from app.services import scratchpad_grading_service
from tests.conftest import register_and_auth


def _make_png_bytes(color: tuple[int, int, int] = (247, 246, 242)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (320, 200), color=color).save(buf, format="PNG")
    return buf.getvalue()


@pytest.mark.asyncio
async def test_scratchpad_grade_requires_auth_and_valid_image(client):
    png = _make_png_bytes()
    unauth = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("scratchpad.png", png, "image/png")},
    )
    assert unauth.status_code == 401

    auth = await register_and_auth(client, "scratch_val@example.com")
    headers = auth["headers"]

    empty_res = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("empty.png", b"", "image/png")},
        headers=headers,
    )
    assert empty_res.status_code == 400

    bad_mime = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("notes.txt", b"not an image", "text/plain")},
        headers=headers,
    )
    assert bad_mime.status_code == 400


@pytest.mark.asyncio
async def test_scratchpad_grade_mock_structured_response(client):
    auth = await register_and_auth(client, "scratch_basic@example.com")
    headers = auth["headers"]
    png = _make_png_bytes()

    resp = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("scratchpad.png", png, "image/png")},
        data={
            "stem": r"计算定积分 $\int_0^1 (x^2 - 2x)\,dx$ 的值。",
            "confirmed_answer": r"$-\frac{2}{3}$",
            "explanation": r"先求原函数 $\frac{x^3}{3}-x^2$ 再代入上下限。",
        },
        headers=headers,
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()

    assert body["is_correct"] is False
    assert body["verdict"] == "partial"
    assert 0 <= body["score_percent"] <= 100
    assert body["first_error_step"] == 2
    assert isinstance(body["first_error_summary"], str) and body["first_error_summary"]
    assert isinstance(body["steps"], list) and len(body["steps"]) >= 2
    for step in body["steps"]:
        assert set(step.keys()) == {"step_no", "expression", "status", "comment"}
        assert step["status"] in ("ok", "error", "hint")
    assert body["mistake_reason_tag"] == "计算符号错误"
    assert isinstance(body["summary"], str) and body["summary"]
    assert isinstance(body["corrected_solution"], str) and body["corrected_solution"]
    assert body["recorded_to_mistake"] is False


@pytest.mark.asyncio
async def test_scratchpad_grade_auto_records_and_dedupes_mistake_reason(client):
    auth = await register_and_auth(client, "scratch_mistake@example.com")
    headers = auth["headers"]
    png = _make_png_bytes()

    # Create a study item & MistakeEntry with an existing reason
    item_res = await client.post(
        "/api/v1/items",
        json={
            "item_type": "question",
            "title": "定积分符号易错题",
            "stem": r"求 $\int_0^1 (x^2 - 2x)\,dx$。",
            "question_type": "short_answer",
            "confirmed_answer": r"$-\frac{2}{3}$",
            "explanation": r"注意第二项为 $-x^2$。",
            "subject": "高等数学",
        },
        headers=headers,
    )
    assert item_res.status_code == 201, item_res.text
    item_id = item_res.json()["id"]

    m_res = await client.post(
        "/api/v1/mistakes/manual",
        json={"study_item_id": item_id, "mistake_reasons": ["审题粗心"]},
        headers=headers,
    )
    assert m_res.status_code == 201, m_res.text
    mistake_id = m_res.json()["id"]

    # 1. With auto_record_reason=False, MistakeEntry is untouched
    r_no_record = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("scratchpad.png", png, "image/png")},
        data={"study_item_id": item_id, "auto_record_reason": "false"},
        headers=headers,
    )
    assert r_no_record.status_code == 200, r_no_record.text
    assert r_no_record.json()["recorded_to_mistake"] is False
    detail_before = await client.get(f"/api/v1/mistakes/{mistake_id}", headers=headers)
    assert detail_before.json()["mistake_reasons"] == ["审题粗心"]

    # 2. With auto_record_reason=True (default), tag is appended to MistakeEntry
    r_record_1 = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("scratchpad.png", png, "image/png")},
        data={"study_item_id": item_id},
        headers=headers,
    )
    assert r_record_1.status_code == 200, r_record_1.text
    tag = r_record_1.json()["mistake_reason_tag"]
    assert tag
    assert r_record_1.json()["recorded_to_mistake"] is True

    detail_after_1 = await client.get(f"/api/v1/mistakes/{mistake_id}", headers=headers)
    assert detail_after_1.json()["mistake_reasons"] == ["审题粗心", tag]

    # 3. Calling again deduplicates mistake_reasons_json
    r_record_2 = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("scratchpad.png", png, "image/png")},
        data={"study_item_id": item_id},
        headers=headers,
    )
    assert r_record_2.status_code == 200, r_record_2.text
    assert r_record_2.json()["recorded_to_mistake"] is True

    detail_after_2 = await client.get(f"/api/v1/mistakes/{mistake_id}", headers=headers)
    assert detail_after_2.json()["mistake_reasons"] == ["审题粗心", tag]

    # 4. Correct verdict does NOT record any mistake reason
    r_correct = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("correct_solution.png", png, "image/png")},
        data={"study_item_id": item_id},
        headers=headers,
    )
    assert r_correct.status_code == 200, r_correct.text
    correct_body = r_correct.json()
    assert correct_body["is_correct"] is True
    assert correct_body["verdict"] == "correct"
    assert correct_body["score_percent"] == 100
    assert correct_body["first_error_step"] is None
    assert correct_body["mistake_reason_tag"] is None
    assert correct_body["recorded_to_mistake"] is False


@pytest.mark.asyncio
async def test_scratchpad_live_provider_json_and_latex_normalization(client, monkeypatch):
    auth = await register_and_auth(client, "scratch_live@example.com")
    headers = auth["headers"]
    png = _make_png_bytes()

    raw_llm_output = (
        "```json\n"
        '{"is_correct": false, "verdict": "partial", "score_percent": 70, '
        '"first_error_step": 2, '
        '"first_error_summary": "第 2 步将 \\\\frac{1}{2} 误化简为 2", '
        '"steps": ['
        '{"step_no": 1, "expression": "$\\\\begin{pmatrix} 1 & 0 \\\\\\\\ 0 & 2 \\\\end{pmatrix}$", "status": "ok", "comment": "矩阵写出正确"}, '
        '{"step_no": 2, "expression": "$\\\\det(A) = \\\\frac{1}{2}$", "status": "error", "comment": "行列式应为 $2$"}'
        '], '
        '"mistake_reason_tag": "#行列式计算失误", '
        '"summary": "前一步正确，第 2 步算错行列式。", '
        '"corrected_solution": "正确结果应为 $\\\\det(A) = 1 \\\\times 2 = 2$。"'
        "}\n```"
    )

    class _FakeCompletions:
        async def create(self, **kwargs):
            return SimpleNamespace(
                choices=[SimpleNamespace(message=SimpleNamespace(content=raw_llm_output))]
            )

    class _FakeLiveProvider(OpenAICompatVisionProvider):
        def __init__(self):
            self.model = "qwen3.6-plus"
            self.base_url = "https://dashscope.aliyuncs.com/compatible-mode/v1"
            self.client = SimpleNamespace(
                chat=SimpleNamespace(completions=_FakeCompletions())
            )

    monkeypatch.setattr(
        scratchpad_grading_service,
        "get_ocr_provider",
        lambda _cfg=None, **_kwargs: _FakeLiveProvider(),
    )

    resp = await client.post(
        "/api/v1/scratchpad/grade",
        files={"image": ("live.png", png, "image/png")},
        data={"stem": "求对角矩阵行列式"},
        headers=headers,
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["verdict"] == "partial"
    assert body["score_percent"] == 70
    assert body["first_error_step"] == 2
    assert r"\frac{1}{2}" in body["first_error_summary"]
    assert r"\begin{pmatrix}" in body["steps"][0]["expression"]
    assert body["mistake_reason_tag"] == "行列式计算失误"
    assert r"\times" in body["corrected_solution"]
