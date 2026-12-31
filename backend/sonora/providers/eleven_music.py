"""Eleven Music pela API oficial: POST /v1/music, com plano de composição em blocos (music_v2 e music_v2_5)."""
import httpx

from ..music import is_instrumental, parse_lyrics, style_terms
from .base import Audio, Check, MusicGenerationProvider, ProviderError

MODELS = ["music_v2_5", "music_v2"]
MAX_CHUNKS, MAX_LINES, MAX_LINE, MIN_MS, MAX_MS = 30, 30, 200, 3000, 120_000


def allocate(weights: list[float], total: int) -> list[int]:
    """Divide a duração entre os blocos respeitando o mínimo e o máximo de cada um."""
    n = len(weights)
    if total < n * MIN_MS:
        raise ProviderError(f"A letra tem {n} partes e precisa de pelo menos {n * 3} segundos. Aumente a duração.", retryable=False)
    if total > n * MAX_MS:
        raise ProviderError(f"Cada parte da música pode ter até 2 minutos. Com {n} parte(s), o máximo é {n * 2} min.", retryable=False)
    fixed: dict[int, int] = {}
    while True:
        free = [i for i in range(n) if i not in fixed]
        rest = total - sum(fixed.values())
        weight = sum(weights[i] for i in free)
        share = {i: rest * weights[i] / weight for i in free}
        low = {i: MIN_MS for i in free if share[i] < MIN_MS}
        high = {i: MAX_MS for i in free if share[i] > MAX_MS}
        if not low and not high:
            break
        # Corrige um lado por vez: o que mais desequilibra primeiro.
        deficit = sum(MIN_MS - share[i] for i in low)
        excess = sum(share[i] - MAX_MS for i in high)
        fixed |= low if deficit >= excess else high
        if len(fixed) == n:
            break
    out = [fixed.get(i) or int(share[i]) for i in range(n)]
    drift = total - sum(out)
    for i in range(n):
        step = max(MIN_MS - out[i], min(MAX_MS - out[i], drift))
        out[i] += step
        drift -= step
    return out


class ElevenMusic(MusicGenerationProvider):
    id, name, needs_key, paid = "eleven_music", "Eleven Music", True, True
    default_url = "https://api.elevenlabs.io"
    help_url = "https://elevenlabs.io/app/settings/api-keys"

    def headers(self):
        return {"xi-api-key": self.config.api_key}

    @property
    def model(self):
        return self.config.model or MODELS[0]

    async def check(self):
        async with self.client() as c:
            r = await c.get(f"{self.url}/v1/user/subscription")
            if r.status_code == 401 and "missing_permissions" in r.text:
                return Check(True, "Chave aceita, sem permissão para consultar o saldo", MODELS)
            r.raise_for_status()
        d = r.json()
        left = max(0, d.get("character_limit", 0) - d.get("character_count", 0))
        if d.get("tier") == "free":
            return Check(False, "A API do Eleven Music só funciona em planos pagos da ElevenLabs.", MODELS, {"credits_left": left})
        return Check(True, f"Plano {d.get('tier', '?')}, {left:,} créditos restantes".replace(",", "."), MODELS, {"credits_left": left})

    def capabilities(self):
        return {
            "vocals": True, "instrumental": True, "lyrics": True,
            "duration": {"min": 3, "max": 600}, "max_versions": 4,
            "bpm": "hint", "key": "hint", "time_signature": "hint", "seed": "exact",
            "quality": None, "energy": "hint", "intensity": "hint", "production": "hint",
            "avoid": "exact", "cancel": "queued",
            "reasons": {
                "bpm": "Enviado como texto de estilo. O motor tenta seguir, sem garantia.",
                "quality": "A qualidade depende do plano contratado na ElevenLabs.",
                "seed": "Ajuda a repetir um resultado parecido, sem garantia de ser igual.",
                "cancel": "Depois que o pedido é enviado, a ElevenLabs não permite cancelar e os créditos são consumidos.",
            },
        }

    def estimate(self, req):
        per_minute = int(self.config.options.get("credits_per_minute") or 900)
        versions = req.get("versions", 1)
        credits = round(per_minute * req["duration_s"] / 60 * versions)
        return {"uses_credits": True, "credits": credits,
                "text": f"Cerca de {credits:,} créditos da ElevenLabs".replace(",", ".") + (f" para {versions} versões" if versions > 1 else "") + ". O valor exato é definido por ela."}

    def payload(self, req: dict, version: int = 1) -> dict:
        positive = style_terms(req, tempo_terms=True)
        positive.append("polished production")
        negative = [x[:200] for x in req.get("avoid", []) if x.strip()]
        total = int(req["duration_s"] * 1000)
        chunks: list[tuple[str, list[str]]] = []
        if is_instrumental(req):
            negative.append("vocals")
            names = ["Intro", "Main Theme", "Development", "Climax", "Outro"]
            n = max(-(-total // MAX_MS), min(5, max(1, total // 25_000)))
            chunks = [(name, []) for name in (names if n == 5 else names[:n])]
        else:
            for s in parse_lyrics(req.get("lyrics", "")):
                lines = [x[:MAX_LINE] for x in s.lines]
                for i in range(0, max(len(lines), 1), MAX_LINES):
                    chunks.append((s.name[:100], lines[i:i + MAX_LINES]))
        if len(chunks) > MAX_CHUNKS:
            raise ProviderError(f"O Eleven Music aceita até {MAX_CHUNKS} partes por música. A letra tem {len(chunks)}.", retryable=False)
        durations = allocate([len(lines) + 1.5 for _, lines in chunks], total)
        body = {"model_id": self.model, "composition_plan": {"chunks": [
            {"text": "\n".join([f"[{name}]", *lines]), "duration_ms": ms,
             "positive_styles": positive[:50], "negative_styles": negative[:50]}
            for (name, lines), ms in zip(chunks, durations, strict=True)]}}
        if req.get("seed") is not None:
            body["seed"] = (req["seed"] + version - 1) % 2147483648
        return body

    async def generate(self, req, external, save, emit):
        done = external.get("done", 0)
        versions = req.get("versions", 1)
        async with self.client(900) as c:
            for v in range(done + 1, versions + 1):
                try:
                    await emit(await self._one(c, req, v))
                except ProviderError as e:
                    if v == 1:
                        raise
                    return f"Só {v - 1} de {versions} versões ficaram prontas. {e.message}"
                await save(done=v)
        return ""

    async def _one(self, c, req, version) -> Audio:
        body = self.payload(req, version)
        try:
            r = await c.post(f"{self.url}/v1/music", json=body)
        except (httpx.ConnectError, httpx.ConnectTimeout):
            raise
        except httpx.TransportError as e:
            raise ProviderError("A conexão com a ElevenLabs caiu durante a geração. Os créditos podem ter sido consumidos: "
                                "confira o histórico da sua conta antes de repetir.", maybe_charged=True) from e
        if r.status_code != 200:
            raise self._error(r)
        meta = {"song_id": r.headers.get("song-id"), "engine_model": self.model, "seed": body.get("seed")}
        return Audio(r.content, "mp3", {k: v for k, v in meta.items() if v is not None})

    @staticmethod
    def _error(r) -> ProviderError:
        try:
            detail = r.json().get("detail")
        except ValueError:
            detail = None
        status = detail.get("status", "") if isinstance(detail, dict) else ""
        if status in ("bad_prompt", "bad_composition_plan"):
            return ProviderError("A ElevenLabs recusou o pedido por citar artista, banda ou obra protegida. Ajuste o estilo ou a letra.", retryable=False)
        if status == "quota_exceeded":
            return ProviderError("Faltam créditos na sua conta da ElevenLabs para esta música.", retryable=False)
        if r.status_code == 422:
            return ProviderError("A ElevenLabs não aceitou os parâmetros enviados. Revise a letra e a duração.", retryable=False)
        r_exc = httpx.HTTPStatusError("", request=r.request, response=r)
        from .base import explain
        # 5xx: o pedido chegou ao provedor e não há como saber daqui se ele cobrou.
        return ProviderError(explain(r_exc, "Eleven Music"), maybe_charged=r.status_code >= 500)
