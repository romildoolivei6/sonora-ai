"""ACE-Step 1.5 pela API REST oficial (docs/en/API.md do repositório ACE-Step/ACE-Step-1.5)."""
import asyncio
import json
import time
from urllib.parse import parse_qs, urljoin, urlparse

import httpx

from ..music import is_instrumental, lyrics_for_engine, style_terms
from .base import Audio, Check, MusicGenerationProvider, ProviderError

STEPS = {"Rápida": 4, "Padrão": 8, "Alta": 20}


class AceStep(MusicGenerationProvider):
    id, name, needs_url, resumable = "ace_step", "ACE-Step 1.5", True, True
    help_url = "https://github.com/ACE-Step/ACE-Step-1.5"
    poll_seconds = 3.0

    def headers(self):
        return {"Authorization": f"Bearer {self.config.api_key}"} if self.config.api_key else {}

    @staticmethod
    def _data(r: httpx.Response):
        r.raise_for_status()
        body = r.json()
        if isinstance(body, dict) and "data" in body and "code" in body:
            if body.get("error"):
                raise ProviderError(f"O ACE-Step recusou o pedido: {str(body['error'])[:300]}")
            return body["data"]
        return body

    async def check(self):
        async with self.client(15) as c:
            health = self._data(await c.get(f"{self.url}/health"))
            if (health or {}).get("status") != "ok":
                return Check(False, "O servidor respondeu, mas não está pronto.")
            data = self._data(await c.get(f"{self.url}/v1/models")) or {}
            extra = {"version": health.get("version", ""), "default_model": data.get("default_model")}
            try:
                extra["jobs"] = (self._data(await c.get(f"{self.url}/v1/stats")) or {}).get("jobs", {})
            except (httpx.HTTPError, ProviderError):
                pass
        models = [m["name"] for m in data.get("models", [])]
        return Check(True, "Servidor pronto", models, extra)

    def capabilities(self):
        return {
            "vocals": True, "instrumental": True, "lyrics": True,
            "duration": {"min": 10, "max": 600}, "max_versions": 4,
            "bpm": "exact", "key": "exact", "time_signature": "exact", "seed": "exact",
            "quality": list(STEPS), "energy": "hint", "intensity": "hint", "production": "hint",
            "avoid": None, "cancel": "detach",
            "reasons": {
                "avoid": "A API do ACE-Step não tem um campo para estilos a evitar.",
                "cancel": "O Sonora para de acompanhar, mas o ACE-Step pode terminar a música no servidor.",
                "energy": "Enviado como descrição de estilo. O motor pode não seguir à risca.",
            },
        }

    def payload(self, req: dict) -> dict:
        instrumental = is_instrumental(req)
        body = {
            "prompt": ", ".join(style_terms(req, tempo_terms=False)),
            "lyrics": "[Instrumental]" if instrumental else lyrics_for_engine(req.get("lyrics", "")),
            "vocal_language": req.get("language", "pt"),
            "audio_duration": float(req["duration_s"]),
            "batch_size": req.get("versions", 1),
            "audio_format": self.config.options.get("audio_format", "mp3"),
            "thinking": bool(self.config.options.get("thinking", False)),
            "inference_steps": STEPS.get(req.get("quality", ""), 8),
        }
        for ours, theirs in (("bpm", "bpm"), ("key", "key_scale")):
            if req.get(ours):
                body[theirs] = req[ours]
        if req.get("time_signature"):
            body["time_signature"] = str(req["time_signature"])
        if req.get("seed") is not None:
            body |= {"seed": req["seed"], "use_random_seed": False}
        if self.config.model:
            body["model"] = self.config.model
        return body

    async def generate(self, req, external, save, emit):
        async with self.client(60) as c:
            task_id = external.get("task_id")
            if not task_id:
                r = await c.post(f"{self.url}/release_task", json=self.payload(req))
                if r.status_code == 429:
                    raise ProviderError("A fila do ACE-Step está cheia. Tente em alguns minutos.")
                task_id = (self._data(r) or {}).get("task_id")
                if not task_id:
                    raise ProviderError("O ACE-Step não devolveu o identificador da tarefa.")
                await save(task_id=task_id, started=time.time())
            started = external.get("started") or time.time()
            items = await self._wait(c, task_id, started)
            await save(stage="processing")
            done = 0
            for item in items:
                if not item.get("file"):
                    continue
                await emit(await self._download(c, item))
                done += 1
        if not done:
            raise ProviderError("O ACE-Step terminou sem entregar nenhum áudio.")
        missing = req.get("versions", 1) - done
        return f"O motor entregou {done} de {done + missing} versões." if missing > 0 else ""

    async def _wait(self, c, task_id, started) -> list[dict]:
        limit = float(self.config.options.get("timeout_s", 3600))
        misses = 0
        while True:
            if time.time() - started > limit:
                raise ProviderError("O ACE-Step passou do tempo limite configurado.")
            try:
                rows = self._data(await c.post(f"{self.url}/query_result", json={"task_id_list": [task_id]})) or []
                misses = 0
            except (httpx.TransportError, httpx.HTTPStatusError) as e:
                if isinstance(e, httpx.HTTPStatusError) and e.response.status_code < 500:
                    raise
                misses += 1  # rede instável não derruba a tarefa: o motor continua trabalhando
                if misses > 40:
                    raise
                await asyncio.sleep(min(self.poll_seconds * misses, 30))
                continue
            row = next((x for x in rows if x.get("task_id") == task_id), None)
            if row:
                result = row.get("result") or []
                if isinstance(result, str):
                    result = json.loads(result or "[]")
                if row.get("status") == 1:
                    return result
                if row.get("status") == 2:
                    detail = next((str(x["error"]) for x in result if isinstance(x, dict) and x.get("error")), "")
                    raise ProviderError(f"O ACE-Step não conseguiu gerar a música. {detail[:300]}".strip())
            await asyncio.sleep(self.poll_seconds)

    async def _download(self, c, item) -> Audio:
        target = urljoin(self.url + "/", item["file"])
        if urlparse(target).netloc != urlparse(self.url).netloc:
            raise ProviderError("O ACE-Step indicou um arquivo em outro servidor. Download recusado.")
        r = await c.get(target, timeout=300)
        r.raise_for_status()
        name = parse_qs(urlparse(target).query).get("path", [urlparse(target).path])[0]
        ext = name.rsplit(".", 1)[-1].lower() if "." in name else "mp3"
        meta = {"seed": item.get("seed_value"), "engine_model": item.get("dit_model"), "metas": item.get("metas")}
        return Audio(r.content, ext if ext in ("mp3", "wav", "flac", "aac", "opus") else "mp3", {k: v for k, v in meta.items() if v})
