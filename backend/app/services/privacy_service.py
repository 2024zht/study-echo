from datetime import datetime, timezone
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import MistakeEntry, Playlist, SourceAsset, StudyItem, Textbook, User
from app.services.ocr_pipeline import serialize_item
from app.storage.local_storage import LocalStorage


async def export_user_data(db: AsyncSession, user: User, fmt: str = "json") -> dict[str, Any]:
    items_res = await db.execute(
        select(StudyItem).where(StudyItem.user_id == user.id, StudyItem.deleted_at.is_(None))
    )
    items = list(items_res.scalars().all())
    m_res = await db.execute(select(MistakeEntry).where(MistakeEntry.user_id == user.id))
    mistakes = {m.study_item_id: m for m in m_res.scalars().all()}

    if fmt == "markdown":
        lines = [f"# 知响 StudyEcho 导出资料（{user.display_name}）", ""]
        for it in items:
            m = mistakes.get(it.id)
            tag = f" [错题 · 错{m.error_count}次 · {m.mastery_status}]" if m else ""
            lines.append(f"## {it.title or '未命名条目'}{tag}")
            lines.append(f"- 学科：{it.subject or '未分类'}　类型：{it.item_type}")
            lines.append(f"- 内容：{it.stem}")
            if it.options_json:
                lines.append(f"- 选项：{' / '.join(it.options_json)}")
            if it.confirmed_answer:
                lines.append(f"- 已确认答案：{it.confirmed_answer}")
            if it.explanation:
                lines.append(f"- 解析：{it.explanation}")
            if it.personal_note:
                lines.append(f"- 个人笔记：{it.personal_note}")
            lines.append("")
        return {"format": "markdown", "content": "\n".join(lines), "item_count": len(items)}

    return {
        "format": "json",
        "exported_at": datetime.now(timezone.utc).isoformat(),
        "item_count": len(items),
        "items": [serialize_item(i) for i in items],
        "mistakes": [
            {
                "study_item_id": m.study_item_id,
                "mastery_status": m.mastery_status,
                "error_count": m.error_count,
                "mistake_reasons": m.mistake_reasons_json or [],
            }
            for m in mistakes.values()
        ],
    }


async def get_account_delete_preview(db: AsyncSession, user: User) -> dict[str, Any]:
    assets = len((await db.execute(select(SourceAsset.id).where(SourceAsset.user_id == user.id))).all())
    items = len((await db.execute(select(StudyItem.id).where(StudyItem.user_id == user.id))).all())
    textbooks = len((await db.execute(select(Textbook.id).where(Textbook.user_id == user.id))).all())
    playlists = len((await db.execute(select(Playlist.id).where(Playlist.user_id == user.id))).all())
    return {
        "user_id": user.id,
        "source_assets": assets,
        "study_items": items,
        "textbooks": textbooks,
        "playlists": playlists,
        "warning": "注销账号将永久删除云端全部原图、教材、题目、错题记录与听单，且无法恢复。",
    }


async def delete_account_permanently(
    db: AsyncSession, storage: LocalStorage, user: User
) -> dict[str, Any]:
    uid = user.id
    await db.delete(user)
    await db.commit()
    storage.delete_user_tree(uid)
    return {"deleted": True, "user_id": uid}
