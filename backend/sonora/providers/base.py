"""Contratos dos provedores. Cada um declara o que suporta; o aplicativo só mostra o que existe."""
from abc import ABC, abstractmethod
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from pathlib import Path

import httpx


class ProviderError(Exception):
    """Falha com mensagem pronta para o usuário.

    `maybe_charged`: o pedido chegou ao provedor pago e não se sabe se houve cobrança.
    `retryable`: tentar de novo tem chance de funcionar sem mudar nada.
    """

    def __init__(self, message: str, *, maybe_charged: bool = False, retryable: bool = True):
        super().__init__(message)
        self.message, self.maybe_charged, self.retryable = message, maybe_charged, retryable


@dataclass
class Config:
    id: str
    base_url: str = ""
    api_key: str = ""
    model: str = ""
    options: dict = field(default_factory=dict)


@dataclass
class Check:
    ok: bool
    detail: str
    models: list[str] = field(default_factory=list)
    extra: dict = field(default_factory=dict)


@dataclass
class Audio:
    data: bytes
    format: str
    meta: dict = field(default_factory=dict)


class Provider(ABC):
    id: str
    category: str
    name: str
    needs_key = False
    needs_url = False
    default_url = ""
    paid = False
    help_url = ""

    def __init__(self, config: Config):
        self.config = config
        self.url = (config.base_url or self.default_url).rstrip("/")

    @property
    def configured(self) -> bool:
        return bool((self.config.api_key or not self.needs_key) and (self.url or not self.needs_url))

    def client(self, timeout: float = 30) -> httpx.AsyncClient:
        return httpx.AsyncClient(timeout=httpx.Timeout(timeout, connect=10), headers=self.headers(), transport=self.transport())

    def headers(self) -> dict:
        return {}

    def transport(self):
        return None

    @abstractmethod
    async def check(self) -> Check: ...

    def capabilities(self) -> dict:
        return {}


class LyricsProvider(Provider):
    category = "lyrics"

    @abstractmethod
    async def complete(self, system: str, messages: list[dict], schema: dict | None = None) -> str: ...


# save(chave=valor) grava o andamento na tarefa, para retomar depois de reiniciar o servidor.
Save = Callable[..., Awaitable[None]]


class MusicGenerationProvider(Provider):
    category = "music"
    # True: dá para retomar a geração consultando o provedor depois de reiniciar.
    resumable = False

    @abstractmethod
    async def generate(self, req: dict, external: dict, save: Save, emit: Callable[[Audio], Awaitable[None]]) -> str:
        """Gera e entrega cada versão por `emit`. Retorna um aviso, ou texto vazio."""

    def estimate(self, req: dict) -> dict:
        return {"uses_credits": False, "text": "Sem cobrança por música: usa o seu servidor."}


class CoverGenerationProvider(Provider):
    category = "cover"

    @abstractmethod
    async def generate(self, prompt: str) -> bytes: ...


class AudioProcessingProvider(Provider):
    category = "audio"

    @abstractmethod
    async def convert(self, src: Path, dst: Path, fmt: str, tags: dict, cover: Path | None) -> None: ...

    @abstractmethod
    async def duration_ms(self, src: Path) -> int: ...


def explain(e: Exception, name: str) -> str:
    """Erros de rede em linguagem comum, sem vazar URL com credencial nem corpo de resposta."""
    if isinstance(e, ProviderError):
        return e.message
    if isinstance(e, httpx.ConnectTimeout | httpx.ConnectError):
        return f"Não consegui conectar ao {name}. Confira se ele está ligado e se o endereço está certo."
    if isinstance(e, httpx.TimeoutException):
        return f"O {name} demorou demais para responder."
    if isinstance(e, httpx.HTTPStatusError):
        code = e.response.status_code
        return {
            400: f"O {name} recusou o pedido (400).", 401: f"O {name} recusou a chave de acesso. Confira a chave.",
            402: f"O {name} informou falta de saldo ou plano incompatível.",
            403: f"O {name} negou o acesso. O plano ou a chave pode não permitir este recurso.",
            404: f"O {name} não encontrou o recurso. Confira o endereço e o modelo.",
            429: f"O {name} está no limite de solicitações ou sem saldo. Tente mais tarde.",
        }.get(code, f"O {name} respondeu com erro {code}.")
    if isinstance(e, httpx.InvalidURL | httpx.UnsupportedProtocol):
        return f"O endereço do {name} é inválido."
    if isinstance(e, httpx.HTTPError):
        return f"A conexão com o {name} caiu."
    return f"O {name} respondeu de um jeito inesperado."
