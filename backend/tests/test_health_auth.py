"""Health and optional password. Author: yangrandeza. MIT License."""

from tests.conftest import running


async def test_health(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        response = await client.get("/health")
        assert response.status_code == 200
        assert response.json() == {"status": "ok", "version": "1.2.2"}


async def test_open_when_password_unset(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        response = await client.get("/api/v1/packs")
        assert response.status_code == 200
        assert response.json() == {"packs": []}


async def test_password_bearer_and_header(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch, MAPS3_PASSWORD="secret") as (client, _app):
        health = await client.get("/health")
        assert health.status_code == 200

        missing = await client.get("/api/v1/packs")
        assert missing.status_code == 401
        assert missing.json()["detail"] == "unauthorized"

        wrong = await client.get("/api/v1/packs", headers={"Authorization": "Bearer no"})
        assert wrong.status_code == 401

        bearer = await client.get("/api/v1/packs", headers={"Authorization": "Bearer secret"})
        assert bearer.status_code == 200

        header = await client.get("/api/v1/packs", headers={"X-Maps3-Password": "secret"})
        assert header.status_code == 200
