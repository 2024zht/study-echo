from pathlib import Path

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

from app.core.config import Settings, get_settings
from app.db.session import Base, configure_database, get_engine, init_db
from app.main import create_app
from app.storage.local_storage import configure_storage


@pytest.fixture()
def temp_env(tmp_path: Path, monkeypatch):
    db_path = tmp_path / "test.db"
    storage_dir = tmp_path / "storage"
    storage_dir.mkdir(parents=True, exist_ok=True)

    monkeypatch.setenv("DATABASE_URL", f"sqlite+aiosqlite:///{db_path.as_posix()}")
    monkeypatch.setenv("STORAGE_DIR", storage_dir.as_posix())
    monkeypatch.setenv("PROVIDER_MODE", "mock")
    monkeypatch.setenv("TTS_PROVIDER", "mock")
    monkeypatch.setenv("DASHSCOPE_API_KEY", "")
    monkeypatch.setenv("VLM_API_KEY", "")
    monkeypatch.setenv("JWT_SECRET", "test-secret-key-for-pytest-only-2026")
    get_settings.cache_clear()

    configure_database(f"sqlite+aiosqlite:///{db_path.as_posix()}")
    configure_storage(storage_dir)
    return {"db_path": db_path, "storage_dir": storage_dir}


@pytest_asyncio.fixture()
async def app(temp_env):
    await init_db()
    application = create_app()
    yield application
    engine = get_engine()
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
    await engine.dispose()
    get_settings.cache_clear()


@pytest_asyncio.fixture()
async def client(app):
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://testserver") as ac:
        yield ac


async def register_and_auth(
    client: AsyncClient,
    email: str = "xiaolin@example.com",
    password: str = "Study123!",
    name: str = "小林",
    device_id: str = "phone-1",
    grant_cloud_consent: bool = True,
) -> dict:
    resp = await client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "password": password,
            "display_name": name,
            "device_id": device_id,
            "device_name": "测试手机",
            "platform": "android",
        },
    )
    assert resp.status_code == 201, resp.text
    data = resp.json()
    headers = {"Authorization": f"Bearer {data['access_token']}"}
    if grant_cloud_consent:
        c_resp = await client.post(
            "/api/v1/privacy/consent",
            json={"cloud_ai_consent": True},
            headers=headers,
        )
        assert c_resp.status_code == 200
    return {"token": data["access_token"], "headers": headers, "user": data["user"]}
