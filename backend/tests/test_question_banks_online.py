import json

import pytest

from tests.conftest import register_and_auth


@pytest.mark.asyncio
async def test_question_bank_import_export_and_online_quiz(client):
    auth = await register_and_auth(client, "bank_quiz@example.com")
    headers = auth["headers"]

    sample_md = """
一、单选题
1. 马克思主义中国化时代化的第一次历史性飞跃的理论成果是（ ）
A. 邓小平理论
B. 毛泽东思想
C. “三个代表”重要思想
D. 科学发展观
答案：B
解析：毛泽东思想是马克思主义中国化时代化的第一次历史性飞跃。

二、多选题
2. 毛泽东思想活的灵魂包括（ ）
A. 实事求是
B. 群众路线
C. 独立自主
D. 武装斗争
答案：ABC
解析：实事求是、群众路线、独立自主是毛泽东思想活的灵魂。

三、简答题
3. 简述实事求是的基本内涵。
答案：一切从实际出发，理论联系实际，坚持在实践中检验真理和发展真理。
""".strip().encode("utf-8")

    # 1. Import Markdown bank
    imp = await client.post(
        "/api/v1/question-banks/import",
        files={"file": ("maogai_demo.md", sample_md, "text/markdown")},
        data={"name": "毛概在线测试题库", "subject": "毛概", "parse_mode": "local"},
        headers=headers,
    )
    assert imp.status_code == 201, imp.text
    imp_body = imp.json()
    bank_id = imp_body["bank"]["id"]
    assert imp_body["imported_count"] == 3

    # 2. List questions + verify type counts
    q_res = await client.get(f"/api/v1/question-banks/{bank_id}/questions", headers=headers)
    assert q_res.status_code == 200, q_res.text
    q_body = q_res.json()
    assert q_body["total_count"] == 3
    assert q_body["type_counts"]["single"] == 1
    assert q_body["type_counts"]["multi"] == 1
    assert q_body["type_counts"]["short_answer"] == 1

    # Filter by single only
    single_res = await client.get(
        f"/api/v1/question-banks/{bank_id}/questions?question_type=single",
        headers=headers,
    )
    assert single_res.status_code == 200
    assert single_res.json()["filtered_count"] == 1
    single_q = single_res.json()["questions"][0]

    # 3. Export as JSON & Markdown
    exp_json = await client.get(
        f"/api/v1/question-banks/{bank_id}/export?fmt=json", headers=headers
    )
    assert exp_json.status_code == 200
    parsed_export = json.loads(exp_json.json()["content"])
    assert len(parsed_export["questions"]) == 3

    exp_md = await client.get(
        f"/api/v1/question-banks/{bank_id}/export?fmt=markdown", headers=headers
    )
    assert exp_md.status_code == 200
    assert "# 毛概在线测试题库" in exp_md.json()["content"]
    assert "## 一、单选题" in exp_md.json()["content"]

    # 4. Submit WRONG answer -> auto-graded False AND auto-added to Mistake Book!
    wrong = await client.post(
        f"/api/v1/question-banks/{bank_id}/questions/{single_q['id']}/submit",
        json={"user_answer": "A", "add_to_mistakes_if_wrong": True},
        headers=headers,
    )
    assert wrong.status_code == 200, wrong.text
    w_body = wrong.json()
    assert w_body["is_correct"] is False
    assert w_body["correct_answer"] == "B"
    assert w_body["added_to_mistakes"] is True
    assert w_body["mistake_id"]

    # Verify mistake exists in /mistakes
    m_list = await client.get("/api/v1/mistakes", headers=headers)
    assert len(m_list.json()["mistakes"]) == 1

    # 5. Submit RIGHT answer on multi-choice (unordered letters 'CBA' == 'ABC')
    multi_q = next(q for q in q_body["questions"] if q["question_type"] == "multi")
    right = await client.post(
        f"/api/v1/question-banks/{bank_id}/questions/{multi_q['id']}/submit",
        json={"user_answer": "C, B, A"},
        headers=headers,
    )
    assert right.status_code == 200
    assert right.json()["is_correct"] is True
    assert right.json()["added_to_mistakes"] is False
