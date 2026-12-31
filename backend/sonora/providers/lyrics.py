"""Assistentes de composição. Os modelos vêm da lista do próprio provedor, nunca de nomes fixos aqui."""
from .base import Check, LyricsProvider, ProviderError

TIMEOUT = 180


def _text(value: str | None, name: str) -> str:
    if not value or not value.strip():
        raise ProviderError(f"O {name} devolveu uma resposta vazia. Tente de novo.")
    return value


class Gemini(LyricsProvider):
    id, name, needs_key = "gemini", "Google Gemini", True
    default_url = "https://generativelanguage.googleapis.com/v1beta"
    help_url = "https://aistudio.google.com/apikey"
    paid = True

    def headers(self):
        return {"x-goog-api-key": self.config.api_key}

    async def check(self):
        async with self.client() as c:
            r = await c.get(f"{self.url}/models", params={"pageSize": 200})
            r.raise_for_status()
        models = [m["name"].removeprefix("models/") for m in r.json().get("models", [])
                  if "generateContent" in m.get("supportedGenerationMethods", [])]
        return Check(True, f"{len(models)} modelos disponíveis", models)

    async def complete(self, system, messages, schema=None):
        body = {"systemInstruction": {"parts": [{"text": system}]},
                "contents": [{"role": "model" if m["role"] == "assistant" else "user", "parts": [{"text": m["content"]}]} for m in messages]}
        if schema:
            body["generationConfig"] = {"responseMimeType": "application/json"}
        async with self.client(TIMEOUT) as c:
            r = await c.post(f"{self.url}/models/{self.config.model}:generateContent", json=body)
            r.raise_for_status()
        candidates = r.json().get("candidates") or []
        if not candidates:
            raise ProviderError("O Google Gemini bloqueou este pedido. Reformule o texto.", retryable=False)
        parts = candidates[0].get("content", {}).get("parts", [])
        return _text("".join(p.get("text", "") for p in parts if not p.get("thought")), self.name)


class OpenAICompatible(LyricsProvider):
    id, name, needs_url = "openai_compat", "Servidor compatível com OpenAI", True

    def headers(self):
        return {"Authorization": f"Bearer {self.config.api_key}"} if self.config.api_key else {}

    async def check(self):
        async with self.client() as c:
            r = await c.get(f"{self.url}/models")
            r.raise_for_status()
        models = sorted(m["id"] for m in r.json().get("data", []))
        return Check(True, f"{len(models)} modelos disponíveis", models)

    async def complete(self, system, messages, schema=None):
        body = {"model": self.config.model, "messages": [{"role": "system", "content": system}, *messages]}
        if schema:
            body["response_format"] = {"type": "json_object"}
        async with self.client(TIMEOUT) as c:
            r = await c.post(f"{self.url}/chat/completions", json=body)
            if r.status_code == 400 and schema:  # nem todo servidor compatível aceita response_format
                body.pop("response_format")
                r = await c.post(f"{self.url}/chat/completions", json=body)
            r.raise_for_status()
        return _text(r.json()["choices"][0]["message"].get("content"), self.name)


class OpenAI(OpenAICompatible):
    id, name, needs_key, needs_url, paid = "openai", "OpenAI", True, False, True
    default_url = "https://api.openai.com/v1"
    help_url = "https://platform.openai.com/api-keys"


class Anthropic(LyricsProvider):
    id, name, needs_key, paid = "anthropic", "Anthropic Claude", True, True
    default_url = "https://api.anthropic.com/v1"
    help_url = "https://console.anthropic.com/settings/keys"

    def headers(self):
        return {"x-api-key": self.config.api_key, "anthropic-version": "2023-06-01"}

    async def check(self):
        async with self.client() as c:
            r = await c.get(f"{self.url}/models", params={"limit": 100})
            r.raise_for_status()
        models = [m["id"] for m in r.json().get("data", [])]
        return Check(True, f"{len(models)} modelos disponíveis", models)

    async def complete(self, system, messages, schema=None):
        body = {"model": self.config.model, "max_tokens": 8000, "system": system, "messages": messages}
        async with self.client(TIMEOUT) as c:
            r = await c.post(f"{self.url}/messages", json=body)
            r.raise_for_status()
        return _text("".join(b.get("text", "") for b in r.json().get("content", []) if b.get("type") == "text"), self.name)


class Ollama(LyricsProvider):
    id, name, needs_url = "ollama", "Ollama", True
    help_url = "https://ollama.com/download"

    async def check(self):
        async with self.client() as c:
            r = await c.get(f"{self.url}/api/tags")
            r.raise_for_status()
        models = [m["name"] for m in r.json().get("models", [])]
        if not models:
            return Check(False, "O Ollama está ligado, mas sem nenhum modelo instalado.")
        return Check(True, f"{len(models)} modelos instalados", models)

    async def complete(self, system, messages, schema=None):
        body = {"model": self.config.model, "stream": False, "messages": [{"role": "system", "content": system}, *messages],
                "options": {"num_ctx": 8192}}
        if schema:
            body["format"] = schema
        async with self.client(600) as c:
            r = await c.post(f"{self.url}/api/chat", json=body)
            r.raise_for_status()
        return _text(r.json().get("message", {}).get("content"), self.name)
