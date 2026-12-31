import os
import sys
import time
import uuid
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

sys.path[:0] = [str(Path(__file__).parents[1]), str(Path(__file__).parent)]
for k in list(os.environ):
    if k.startswith("SONORA_") and k != "SONORA_TEST_DATABASE_URL":
        del os.environ[k]

import fakes  # noqa: E402

from sonora import config, db, security  # noqa: E402
from sonora.providers import ace_step  # noqa: E402

LYRICS = "[Verso 1]\nO chamado tocou, eu já fui embora\nO servidor caiu, mas não é minha hora\n\n[Refrão]\nFérias do TI, reinicia agora"
COMP = {"title": "Férias do TI", "genre": "Funk brasileiro", "vocals": ["Voz masculina"], "lyrics": LYRICS, "duration_s": 60, "bpm": 130}


@pytest.fixture(scope="session")
def fake_url():
    return fakes.serve()


@pytest.fixture
def env(tmp_path, monkeypatch, fake_url):
    monkeypatch.setenv("SONORA_DATA_DIR", str(tmp_path / "dados"))
    monkeypatch.setenv("SONORA_SETUP_CODE", "ABC123")
    monkeypatch.setattr(ace_step.AceStep, "poll_seconds", 0.05)
    if url := os.environ.get("SONORA_TEST_DATABASE_URL"):
        monkeypatch.setenv("SONORA_DATABASE_URL", url)
        from sqlalchemy import create_engine
        db.Base.metadata.drop_all(create_engine(url.replace("postgresql://", "postgresql+psycopg://")))
    config.settings.cache_clear()
    db._factory.cache_clear()
    security.limiter.hits.clear()
    fakes.reset()
    return monkeypatch


class Api:
    def __init__(self, client):
        self.c, self.h = client, {}

    def signup(self, email="ana@exemplo.com", code="ABC123"):
        r = self.c.post("/auth/register", json={"name": "Ana", "email": email, "password": "senha-forte", "setup_code": code})
        assert r.status_code == 201, r.text
        self.tokens = r.json()
        self.h = {"Authorization": f"Bearer {self.tokens['access_token']}"}
        return self

    def __getattr__(self, m):
        return lambda url, **k: getattr(self.c, m)(url, headers=self.h, **k)

    def configure(self, pid, **body):
        r = self.put(f"/providers/{pid}", json=body)
        assert r.status_code == 200, r.text
        return r.json()

    def generate(self, provider, comp=None, versions=1, tid=None):
        return self.post("/generations", json={"id": tid or str(uuid.uuid4()), "provider": provider, "composition": COMP | (comp or {}), "versions": versions})

    def wait(self, tid, until=("completed", "failed", "cancelled")):
        end = time.time() + 15
        while time.time() < end:
            t = self.get(f"/generations/{tid}").json()
            if t["status"] in until:
                return t
            time.sleep(0.03)
        raise AssertionError(f"parou em {t}")


@pytest.fixture
def start(env):
    """Sobe o servidor. Pode ser chamado de novo para simular reinício."""
    opened = []

    def _start():
        from sonora.main import app
        c = TestClient(app)
        c.__enter__()
        opened.append(c)
        return Api(c)

    def stop(api):
        opened.remove(api.c)
        api.c.__exit__(None, None, None)

    _start.stop = stop
    yield _start
    for c in opened:
        c.__exit__(None, None, None)


@pytest.fixture
def api(start, fake_url):
    a = start().signup()
    a.configure("ace_step", base_url=f"{fake_url}/ace")
    a.configure("eleven_music", base_url=f"{fake_url}/eleven", api_key="chave-eleven")
    return a
