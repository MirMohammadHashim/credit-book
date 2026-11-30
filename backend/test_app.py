"""Smoke tests for the Credit Book API.

These run in CI without AWS or a database. They only cover behaviour that is
decided before the app needs a secret or a database connection: the health
check, the login guard, and input validation on signup.
"""
import os

# app.py reads DB_HOST when it is imported, so set a dummy value first.
os.environ.setdefault("DB_HOST", "test-db.invalid")

import pytest  # noqa: E402

from app import app  # noqa: E402


@pytest.fixture
def client():
    app.config["TESTING"] = True
    return app.test_client()


def test_health_returns_ok(client):
    response = client.get("/api/health")
    assert response.status_code == 200
    assert response.get_json() == {"status": "ok"}


@pytest.mark.parametrize(
    "path",
    ["/api/me", "/api/customers", "/api/summary", "/api/customers/1/entries"],
)
def test_protected_routes_need_a_token(client, path):
    response = client.get(path)
    assert response.status_code == 401


def test_bad_token_is_rejected_without_touching_aws(client):
    # A header that is not "Bearer <token>" must be refused before any secret lookup.
    response = client.get("/api/me", headers={"Authorization": "Basic abc"})
    assert response.status_code == 401


def test_signup_rejects_invalid_email(client):
    response = client.post(
        "/api/signup", json={"email": "not-an-email", "password": "longenough1"}
    )
    assert response.status_code == 400


def test_signup_rejects_short_password(client):
    response = client.post(
        "/api/signup", json={"email": "a@example.com", "password": "short"}
    )
    assert response.status_code == 400


def test_signup_rejects_password_over_bcrypt_limit(client):
    # bcrypt only reads the first 72 bytes, so longer passwords are refused.
    response = client.post(
        "/api/signup", json={"email": "a@example.com", "password": "x" * 73}
    )
    assert response.status_code == 400
