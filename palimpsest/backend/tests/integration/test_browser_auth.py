from datetime import UTC, datetime

from fastapi.testclient import TestClient

from palimpsest.api.app import create_app
from palimpsest.core.config import Settings


def test_browser_login_logout_revocation_and_origin(database_url):
    app = create_app(Settings(database_url=database_url, session_token="fixture-key"))
    client = TestClient(app)
    for path in [
        "/api/days",
        "/api/coverage",
        "/api/timeline?day=2026-09-15",
        "/api/search?q=test",
        "/api/source/1",
        "/api/diary/2026-09-15",
        "/api/log/2026-09-15",
        "/api/artifacts/2026-09-15",
        "/auth/session",
    ]:
        assert client.get(path).status_code == 401
    assert client.post("/auth/login", json={"token": "fixture-key"}).status_code == 403
    client.headers["Origin"] = "http://127.0.0.1:3001"
    response = client.post("/auth/login", json={"token": "fixture-key"})
    assert response.status_code == 200
    assert "HttpOnly" in response.headers["set-cookie"]
    assert "SameSite=strict" in response.headers["set-cookie"]
    old_cookie = client.cookies.get("palimpsest_session")
    first_namespace = response.json()["cache_id"]
    assert client.get("/api/days").status_code == 200
    assert (
        client.post("/auth/logout", headers={"Origin": "https://evil.invalid"}).status_code == 403
    )
    assert client.post("/auth/logout").status_code == 200
    assert client.get("/api/days").status_code == 401
    client.cookies.set("palimpsest_session", old_cookie)
    assert client.get("/api/days").status_code == 401
    response = client.post("/auth/login", json={"token": "fixture-key"})
    assert response.json()["cache_id"] != first_namespace


def test_login_is_throttled_at_default_production_limit(database_url):
    client = TestClient(
        create_app(Settings(database_url=database_url, session_token="fixture-key"))
    )
    client.headers["Origin"] = "http://127.0.0.1:3000"
    for _ in range(10):
        assert client.post("/auth/login", json={"token": "incorrect"}).status_code == 401
    assert client.post("/auth/login", json={"token": "fixture-key"}).status_code == 429


def test_browser_offline_expiry_matches_fixed_server_expiry(database_url):
    client = TestClient(
        create_app(Settings(database_url=database_url, session_token="fixture-key"))
    )
    client.headers["Origin"] = "http://127.0.0.1:3000"
    login = client.post("/auth/login", json={"token": "fixture-key"}).json()
    first = client.get("/auth/session").json()
    second = client.get("/auth/session").json()
    assert login["expires_at"] == first["expires_at"] == second["expires_at"]
    assert datetime.fromisoformat(first["expires_at"]) > datetime.now(UTC)
