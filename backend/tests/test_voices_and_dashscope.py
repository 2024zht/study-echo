import pytest

from app.api.v1 import voices as voices_api
from tests.conftest import register_and_auth


@pytest.mark.asyncio
async def test_voices_presets_config_and_clone_lifecycle(client, monkeypatch):
    auth = await register_and_auth(client, "voice@example.com")
    headers = auth["headers"]

    # 1. List initial Alibaba Cloud CosyVoice v2 preset voices
    res = await client.get("/api/v1/voices", headers=headers)
    assert res.status_code == 200, res.text
    body = res.json()
    assert len(body["presets"]) == 6
    assert body["active_voice_id"] == "longxiaochun_v2"
    assert body["dashscope_configured"] is False

    # 2. Clone without consent is rejected
    no_consent = await client.post(
        "/api/v1/voices/clone",
        headers=headers,
        data={"name": "我的声音", "consent_confirmed": "false"},
        files={"file": ("sample.wav", b"RIFF0000WAVEfmt ", "audio/wav")},
    )
    assert no_consent.status_code == 400

    # 3. Clone without DashScope API key returns clear guidance
    no_key = await client.post(
        "/api/v1/voices/clone",
        headers=headers,
        data={"name": "我的声音", "consent_confirmed": "true"},
        files={"file": ("sample.wav", b"RIFF0000WAVEfmt ", "audio/wav")},
    )
    assert no_key.status_code == 400
    assert "DASHSCOPE_API_KEY" in no_key.json()["detail"]

    # 4. Save DashScope API Key (masked on read)
    cfg = await client.post(
        "/api/v1/voices/config",
        headers=headers,
        json={"dashscope_api_key": "sk-test-aliyun-dashscope-123456"},
    )
    assert cfg.status_code == 200
    assert cfg.json()["dashscope_configured"] is True
    assert cfg.json()["dashscope_key_masked"].startswith("sk-tes")

    # 5. Mock DashScope clone & delete calls to verify full clone + preview + delete lifecycle
    async def fake_clone(**kwargs):
        return {
            "provider_voice_id": "cosyvoice-echo1-abcde",
            "request_id": "req-1",
            "sample_bytes": b"RIFF\x24\x00\x00\x00WAVEfmt ",
        }

    async def fake_delete(api_key: str, provider_voice_id: str):
        return None

    monkeypatch.setattr(voices_api, "clone_voice_with_dashscope", fake_clone)
    monkeypatch.setattr(voices_api, "delete_dashscope_voice", fake_delete)

    cl = await client.post(
        "/api/v1/voices/clone",
        headers=headers,
        data={"name": "睡前自录声线", "consent_confirmed": "true"},
        files={"file": ("myvoice.wav", b"RIFF0000WAVEfmt ", "audio/wav")},
    )
    assert cl.status_code == 201, cl.text
    voice_data = cl.json()["voice"]
    assert voice_data["id"] == "cosyvoice-echo1-abcde"
    assert cl.json()["active_voice_id"] == "cosyvoice-echo1-abcde"

    # Preview returns cached sample audio
    prev = await client.post(
        f"/api/v1/voices/{voice_data['id']}/preview",
        headers=headers,
    )
    assert prev.status_code == 200
    assert prev.content.startswith(b"RIFF")

    # Delete cloned voice restores default preset
    dl = await client.delete(f"/api/v1/voices/{voice_data['profile_id']}", headers=headers)
    assert dl.status_code == 200
    assert dl.json()["active_voice_id"] == "longxiaochun_v2"
