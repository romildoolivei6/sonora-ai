import time
import uuid

import fakes
import pytest
from conftest import COMP

from sonora.providers.base import ProviderError
from sonora.providers.eleven_music import allocate


def sent(kind):
    assert not [c for c in fakes.state["calls"] if c[0] == "INVÁLIDO"], fakes.state["calls"]
    return [b for k, b in fakes.state["calls"] if k == kind]


def test_ace_step_full_flow(api):
    fakes.state["ready_after"] = 3
    r = api.generate("ace_step", {"key": "A minor", "time_signature": 4, "seed": 42, "quality": "Alta"}, versions=2)
    assert r.status_code == 202
    t = api.wait(r.json()["id"])
    assert t["status"] == "completed", t
    assert [s["version"] for s in t["songs"]] == [1, 2]
    s = t["songs"][0]
    assert 4900 < s["duration_ms"] < 5200 and s["has_vocals"] and s["model"] == "acestep-v15-turbo"
    b = sent("ace")[0]
    assert b["lyrics"].startswith("[Verse 1]\nO chamado") and "[Chorus]" in b["lyrics"]
    assert "baile funk" in b["prompt"] and "male vocals" in b["prompt"]
    assert (b["bpm"], b["key_scale"], b["time_signature"], b["seed"], b["use_random_seed"], b["vocal_language"]) == (130, "A minor", "4", 42, False, "pt")
    audio = api.get(f"/songs/{s['id']}/audio")
    assert audio.status_code == 200 and audio.content == fakes.TONE.read_bytes()
    assert api.c.get(f"/songs/{s['id']}/audio", headers=api.h | {"Range": "bytes=0-99"}).status_code == 206
    assert api.get(f"/watch/{t['watch_token']}").json() == {"status": "completed", "title": "Férias do TI", "finished": True}


def test_ace_step_failure_and_retry(api):
    fakes.state["ace_fail"] = True
    t = api.wait(api.generate("ace_step").json()["id"])
    assert t["status"] == "failed" and "out of memory" in t["error"] and not t["maybe_charged"]
    fakes.state["ace_fail"] = False
    assert api.wait(api.generate("ace_step").json()["id"])["status"] == "completed"


def test_ace_step_api_key(api, fake_url):
    fakes.state["ace_key"] = "k1"
    assert api.post("/providers/ace_step/test").json()["ok"] is False
    api.configure("ace_step", api_key="k1")
    r = api.post("/providers/ace_step/test").json()
    assert r["ok"] and r["models"] == ["acestep-v15-turbo"]


def test_offline_engine_has_clear_message(api):
    api.configure("ace_step", base_url="http://127.0.0.1:9")
    assert "Não consegui conectar ao ACE-Step" in api.post("/providers/ace_step/test").json()["detail"]
    t = api.wait(api.generate("ace_step").json()["id"])
    assert t["status"] == "failed" and "Não consegui conectar" in t["error"]


def test_same_id_is_never_charged_twice(api):
    tid = str(uuid.uuid4())
    for _ in range(3):
        assert api.generate("eleven_music", tid=tid).status_code == 202
    api.wait(tid)
    api.generate("eleven_music", tid=tid)
    assert len(sent("eleven")) == 1


def test_eleven_plan(api):
    r = api.generate("eleven_music", {"avoid": ["heavy metal"], "seed": 7}, versions=2)
    t = api.wait(r.json()["id"])
    assert t["status"] == "completed" and len(t["songs"]) == 2
    a, b = sent("eleven")
    chunks = a["composition_plan"]["chunks"]
    assert [c["text"].split("\n")[0] for c in chunks] == ["[Verse 1]", "[Chorus]"]
    assert sum(c["duration_ms"] for c in chunks) == 60_000
    assert "130 BPM" in chunks[0]["positive_styles"] and "heavy metal" in chunks[0]["negative_styles"]
    assert (a["seed"], b["seed"]) == (7, 8)


def test_eleven_instrumental_has_no_vocals(api):
    for secs in (5, 60, 600):
        t = api.wait(api.generate("eleven_music", {"vocals": ["Sem vocais"], "lyrics": "", "duration_s": secs}).json()["id"])
        assert t["status"] == "completed" and not t["songs"][0]["has_vocals"]
    assert all("vocals" in c["negative_styles"] for b in sent("eleven") for c in b["composition_plan"]["chunks"])


@pytest.mark.parametrize(("mode", "text", "charged"), [("bad", "obra protegida", False), ("quota", "Faltam créditos", False), ("500", "erro 500", True)])
def test_eleven_errors(api, mode, text, charged):
    fakes.state["eleven"] = mode
    t = api.wait(api.generate("eleven_music").json()["id"])
    assert t["status"] == "failed" and text in t["error"] and t["maybe_charged"] is charged
    assert len(sent("eleven")) == 1  # nunca repete sozinho


def test_partial_versions_are_kept(api):
    fakes.state["eleven"] = ["ok", "quota"]
    t = api.wait(api.generate("eleven_music", versions=2).json()["id"])
    assert t["status"] == "completed" and len(t["songs"]) == 1 and "Só 1 de 2" in t["warning"]


def test_restart_resumes_ace_step_without_new_request(start, api):
    fakes.state["ready_after"] = 10**6
    tid = api.generate("ace_step").json()["id"]
    end = time.time() + 5
    while not fakes.state["polls"] and time.time() < end:
        time.sleep(0.02)
    start.stop(api)
    fakes.state["ready_after"] = 0
    again = start()
    again.h = api.h
    t = again.wait(tid)
    assert t["status"] == "completed" and len(sent("ace")) == 1


def test_restart_during_paid_request_does_not_repeat(start, api):
    fakes.state["eleven"] = "slow"
    tid = api.generate("eleven_music").json()["id"]
    end = time.time() + 5
    while not sent("eleven") and time.time() < end:
        time.sleep(0.02)
    start.stop(api)
    again = start()
    again.h = api.h
    t = again.wait(tid)
    assert t["status"] == "failed" and t["maybe_charged"] and "confira o histórico" in t["error"]
    assert len(sent("eleven")) == 1


def test_cancel_rules(env, start, fake_url):
    env.setenv("SONORA_MAX_CONCURRENT_GENERATIONS", "1")
    a = start().signup()
    a.configure("ace_step", base_url=f"{fake_url}/ace")
    a.configure("eleven_music", base_url=f"{fake_url}/eleven", api_key="chave-eleven")
    fakes.state["eleven"] = "slow"
    first, queued = (a.generate("eleven_music").json()["id"] for _ in range(2))
    a.wait(first, ("generating",))
    r = a.post(f"/generations/{first}/cancel")
    assert r.status_code == 409 and "créditos são consumidos" in r.json()["detail"]
    assert a.post(f"/generations/{queued}/cancel").json()["status"] == "cancelled"
    assert a.wait(first)["status"] == "completed"
    fakes.state["ready_after"] = 10**6
    tid = a.generate("ace_step").json()["id"]
    a.wait(tid, ("generating",))
    assert a.post(f"/generations/{tid}/cancel").json()["status"] == "cancelled"
    assert a.post(f"/generations/{tid}/cancel").status_code == 409
    assert len(sent("eleven")) == 1


def test_active_limit(api):
    fakes.state["ready_after"] = 10**6
    codes = [api.generate("ace_step").status_code for _ in range(4)]
    assert codes == [202, 202, 202, 429]


@pytest.mark.parametrize(("comp", "text"), [
    ({"lyrics": ""}, "Escreva a letra"), ({"duration_s": 5}, "de 10 a 600"), ({"genre": "", "vocals": []}, "Escolha um gênero"),
    ({"style_prompt": "cantada com a voz de Fulano"}, "não imita a voz"), ({"bpm": 999}, "bpm"), ({"duration_s": 900}, "duration_s"),
])
def test_validation(api, comp, text):
    r = api.generate("ace_step", comp)
    assert r.status_code == 422 and text in r.json()["detail"], r.text


def test_estimate(api):
    body = {"composition": COMP, "versions": 2}
    e = api.post("/generations/estimate", json=body | {"provider": "eleven_music"}).json()
    assert e["uses_credits"] and e["credits"] == 1800
    assert api.post("/generations/estimate", json=body | {"provider": "ace_step"}).json()["uses_credits"] is False
    assert not fakes.state["calls"]


def test_not_configured(start):
    a = start().signup()
    r = a.generate("eleven_music")
    assert r.status_code == 409 and "não está configurado" in r.json()["detail"]


def test_allocate_properties():
    import random
    rnd = random.Random(1)
    for _ in range(3000):
        n = rnd.randint(1, 30)
        w = [rnd.uniform(0.5, 32) for _ in range(n)]
        total = rnd.randint(3000, 600_000)
        try:
            out = allocate(w, total)
        except ProviderError:
            assert total < n * 3000 or total > n * 120_000
            continue
        assert sum(out) == total and all(3000 <= x <= 120_000 for x in out), (w, total, out)


def test_events_stream(api):
    """O fluxo é testado pelo registro interno: o cliente de testes não lê respostas infinitas."""
    from sonora.main import app
    q = app.state.runner.subscribe(api.get("/me").json()["id"])
    api.wait(api.generate("ace_step").json()["id"])
    seen = []
    while not q.empty():
        seen.append(q.get_nowait()["status"])
    assert seen[0] == "preparing" and seen[-1] == "completed" and "processing" in seen
