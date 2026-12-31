import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from main import app

def test_index():
    response = app.test_client().get("/")
    assert response.status_code == 200
    assert response.get_json()["service"] == "python-api"

def test_health():
    response = app.test_client().get("/healthz")
    assert response.status_code == 200
    assert response.get_json()["status"] == "ok"

def test_readiness():
    response = app.test_client().get("/readyz")
    assert response.status_code == 200
