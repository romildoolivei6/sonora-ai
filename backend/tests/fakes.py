"""Servidores falsos dos provedores. Validam o pedido pelas regras da documentação oficial de cada um.

Servem para testar o contrato e as falhas. Não provam que os serviços reais geram música.
"""
import asyncio
import json
import os
import subprocess
import tempfile
import threading
import time
from pathlib import Path

import uvicorn
from fastapi import FastAPI, Request
from fastapi.responses import FileResponse, JSONResponse, Response

app = FastAPI()
state: dict = {}
DRAFT = {"title": "Férias do TI", "description": "Funk bem-humorado", "language": "pt", "genre": "Funk brasileiro", "mood": "Engraçado",
         "lyrics": "[Verso 1]\nO chamado tocou, eu já fui embora\nDesliguei o crachá, tô de férias agora\n\n[Refrão]\nReinicia aí, reinicia aí\nO analista de TI já não tá mais aqui", "vocals": ["Voz masculina"],
         "instruments": ["Percussão"], "bpm": 130, "key": "A minor", "style_prompt": "baile funk, comedic", "duration_s": 60}


def reset():
    state.clear()
    state.update(calls=[], polls=0, ready_after=int(os.environ.get("FAKE_POLLS", 1)), ace_fail=False, ace_key="", eleven="ok", llm=None)


reset()
_dir = Path(tempfile.mkdtemp())
TONE = _dir / "tom.mp3"
subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "lavfi", "-i", f"sine=frequency=440:beep_factor=4:duration={os.environ.get('FAKE_SECONDS', 5)}", "-b:a", "128k", str(TONE)], check=True)


def bad(msg):
    state["calls"].append(("INVÁLIDO", msg))
    return JSONResponse({"detail": msg}, 400)


def wrap(data):
    return {"data": data, "code": 200, "error": None, "timestamp": int(time.time() * 1000), "extra": None}


# --- ACE-Step (docs/en/API.md) ---
def ace_auth(r: Request):
    return not state["ace_key"] or r.headers.get("authorization") == f"Bearer {state['ace_key']}"


@app.get("/ace/health")
def ace_health():
    return wrap({"status": "ok", "service": "ACE-Step API", "version": "1.0"})


@app.get("/ace/v1/models")
def ace_models(request: Request):
    if not ace_auth(request):
        return JSONResponse({"detail": "unauthorized"}, 401)
    return wrap({"models": [{"name": "acestep-v15-turbo", "is_default": True}], "default_model": "acestep-v15-turbo"})


@app.get("/ace/v1/stats")
def ace_stats():
    return wrap({"jobs": {"total": 1, "queued": 0, "running": 0, "succeeded": 1, "failed": 0}, "queue_size": 0})


@app.post("/ace/release_task")
async def ace_release(request: Request):
    if not ace_auth(request):
        return JSONResponse({"detail": "unauthorized"}, 401)
    b = await request.json()
    allowed = {"prompt", "lyrics", "vocal_language", "audio_duration", "batch_size", "audio_format", "thinking", "inference_steps", "bpm", "key_scale",
               "time_signature", "seed", "use_random_seed", "model"}
    if extra := set(b) - allowed:
        return bad(f"campos fora da documentação: {extra}")
    if not (10 <= b["audio_duration"] <= 600 and 1 <= b["batch_size"] <= 8 and 1 <= b["inference_steps"] <= 20):
        return bad("limites")
    if "bpm" in b and not 30 <= b["bpm"] <= 300 or b.get("time_signature", "4") not in ("2", "3", "4", "6"):
        return bad("bpm ou compasso")
    if b["audio_format"] not in ("flac", "mp3", "opus", "aac", "wav", "wav32"):
        return bad("formato")
    state["calls"].append(("ace", b))
    state["batch"] = b["batch_size"]
    state["polls"] = 0
    return wrap({"task_id": "ace-1", "status": "queued", "queue_position": 1})


@app.post("/ace/query_result")
async def ace_query(request: Request):
    assert (await request.json())["task_id_list"] == ["ace-1"]
    state["polls"] += 1
    if state["ace_fail"]:
        return wrap([{"task_id": "ace-1", "status": 2, "result": json.dumps([{"file": "", "status": 2, "error": "CUDA out of memory"}])}])
    if state["polls"] < state["ready_after"]:
        return wrap([{"task_id": "ace-1", "status": 0, "result": "[]"}])
    items = [{"file": f"/ace/v1/audio?path=%2Ftmp%2F{i}.mp3", "wave": "", "status": 1, "metas": {"bpm": 130}, "seed_value": "42", "dit_model": "acestep-v15-turbo"}
             for i in range(state["batch"])]
    return wrap([{"task_id": "ace-1", "status": 1, "result": json.dumps(items)}])


@app.get("/ace/v1/audio")
def ace_audio(path: str):
    return FileResponse(TONE)


# --- ElevenLabs (api-reference/music/compose) ---
@app.get("/eleven/v1/user/subscription")
def sub(request: Request):
    if request.headers.get("xi-api-key") != "chave-eleven":
        return JSONResponse({"detail": {"status": "invalid_api_key"}}, 401)
    return {"tier": "creator", "character_count": 1000, "character_limit": 121000, "status": "active"}


@app.post("/eleven/v1/music")
async def music(request: Request):
    b = await request.json()
    if ("prompt" in b) == ("composition_plan" in b):
        return bad("prompt e composition_plan são exclusivos")
    if b["model_id"] not in ("music_v2", "music_v2_5"):
        return bad("modelo")
    chunks = b["composition_plan"]["chunks"]
    if not 1 <= len(chunks) <= 30 or not 3000 <= sum(c["duration_ms"] for c in chunks) <= 600_000:
        return bad("plano")
    for c in chunks:
        lines = c["text"].split("\n")
        if not 3000 <= c["duration_ms"] <= 120_000 or len(lines) > 31 or any(len(x) > 200 for x in lines) or not c["positive_styles"]:
            return bad(f"bloco {c}")
        if len(c["positive_styles"]) > 50 or len(c["negative_styles"]) > 50:
            return bad("estilos")
    state["calls"].append(("eleven", b))
    mode = state["eleven"] if isinstance(state["eleven"], str) else state["eleven"].pop(0)
    if mode == "bad":
        return JSONResponse({"detail": {"status": "bad_composition_plan", "message": "copyright"}}, 400)
    if mode == "quota":
        return JSONResponse({"detail": {"status": "quota_exceeded"}}, 401)
    if mode == "500":
        return JSONResponse({"detail": "x"}, 500)
    if mode == "slow":
        await asyncio.sleep(3)
    return Response(TONE.read_bytes(), media_type="audio/mpeg", headers={"song-id": "s1"})


# --- assistentes ---
def answer(body):
    state["calls"].append(("llm", body))
    if isinstance(state["llm"], list):
        return state["llm"].pop(0)
    return state["llm"] if state["llm"] is not None else json.dumps({"reply": "Fiz uma primeira versão.", "draft": DRAFT}, ensure_ascii=False)


@app.get("/openai/models")
@app.get("/anthropic/models")
def models(request: Request):
    if not (request.headers.get("authorization") == "Bearer chave" or request.headers.get("x-api-key") == "chave"):
        return JSONResponse({"error": "x"}, 401)
    return {"data": [{"id": "modelo-a"}, {"id": "imagem-image-1"}]}


@app.post("/openai/chat/completions")
async def openai_chat(request: Request):
    b = await request.json()
    return {"choices": [{"message": {"role": "assistant", "content": answer(b)}}]}


@app.post("/anthropic/messages")
async def anthropic(request: Request):
    b = await request.json()
    assert request.headers["anthropic-version"] and b["max_tokens"] and b["messages"][0]["role"] == "user"
    return {"content": [{"type": "text", "text": answer(b)}]}


@app.get("/gemini/models")
def gemini_models():
    return {"models": [{"name": "models/modelo-g", "supportedGenerationMethods": ["generateContent"]}, {"name": "models/embed", "supportedGenerationMethods": ["embedContent"]}]}


@app.post("/gemini/models/{rest:path}")
async def gemini(rest: str, request: Request):
    assert rest == "modelo-g:generateContent" and request.headers["x-goog-api-key"] == "chave"
    b = await request.json()
    assert all(c["role"] in ("user", "model") for c in b["contents"])
    return {"candidates": [{"content": {"parts": [{"text": answer(b)}]}}]}


@app.get("/ollama/api/tags")
def tags():
    return {"models": [{"name": "qwen:3b"}]}


@app.post("/ollama/api/chat")
async def ollama(request: Request):
    b = await request.json()
    assert b["stream"] is False and isinstance(b.get("format", {}), dict)
    return {"message": {"role": "assistant", "content": answer(b)}}


@app.post("/openai/images/generations")
async def images(request: Request):
    import base64
    import io

    from PIL import Image
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), "purple").save(buf, "PNG")
    return {"data": [{"b64_json": base64.b64encode(buf.getvalue()).decode()}]}


def serve() -> str:
    server = uvicorn.Server(uvicorn.Config(app, port=0, log_level="error"))
    threading.Thread(target=server.run, daemon=True).start()
    while not server.started:
        time.sleep(0.02)
    return f"http://127.0.0.1:{server.servers[0].sockets[0].getsockname()[1]}"
