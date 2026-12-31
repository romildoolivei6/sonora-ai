"""Fila de geração: persistente, com retomada depois de reiniciar e sem repetir cobrança."""
import asyncio
import logging
from collections import defaultdict

from sqlalchemy import func, select

from .config import settings
from .db import Song, Task, new_id, now_ms, session
from .music import is_instrumental
from .providers import ProviderError, explain, load
from .providers.base import Audio

log = logging.getLogger("sonora")
ACTIVE = ("waiting", "preparing", "generating", "processing")


def task_view(t: Task) -> dict:
    with session() as s:
        songs = [song_view(x) for x in s.scalars(select(Song).where(Song.task_id == t.id).order_by(Song.version))]
    return {"id": t.id, "project_id": t.project_id, "provider": t.provider, "model": t.model, "status": t.status,
            "error": t.error, "warning": t.warning, "maybe_charged": t.maybe_charged, "watch_token": t.watch_token,
            "request": t.request, "created_at": t.created_at, "updated_at": t.updated_at, "songs": songs}


def song_view(x: Song) -> dict:
    return {k: getattr(x, k) for k in ("id", "project_id", "task_id", "title", "genre", "lyrics", "has_vocals", "duration_ms", "provider",
                                       "model", "params", "format", "size", "has_cover", "version", "created_at")}


class Runner:
    def __init__(self):
        self.jobs: dict[str, asyncio.Task] = {}
        self.listeners: dict[str, set[asyncio.Queue]] = defaultdict(set)
        self.slots = asyncio.Semaphore(settings().max_concurrent_generations)

    # --- avisos em tempo real ---
    def subscribe(self, user_id: str) -> asyncio.Queue:
        q: asyncio.Queue = asyncio.Queue(maxsize=100)
        self.listeners[user_id].add(q)
        return q

    def unsubscribe(self, user_id: str, q: asyncio.Queue):
        self.listeners[user_id].discard(q)

    def _publish(self, t: Task):
        for q in self.listeners.get(t.user_id, ()):
            if not q.full():
                q.put_nowait(task_view(t))

    def update(self, task_id: str, **fields) -> Task | None:
        with session() as s:
            t = s.get(Task, task_id)
            if not t or t.status not in ACTIVE:  # estado final não muda mais
                return None
            for k, v in fields.items():
                setattr(t, k, v)
            t.updated_at = now_ms()
        self._publish(t)
        return t

    # --- ciclo de vida ---
    def start(self, task_id: str):
        job = asyncio.create_task(self._run(task_id))
        self.jobs[task_id] = job
        job.add_done_callback(lambda _: self.jobs.pop(task_id, None))

    def resume_all(self):
        with session() as s:
            pending = list(s.scalars(select(Task).where(Task.status.in_(ACTIVE)).order_by(Task.created_at)))
        for t in pending:
            try:
                provider, _ = load(t.provider)
            except KeyError:
                self.update(t.id, status="failed", error="O motor desta tarefa não existe mais.")
                continue
            if t.status in ("waiting", "preparing") or (provider.resumable and t.external.get("task_id")):
                self.start(t.id)
            elif t.external.get("done"):
                self.update(t.id, status="completed", warning="O servidor reiniciou antes de terminar todas as versões.")
            else:
                self.update(t.id, status="failed", maybe_charged=provider.paid,
                            error="O servidor reiniciou durante a geração." + (" Os créditos podem ter sido consumidos: confira o histórico no provedor antes de repetir." if provider.paid else ""))

    async def stop(self):
        jobs = list(self.jobs.values())
        for j in jobs:
            j.cancel()
        await asyncio.gather(*jobs, return_exceptions=True)

    def cancel(self, task_id: str, mode: str) -> bool:
        with session() as s:
            t = s.get(Task, task_id)
            if t.status not in ACTIVE or (mode == "queued" and t.status not in ("waiting", "preparing")):
                return False
        if not self.update(task_id, status="cancelled"):
            return False
        if job := self.jobs.get(task_id):
            job.cancel()
        return True

    async def _run(self, task_id: str):
        async with self.slots:
            with session() as s:
                t = s.get(Task, task_id)
            if not t or t.status not in ACTIVE:
                return
            name = t.provider
            try:
                provider, enabled = load(t.provider)
                name = provider.name
                if not provider.configured or not enabled:
                    raise ProviderError(f"O {name} não está configurado neste servidor.", retryable=False)
                resumed = bool(t.external.get("task_id"))
                if not resumed:
                    self.update(task_id, status="preparing")
                external = dict(t.external)

                async def save(stage: str = "", **fields):
                    external.update(fields)
                    self.update(task_id, external=dict(external), **({"status": stage} if stage else {}))

                async def emit(audio: Audio):
                    await self._store(task_id, audio, provider.config.model)

                self.update(task_id, status="generating")
                warning = await provider.generate(t.request, external, save, emit)
                self.update(task_id, status="completed", warning=warning)
            except asyncio.CancelledError:
                raise
            except Exception as e:
                message = explain(e, name)
                log.warning("geração %s falhou: %s: %s", task_id, type(e).__name__, message)
                with session() as s:
                    made = s.scalar(select(func.count()).select_from(Song).where(Song.task_id == task_id))
                charged = isinstance(e, ProviderError) and e.maybe_charged
                if made:
                    self.update(task_id, status="completed", maybe_charged=charged, warning=f"Nem todas as versões ficaram prontas. {message}")
                else:
                    self.update(task_id, status="failed", maybe_charged=charged, error=message)

    async def _store(self, task_id: str, audio: Audio, model: str):
        with session() as s:
            t = s.get(Task, task_id)
            version = 1 + (s.scalar(select(func.max(Song.version)).where(Song.task_id == task_id)) or 0)
        if t.status not in ACTIVE:
            return
        song_id = new_id()
        rel = f"{t.user_id}/{song_id}.{audio.format}"
        path = settings().data_dir / "audio" / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        await asyncio.to_thread(path.write_bytes, audio.data)
        try:
            duration = await load("ffmpeg")[0].duration_ms(path)
        except BaseException:
            path.unlink(missing_ok=True)
            raise
        req = t.request
        song = Song(id=song_id, user_id=t.user_id, project_id=t.project_id, task_id=t.id, title=req.get("title") or "Sem título",
                    genre=req.get("genre", ""), lyrics="" if is_instrumental(req) else req.get("lyrics", ""), has_vocals=not is_instrumental(req),
                    duration_ms=duration, provider=t.provider, model=str(audio.meta.get("engine_model") or model),
                    params=req | {"result": audio.meta}, file=rel, format=audio.format, size=len(audio.data), version=version)
        with session() as s:
            s.add(song)
