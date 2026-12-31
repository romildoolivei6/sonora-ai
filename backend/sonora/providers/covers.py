import base64

from .base import Check, CoverGenerationProvider, ProviderError


class OpenAIImages(CoverGenerationProvider):
    id, name, needs_key, paid = "openai_images", "OpenAI Imagens", True, True
    default_url = "https://api.openai.com/v1"
    help_url = "https://platform.openai.com/api-keys"

    def headers(self):
        return {"Authorization": f"Bearer {self.config.api_key}"}

    async def check(self):
        async with self.client() as c:
            r = await c.get(f"{self.url}/models")
            r.raise_for_status()
        models = sorted(m["id"] for m in r.json().get("data", []) if "image" in m["id"])
        return Check(bool(models), f"{len(models)} modelos de imagem" if models else "Esta chave não tem acesso a modelos de imagem", models)

    async def generate(self, prompt):
        body = {"model": self.config.model or "gpt-image-1", "prompt": prompt, "size": "1024x1024", "n": 1}
        async with self.client(240) as c:
            r = await c.post(f"{self.url}/images/generations", json=body)
            if r.status_code == 400:
                raise ProviderError("A OpenAI recusou a descrição da capa. Reformule o texto.", retryable=False)
            r.raise_for_status()
        data = r.json()["data"][0].get("b64_json")
        if not data:
            raise ProviderError("A OpenAI não devolveu a imagem no formato esperado.")
        return base64.b64decode(data)
