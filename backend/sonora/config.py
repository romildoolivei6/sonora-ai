"""Configuração por variáveis de ambiente (prefixo SONORA_) ou arquivo .env."""
import logging
import secrets
from functools import lru_cache
from pathlib import Path

from cryptography.fernet import Fernet
from pydantic_settings import BaseSettings, SettingsConfigDict

log = logging.getLogger("sonora")


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="SONORA_", env_file=".env", extra="ignore")

    data_dir: Path = Path("data")
    database_url: str = ""
    secret_key: str = ""
    setup_code: str = ""
    allow_registration: bool = False
    max_concurrent_generations: int = 2
    max_active_per_user: int = 3
    generations_per_hour: int = 30
    requests_per_minute: int = 300
    trust_proxy: bool = False

    # Valores iniciais dos provedores. O que for salvo pelo aplicativo tem prioridade.
    acestep_url: str = ""
    acestep_api_key: str = ""
    elevenlabs_api_key: str = ""
    elevenlabs_credits_per_minute: int = 900
    gemini_api_key: str = ""
    openai_api_key: str = ""
    anthropic_api_key: str = ""
    ollama_url: str = ""

    @property
    def db_url(self) -> str:
        url = self.database_url or f"sqlite:///{self.data_dir / 'sonora.db'}"
        return url.replace("postgresql://", "postgresql+psycopg://", 1)

    def _persisted(self, name: str, make) -> str:
        path = self.data_dir / name
        if not path.exists():
            path.touch(mode=0o600)
            path.write_text(make())
        return path.read_text().strip()

    @property
    def fernet_key(self) -> str:
        return self.secret_key or self._persisted(".chave-secreta", lambda: Fernet.generate_key().decode())

    @property
    def effective_setup_code(self) -> str:
        return self.setup_code or self._persisted(".codigo-de-instalacao", lambda: secrets.token_hex(4).upper())


@lru_cache
def settings() -> Settings:
    s = Settings()
    s.data_dir.mkdir(parents=True, exist_ok=True)
    for sub in ("audio", "covers", "tmp"):
        (s.data_dir / sub).mkdir(exist_ok=True)
    return s
