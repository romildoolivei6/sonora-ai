import io
import json
import subprocess

import fakes
import pytest
from conftest import COMP
from mutagen.id3 import ID3
from mutagen.mp4 import MP4
from PIL import Image

from sonora.assistant import clean_draft, clean_lyrics, parse_json
from sonora.music import lyrics_for_engine
from sonora.schemas import Composition

LLMS = {"openai_compat": ("openai", "chave", "modelo-a"), "anthropic": ("anthropic", "chave", "modelo-a"),
        "gemini": ("gemini", "chave", "modelo-g"), "ollama": ("ollama", None, "qwen:3b"), "openai": ("openai", "chave", "modelo-a")}


@pytest.mark.parametrize("pid", LLMS)
def test_chat_with_each_assistant(api, fake_url, pid):
    path, key, model = LLMS[pid]
    api.configure(pid, base_url=f"{fake_url}/{path}", model=model, **({"api_key": key} if key else {}))
    check = api.post(f"/providers/{pid}/test").json()
    assert check["ok"] and model in check["models"], check
    r = api.post("/assistant/chat", json={"provider": pid, "messages": [{"role": "assistant", "content": "Oi"}, {"role": "user", "content": "Funk de TI"}]})
    assert r.status_code == 200, r.text
    d = r.json()
    assert d["reply"] == "Fiz uma primeira versão." and d["draft"]["genre"] == "Funk brasileiro" and d["draft"]["bpm"] == 130


def test_chat_keeps_draft_context(api, fake_url):
    api.configure("ollama", base_url=f"{fake_url}/ollama", model="qwen:3b")
    fakes.state["llm"] = json.dumps({"reply": "Mudei o título.", "draft": {"title": "Outro"}})
    r = api.post("/assistant/chat", json={"provider": "ollama", "messages": [{"role": "user", "content": "Mude o título"}], "draft": COMP}).json()
    assert r["draft"]["title"] == "Outro" and r["draft"]["lyrics"] == COMP["lyrics"]
    assert "Férias do TI" in fakes.state["calls"][-1][1]["messages"][0]["content"]


def test_chat_survives_bad_model_output(api, fake_url):
    api.configure("ollama", base_url=f"{fake_url}/ollama", model="qwen:3b")
    for text, reply in (("Só texto solto", "Só texto solto"), ('{"reply": "oi", "draft": null}', "oi"), ('{"reply": "", "draft": {}}', "Não entendi")):
        fakes.state["llm"] = text
        r = api.post("/assistant/chat", json={"provider": "ollama", "messages": [{"role": "user", "content": "x"}]}).json()
        assert reply in r["reply"] and r["draft"] is None


def test_lyrics_actions(api, fake_url):
    api.configure("ollama", base_url=f"{fake_url}/ollama", model="qwen:3b")
    call = lambda **k: api.post("/lyrics", json={"provider": "ollama", "composition": COMP} | k)  # noqa: E731
    fakes.state["llm"] = '{"titles": ["A", "B"]}'
    assert call(action="title").json() == {"titles": ["A", "B"]}
    fakes.state["llm"] = '```json\n{"lyrics": "[Refrão]\na\nb\nc\nd"}\n```'
    assert call(action="chorus").json() == {"lyrics": "[Refrão]\na\nb\nc\nd"}
    fakes.state["llm"] = "Não posso ajudar."
    assert call(action="improve").status_code == 502
    assert call(action="rewrite").status_code == 502
    assert call(action="rewrite", selection="verso").json()["lyrics"]


def test_assistant_needs_model(api, fake_url):
    api.configure("ollama", base_url=f"{fake_url}/ollama")
    r = api.post("/assistant/chat", json={"provider": "ollama", "messages": [{"role": "user", "content": "x"}]})
    assert r.status_code == 409 and "Escolha o modelo" in r.json()["detail"]


def test_parsing_helpers():
    assert parse_json('blá {"a": 1} fim') == {"a": 1} and parse_json("nada") is None and parse_json("[1]") is None
    c = clean_draft({"bpm": "128 bpm", "duration_s": 9999, "vocals": "Voz feminina, Coral", "language": "klingon", "energy": 3}, Composition(language="es"))
    assert (c.bpm, c.duration_s, c.vocals, c.language, c.energy) == (128, 600, ["Voz feminina", "Coral"], "es", "")
    assert lyrics_for_engine("solta\n[Pré-Refrão]\na\n[REFRÃO 2]\nb\n[Encerramento]\nc") == "[Verse]\nsolta\n\n[Pre-Chorus]\na\n\n[Chorus 2]\nb\n\n[Outro]\nc"


def test_clean_lyrics_accepts_common_formats():
    want = "[Verso 1]\na\nb\n\n[Refrão]\nc\nd"
    for text in ("**Verso 1**\na\nb\n\n**Refrão:**\nc\nd", "Claro! Aqui está a letra:\n\nVerso 1:\na\nb\n\nRefrão\nc\nd", "[Verso 1]\na\nb\n[Refrão]\nc\nd", json.dumps({"lyrics": want})):
        assert clean_lyrics(text) == want, text
    assert clean_lyrics("O refrão da minha vida\nVerso") == "O refrão da minha vida\n\n[Verso]"


def cover_bytes(size=(1600, 1200)):
    buf = io.BytesIO()
    img = Image.new("RGB", size, "orange")
    exif = Image.Exif()
    exif[0x010F] = "MarcaDoCelular"
    img.save(buf, "JPEG", exif=exif)
    return buf.getvalue()


def test_export_formats_metadata_and_cover(api, tmp_path):
    sid = api.wait(api.generate("ace_step").json()["id"])["songs"][0]["id"]
    assert api.put(f"/songs/{sid}/cover", files={"file": ("c.jpg", cover_bytes())}).status_code == 204
    cover = api.get(f"/songs/{sid}/cover").content
    assert Image.open(io.BytesIO(cover)).size == (1200, 1200) and b"MarcaDoCelular" not in cover
    assert api.patch(f"/songs/{sid}", json={"title": "Férias: do TI/2"}).json()["title"] == "Férias: do TI/2"
    for fmt, codec, ext in (("mp3", "mp3", "mp3"), ("wav", "pcm_s16le", "wav"), ("aac", "aac", "m4a")):
        r = api.get(f"/songs/{sid}/export", params={"format": fmt})
        assert r.status_code == 200 and "F%C3%A9rias%20do%20TI2" in r.headers["content-disposition"], r.headers
        f = tmp_path / f"x.{ext}"
        f.write_bytes(r.content)
        got = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a", "-show_entries", "stream=codec_name:format=duration", "-of", "csv=p=0", str(f)], capture_output=True, text=True).stdout.split()
        assert got[0] == codec and 4.9 < float(got[1]) < 5.2
        if fmt == "mp3":
            t = ID3(f)
            assert t["TIT2"].text == ["Férias: do TI/2"] and t.getall("APIC") and "inteligência artificial" in str(t.getall("COMM") + t.getall("TXXX"))
        if fmt == "aac":
            t = MP4(f)
            assert t["\xa9nam"] == ["Férias: do TI/2"] and t["covr"]
    assert api.get(f"/songs/{sid}/export", params={"format": "exe"}).status_code == 422
    assert not list((tmp_path / "dados" / "tmp").iterdir())


def test_bad_cover_is_refused(api):
    sid = api.wait(api.generate("ace_step").json()["id"])["songs"][0]["id"]
    assert api.put(f"/songs/{sid}/cover", files={"file": ("c.jpg", b"<svg/>")}).status_code == 422


def test_ai_cover(api, fake_url):
    assert api.post("/covers", json={"provider": "openai_images", "prompt": "praia"}).status_code == 409
    api.configure("openai_images", base_url=f"{fake_url}/openai", api_key="chave")
    r = api.post("/covers", json={"provider": "openai_images", "prompt": "praia à noite"})
    assert r.status_code == 200 and Image.open(io.BytesIO(r.content)).format == "JPEG"


def test_delete_song(api):
    sid = api.wait(api.generate("ace_step").json()["id"])["songs"][0]["id"]
    assert len(api.get("/library").json()) == 1
    assert api.delete(f"/songs/{sid}").status_code == 204
    assert api.get(f"/songs/{sid}/audio").status_code == 404 and api.get("/library").json() == []


def test_projects_keep_the_newest(api):
    pid = "22222222-2222-4222-8222-222222222222"
    save = lambda title, at, **k: api.put(f"/projects/{pid}", json={"title": title, "updated_at": at, "data": {"x": title}} | k).json()  # noqa: E731
    assert save("A", 100)["title"] == "A"
    assert save("velho", 50)["title"] == "A"
    assert save("B", 200)["title"] == "B"
    assert api.get("/projects", params={"since": 200}).json() == []
    save("B", 300, deleted=True)
    assert api.get("/projects").json()[0]["deleted"] is True
    assert api.put("/projects/../x", json={"title": "x", "updated_at": 1}).status_code in (404, 405)


def test_paths_cannot_escape(api):
    for sid in ("..%2F..%2Fsonora.db", "%2e%2e%2fsonora.db"):
        assert api.get(f"/songs/{sid}/audio").status_code == 404


def test_chat_rewrites_when_model_copies_the_instructions(api, fake_url):
    """Resposta real do qwen2.5:3b: a instrução voltou no lugar da letra."""
    api.configure("ollama", base_url=f"{fake_url}/ollama", model="qwen:3b")
    bad = json.dumps({"reply": "Ok", "draft": {"title": "T", "genre": "Pop", "lyrics": "Conteúdo da letra em linhas separadas como [Introdução], [Verso 1], [Refrão]."}})
    good = "[Verso 1]\nUm\nDois\n\n[Refrão]\nTrês\nQuatro"
    ask = lambda **k: api.post("/assistant/chat", json={"provider": "ollama", "messages": [{"role": "user", "content": "Crie"}]} | k).json()["draft"]  # noqa: E731
    fakes.state["llm"] = [bad, json.dumps({"lyrics": good})]
    assert ask()["lyrics"] == good
    fakes.state["llm"] = [bad, "sem formato"]
    assert ask()["lyrics"] == ""
    fakes.state["llm"] = [bad, "sem formato"]
    assert ask(draft=COMP | {"lyrics": good})["lyrics"] == good
    fakes.state["llm"] = [json.dumps({"reply": "Ok", "draft": {"title": "Novo"}})]
    assert ask(draft=COMP)["lyrics"] == COMP["lyrics"]
