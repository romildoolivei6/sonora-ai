import asyncio
import io
import json
import logging
import re
import secrets
import shutil
import time
from contextlib import asynccontextmanager
from pathlib import Path

import httpx
from fastapi import Depends, FastAPI, File, HTTPException, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse, Response, StreamingResponse
from PIL import Image, UnidentifiedImageError
from sqlalchemy import delete, func, select, text
from starlette.background import BackgroundTask

from . import __version__, assistant, policy
from .config import settings
from .db import Project, ProviderConfig, Song, Task, User, new_id, session
from .music import is_instrumental, lyrics_for_engine
from .providers import ALL, ProviderError, explain, load
from .providers.audio import EXT, FORMATS
from .runner import ACTIVE, Runner, song_view, task_view
from .schemas import ChatIn, Composition, CoverIn, EstimateIn, GenerateIn, LoginIn, LyricsIn, PasswordIn, ProjectIn, ProviderIn, Refresh, Setup, SongPatch
from .security import admin_user, bearer, check_password, client_ip, current_user, digest, encrypt, hash_password, limiter, open_login, renew_login

log = logging.getLogger("sonora")
Image.MAX_IMAGE_PIXELS = 50_000_000


@asynccontextmanager
async def lifespan(app: FastAPI):
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    logging.getLogger("httpx").setLevel(logging.WARNING)  # o padrão registra URLs completas
    cfg = settings()
    _ = cfg.fernet_key
    for f in (cfg.data_dir / "tmp").iterdir():
        f.unlink(missing_ok=True)
    with session() as s:
        if not s.scalar(select(func.count()).select_from(User)):
            log.info("Servidor sem conta. Código de instalação: %s", cfg.effective_setup_code)
    app.state.runner = Runner()
    app.state.runner.resume_all()
    yield
    await app.state.runner.stop()


app = FastAPI(title="Sonora AI", version=__version__, lifespan=lifespan,
              description="Servidor do aplicativo Sonora AI. As mensagens de erro vêm prontas para mostrar à pessoa, no campo `detail`.")


@app.middleware("http")
async def _headers(request: Request, call_next):
    size = request.headers.get("content-length", "0")
    if size.isdigit() and int(size) > 12_000_000:
        return JSONResponse({"detail": "Arquivo grande demais."}, 413)
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers.setdefault("Cache-Control", "no-store")
    return response


@app.exception_handler(RequestValidationError)
async def _invalid(_, exc: RequestValidationError):
    first = exc.errors()[0]
    where = ".".join(str(x) for x in first["loc"][1:])
    return JSONResponse({"detail": f"Campo inválido: {where or 'pedido'}. {first['msg'].removeprefix('Value error, ')}"}, 422)


@app.exception_handler(ProviderError)
async def _provider(_, exc: ProviderError):
    return JSONResponse({"detail": exc.message, "retryable": exc.retryable}, 502)


def runner(request: Request) -> Runner:
    return request.app.state.runner


# --- servidor -----------------------------------------------------------------
@app.get("/health", tags=["Servidor"])
def health():
    with session() as s:
        s.execute(text("select 1"))
        empty = not s.scalar(select(func.count()).select_from(User))
    return {"status": "ok", "service": "sonora-ai", "version": __version__, "needs_setup": empty,
            "allow_registration": settings().allow_registration or empty}


@app.get("/diagnostics", tags=["Servidor"])
async def diagnostics(user: User = Depends(admin_user)):
    disk = shutil.disk_usage(settings().data_dir)
    with session() as s:
        counts = {name: s.scalar(select(func.count()).select_from(m)) for name, m in (("users", User), ("songs", Song), ("projects", Project))}
        active = s.scalar(select(func.count()).select_from(Task).where(Task.status.in_(ACTIVE)))
    return {"version": __version__, "database": settings().db_url.split(":")[0], "ffmpeg": load("ffmpeg")[0].configured,
            "disk_free_mb": disk.free // 2**20, "active_tasks": active, **counts}


# --- conta --------------------------------------------------------------------
@app.post("/auth/register", tags=["Conta"], status_code=201)
def register(body: Setup, request: Request):
    limiter.check(f"auth:{client_ip(request)}", 10, 60)
    with session() as s:
        first = not s.scalar(select(func.count()).select_from(User))
        if first and not secrets.compare_digest(body.setup_code.strip().upper().encode(), settings().effective_setup_code.upper().encode()):
            raise HTTPException(403, "Código de instalação incorreto. Ele aparece no registro do servidor na primeira execução.")
        if not first and not settings().allow_registration:
            raise HTTPException(403, "Este servidor não aceita novas contas.")
        if s.scalar(select(User).where(User.email == body.email)):
            raise HTTPException(409, "Já existe uma conta com este e-mail.")
        user = User(email=body.email, name=body.name, password_hash=hash_password(body.password), is_admin=first)
        s.add(user)
    return open_login(user)


@app.post("/auth/login", tags=["Conta"])
def login(body: LoginIn, request: Request):
    limiter.check(f"auth:{client_ip(request)}", 10, 60)
    limiter.check(f"auth:{body.email}", 20, 600)
    with session() as s:
        user = s.scalar(select(User).where(User.email == body.email))
    if not check_password(user.password_hash if user else None, body.password):
        raise HTTPException(401, "E-mail ou senha incorretos.")
    return open_login(user)


@app.post("/auth/refresh", tags=["Conta"])
def refresh(body: Refresh, request: Request):
    limiter.check(f"refresh:{client_ip(request)}", 60, 60)
    return renew_login(body.refresh_token)


@app.post("/auth/logout", tags=["Conta"], status_code=204)
def logout(token: str = Depends(bearer), user: User = Depends(current_user)):
    from .db import Login
    with session() as s:
        s.execute(delete(Login).where(Login.access_hash == digest(token)))


@app.get("/me", tags=["Conta"])
def me(user: User = Depends(current_user)):
    return {"id": user.id, "name": user.name, "email": user.email, "is_admin": user.is_admin}


@app.post("/me/delete", tags=["Conta"], status_code=204)
def delete_me(body: PasswordIn, request: Request, user: User = Depends(current_user)):
    """Apaga a conta, as músicas, as capas, os projetos e as tarefas da pessoa."""
    limiter.check(f"auth:{client_ip(request)}", 10, 60)
    if not check_password(user.password_hash, body.password):
        raise HTTPException(403, "Senha incorreta.")
    with session() as s:
        if user.is_admin and s.scalar(select(func.count()).select_from(User)) > 1:
            raise HTTPException(409, "O administrador só pode apagar a conta depois das outras contas do servidor.")
        for t in s.scalars(select(Task).where(Task.user_id == user.id)):
            if job := runner(request).jobs.get(t.id):
                job.get_loop().call_soon_threadsafe(job.cancel)
        s.delete(s.get(User, user.id))
    for kind in ("audio", "covers"):
        shutil.rmtree(settings().data_dir / kind / user.id, ignore_errors=True)


# --- provedores ---------------------------------------------------------------
def provider_view(pid: str, admin: bool) -> dict:
    p, enabled = load(pid)
    out = {"id": p.id, "category": p.category, "name": p.name, "configured": p.configured, "enabled": enabled, "paid": p.paid,
           "needs_key": p.needs_key, "needs_url": p.needs_url, "model": p.config.model, "help_url": p.help_url, "capabilities": p.capabilities()}
    if admin:
        out |= {"base_url": p.config.base_url, "has_key": bool(p.config.api_key), "options": p.config.options}
    return out


@app.get("/providers", tags=["Provedores"])
def providers(user: User = Depends(current_user)):
    return [provider_view(pid, user.is_admin) for pid in ALL]


@app.put("/providers/{pid}", tags=["Provedores"])
def configure(pid: str, body: ProviderIn, user: User = Depends(admin_user)):
    if pid not in ALL or pid == "ffmpeg":
        raise HTTPException(404, "Provedor desconhecido.")
    old, _ = load(pid)
    with session() as s:
        row = s.get(ProviderConfig, pid) or ProviderConfig(id=pid, base_url="", api_key_enc="", model="", options={}, enabled=True)
        s.add(row)
        # Trocar o endereço sem reenviar a chave a mandaria para outro servidor.
        if body.base_url is not None and body.base_url.rstrip("/") != old.config.base_url.rstrip("/") and old.config.api_key and body.api_key is None:
            raise HTTPException(409, "Para mudar o endereço, informe a chave de novo.")
        for k in ("base_url", "model", "options", "enabled"):
            if (v := getattr(body, k)) is not None:
                setattr(row, k, v)
        if body.api_key is not None:
            row.api_key_enc = encrypt(body.api_key)
    return provider_view(pid, True)


@app.post("/providers/{pid}/test", tags=["Provedores"])
async def test_provider(pid: str, user: User = Depends(current_user)):
    """Consulta o provedor de verdade. Não gera nada nem consome créditos."""
    if pid not in ALL:
        raise HTTPException(404, "Provedor desconhecido.")
    limiter.check(f"test:{user.id}", 40, 60)
    p, enabled = load(pid)
    if not p.configured or not enabled:
        return {"ok": False, "detail": "Ainda não configurado neste servidor.", "models": [], "extra": {}}
    try:
        r = await p.check()
        return {"ok": r.ok, "detail": r.detail, "models": r.models, "extra": r.extra}
    except (httpx.HTTPError, httpx.InvalidURL, ProviderError, ValueError, KeyError, AttributeError, TypeError) as e:
        return {"ok": False, "detail": explain(e, p.name), "models": [], "extra": {}}


def ready(pid: str, category: str):
    p, enabled = load(pid) if pid in ALL else (None, False)
    if not p or p.category != category:
        raise HTTPException(404, "Provedor desconhecido.")
    if not p.configured or not enabled:
        raise HTTPException(409, f"O {p.name} ainda não está configurado neste servidor.")
    if category == "lyrics" and not p.config.model:
        raise HTTPException(409, f"Escolha o modelo do {p.name} em Configurações > Inteligência artificial.")
    return p


async def call(p, coro):
    try:
        return await coro
    except ProviderError:
        raise
    except (httpx.HTTPError, httpx.InvalidURL, ValueError, KeyError, IndexError, TypeError, AttributeError) as e:
        raise ProviderError(explain(e, p.name)) from e


# --- assistente ---------------------------------------------------------------
@app.post("/assistant/chat", tags=["Letras"])
async def chat(body: ChatIn, user: User = Depends(current_user)):
    limiter.check(f"ai:{user.id}", 30, 60)
    p = ready(body.provider, "lyrics")
    return await call(p, assistant.chat(p, [m.model_dump() for m in body.messages], body.draft))


@app.post("/lyrics", tags=["Letras"])
async def lyrics(body: LyricsIn, user: User = Depends(current_user)):
    limiter.check(f"ai:{user.id}", 30, 60)
    p = ready(body.provider, "lyrics")
    return await call(p, assistant.lyrics(p, body.action, body.composition, body.selection, body.instruction))


# --- projetos -----------------------------------------------------------------
@app.get("/projects", tags=["Projetos"])
def list_projects(since: int = 0, user: User = Depends(current_user)):
    with session() as s:
        rows = s.scalars(select(Project).where(Project.user_id == user.id, Project.updated_at > since))
        return [{"id": p.id, "title": p.title, "data": p.data, "updated_at": p.updated_at, "deleted": p.deleted} for p in rows]


@app.put("/projects/{pid}", tags=["Projetos"])
def save_project(pid: str, body: ProjectIn, user: User = Depends(current_user)):
    """Cria ou atualiza. Se o servidor já tiver uma versão mais nova, ela é mantida e devolvida."""
    if not re.fullmatch(r"[0-9a-f-]{36}", pid):
        raise HTTPException(422, "Identificador inválido.")
    if len(json.dumps(body.data)) > 400_000:
        raise HTTPException(413, "O projeto ficou grande demais para sincronizar.")
    with session() as s:
        p = s.get(Project, pid)
        if p and p.user_id != user.id:
            raise HTTPException(404, "Projeto não encontrado.")
        if not p:
            p = Project(id=pid, user_id=user.id, updated_at=-1, title="", data={}, deleted=False)
            s.add(p)
        if body.updated_at >= p.updated_at:
            p.title, p.data, p.updated_at, p.deleted = body.title, {} if body.deleted else body.data, body.updated_at, body.deleted
        return {"id": p.id, "title": p.title, "data": p.data, "updated_at": p.updated_at, "deleted": p.deleted}


# --- geração ------------------------------------------------------------------
def validate(p, comp: Composition, versions: int) -> dict:
    caps, req = p.capabilities(), comp.model_dump() | {"versions": versions}
    if policy.voice_imitation(comp.description, comp.theme, comp.style_prompt, comp.production, *comp.vocals, comp.genre, comp.subgenre):
        raise HTTPException(422, policy.MESSAGE)
    lo, hi = caps["duration"]["min"], caps["duration"]["max"]
    if not lo <= comp.duration_s <= hi:
        raise HTTPException(422, f"O {p.name} aceita de {lo} a {hi} segundos.")
    if versions > caps["max_versions"]:
        raise HTTPException(422, f"O {p.name} aceita até {caps['max_versions']} versões por vez.")
    if not is_instrumental(req) and not lyrics_for_engine(comp.lyrics).strip():
        raise HTTPException(422, "Escreva a letra ou escolha a opção Sem vocais.")
    if not any((comp.genre, comp.subgenre, comp.style_prompt, comp.mood, comp.instruments)):
        raise HTTPException(422, "Escolha um gênero ou descreva o estilo.")
    if hasattr(p, "payload"):
        try:
            p.payload(req)  # pega erros de estrutura antes de entrar na fila
        except ProviderError as e:
            raise HTTPException(422, e.message) from e
    return req


@app.post("/generations/estimate", tags=["Geração"])
def estimate(body: EstimateIn, user: User = Depends(current_user)):
    p = ready(body.provider, "music")
    return p.estimate(validate(p, body.composition, body.versions))


@app.post("/generations", tags=["Geração"], status_code=202)
async def generate(body: GenerateIn, request: Request, user: User = Depends(current_user)):
    tid = str(body.id)
    with session() as s:
        if t := s.get(Task, tid):  # reenvio do mesmo pedido: devolve a tarefa existente
            if t.user_id != user.id:
                raise HTTPException(409, "Identificador já usado.")
            return task_view(t)
    p = ready(body.provider, "music")
    req = validate(p, body.composition, body.versions)
    with session() as s:
        active = s.scalar(select(func.count()).select_from(Task).where(Task.user_id == user.id, Task.status.in_(ACTIVE)))
        if active >= settings().max_active_per_user:
            raise HTTPException(429, f"Você já tem {active} músicas em andamento. Espere uma terminar.")
        limiter.check(f"gen:{user.id}", settings().generations_per_hour, 3600)
        t = Task(id=tid, user_id=user.id, project_id=body.project_id, provider=p.id, model=p.config.model, request=req, watch_token=secrets.token_urlsafe(24),
                 external={})
        s.add(t)
    runner(request).start(tid)
    return task_view(t)


def own_task(tid: str, user: User) -> Task:
    with session() as s:
        t = s.get(Task, tid)
    if not t or t.user_id != user.id:
        raise HTTPException(404, "Tarefa não encontrada.")
    return t


@app.get("/generations", tags=["Geração"])
def list_tasks(limit: int = 50, user: User = Depends(current_user)):
    with session() as s:
        rows = list(s.scalars(select(Task).where(Task.user_id == user.id).order_by(Task.created_at.desc()).limit(min(max(limit, 1), 200))))
    return [task_view(t) for t in rows]


@app.get("/generations/{tid}", tags=["Geração"])
def get_task(tid: str, user: User = Depends(current_user)):
    return task_view(own_task(tid, user))


@app.post("/generations/{tid}/cancel", tags=["Geração"])
async def cancel(tid: str, request: Request, user: User = Depends(current_user)):
    t = own_task(tid, user)
    caps = load(t.provider)[0].capabilities()
    if not runner(request).cancel(tid, caps["cancel"]):
        raise HTTPException(409, caps["reasons"].get("cancel", "") if t.status in ACTIVE else "Esta tarefa já terminou.")
    return task_view(own_task(tid, user))


@app.get("/watch/{token}", tags=["Geração"])
def watch(token: str, request: Request):
    """Estado de uma única tarefa, sem login. Usado pelo aviso em segundo plano do Android."""
    limiter.check(f"watch:{client_ip(request)}", 120, 60)
    with session() as s:
        t = s.scalar(select(Task).where(Task.watch_token == token))
    if not t:
        raise HTTPException(404, "Tarefa não encontrada.")
    return {"status": t.status, "title": t.request.get("title") or "Sua música", "finished": t.status not in ACTIVE}


@app.get("/events", tags=["Geração"])
async def events(request: Request, user: User = Depends(current_user)):
    """Atualizações das tarefas em tempo real (Server-Sent Events)."""
    q = runner(request).subscribe(user.id)

    async def stream():
        try:
            yield "retry: 3000\n\n"
            while not await request.is_disconnected():
                try:
                    yield f"event: task\ndata: {json.dumps(await asyncio.wait_for(q.get(), 15), ensure_ascii=False)}\n\n"
                except TimeoutError:
                    yield ": ping\n\n"
        finally:
            runner(request).unsubscribe(user.id, q)

    return StreamingResponse(stream(), media_type="text/event-stream", headers={"X-Accel-Buffering": "no"})


# --- biblioteca ---------------------------------------------------------------
def own_song(sid: str, user: User) -> Song:
    with session() as s:
        x = s.get(Song, sid)
    if not x or x.user_id != user.id:
        raise HTTPException(404, "Música não encontrada.")
    return x


def audio_path(x: Song) -> Path:
    path = settings().data_dir / "audio" / x.file
    if not path.is_file():
        raise HTTPException(410, "O arquivo desta música não está mais no servidor.")
    return path


def cover_path(x: Song) -> Path:
    return settings().data_dir / "covers" / x.user_id / f"{x.id}.jpg"


@app.get("/library", tags=["Biblioteca"])
def library(user: User = Depends(current_user)):
    with session() as s:
        return [song_view(x) for x in s.scalars(select(Song).where(Song.user_id == user.id).order_by(Song.created_at.desc()))]


@app.patch("/songs/{sid}", tags=["Biblioteca"])
def rename(sid: str, body: SongPatch, user: User = Depends(current_user)):
    own_song(sid, user)
    with session() as s:
        x = s.get(Song, sid)
        x.title = body.title
    return song_view(x)


@app.delete("/songs/{sid}", tags=["Biblioteca"], status_code=204)
def delete_song(sid: str, user: User = Depends(current_user)):
    x = own_song(sid, user)
    with session() as s:
        s.delete(s.get(Song, sid))
    (settings().data_dir / "audio" / x.file).unlink(missing_ok=True)
    cover_path(x).unlink(missing_ok=True)


@app.get("/songs/{sid}/audio", tags=["Biblioteca"])
def audio(sid: str, user: User = Depends(current_user)):
    x = own_song(sid, user)
    return FileResponse(audio_path(x), media_type={"mp3": "audio/mpeg", "wav": "audio/wav", "flac": "audio/flac"}.get(x.format, "application/octet-stream"))


def filename(title: str, ext: str) -> str:
    return (re.sub(r"[^\w \-.]", "", title).strip()[:80] or "musica") + f".{ext}"


@app.get("/songs/{sid}/export", tags=["Biblioteca"])
async def export(sid: str, format: str = "mp3", user: User = Depends(current_user)):
    """Converte com FFmpeg e grava título, letra e capa quando o formato permite."""
    if format not in FORMATS:
        raise HTTPException(422, "Formato inválido. Use mp3, wav ou aac.")
    limiter.check(f"export:{user.id}", 20, 60)
    x = own_song(sid, user)
    src, out = audio_path(x), settings().data_dir / "tmp" / f"{new_id()}.{EXT[format]}"
    cover = cover_path(x)
    tags = {"title": x.title, "artist": user.name, "genre": x.genre, "album": "Sonora AI", "comment": "Criada com inteligência artificial no Sonora AI",
            "lyrics": x.lyrics, "date": time.strftime("%Y", time.localtime(x.created_at / 1000))}
    try:
        await load("ffmpeg")[0].convert(src, out, format, tags, cover if x.has_cover and cover.is_file() else None)
    except ProviderError:
        out.unlink(missing_ok=True)
        raise
    return FileResponse(out, media_type=FORMATS[format][0], filename=filename(x.title, EXT[format]),
                        background=BackgroundTask(lambda: out.unlink(missing_ok=True)))


# --- capas --------------------------------------------------------------------
def to_jpeg(data: bytes) -> bytes:
    """Recria a imagem: valida o conteúdo e remove localização e outros metadados da foto."""
    try:
        img = Image.open(io.BytesIO(data))
        img = img.convert("RGB")
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError):
        raise HTTPException(422, "O arquivo não é uma imagem válida.") from None
    side = min(img.size)
    left, top = (img.width - side) // 2, (img.height - side) // 2
    img = img.crop((left, top, left + side, top + side))
    if side > 1500:
        img = img.resize((1500, 1500), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    img.save(buf, "JPEG", quality=90)
    return buf.getvalue()


@app.put("/songs/{sid}/cover", tags=["Capas"], status_code=204)
def put_cover(sid: str, file: UploadFile = File(), user: User = Depends(current_user)):
    x = own_song(sid, user)
    data = to_jpeg(file.file.read(10_000_001)[:10_000_000])
    path = cover_path(x)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    with session() as s:
        s.get(Song, sid).has_cover = True


@app.get("/songs/{sid}/cover", tags=["Capas"])
def get_cover(sid: str, user: User = Depends(current_user)):
    path = cover_path(own_song(sid, user))
    if not path.is_file():
        raise HTTPException(404, "Esta música não tem capa no servidor.")
    return FileResponse(path, media_type="image/jpeg")


@app.post("/covers", tags=["Capas"])
async def make_cover(body: CoverIn, user: User = Depends(current_user)):
    """Gera uma imagem por IA. Consome saldo do provedor."""
    limiter.check(f"cover:{user.id}", 10, 600)
    p = ready(body.provider, "cover")
    data = await call(p, p.generate(f"Album cover art, square, no text or letters. {body.prompt}"))
    return Response(await asyncio.to_thread(to_jpeg, data), media_type="image/jpeg")
