"""Registro de provedores e leitura da configuração salva."""
from ..config import settings
from ..db import ProviderConfig, session
from ..security import decrypt
from .ace_step import AceStep
from .audio import FFmpeg
from .base import Config, Provider, ProviderError, explain
from .covers import OpenAIImages
from .eleven_music import ElevenMusic
from .lyrics import Anthropic, Gemini, Ollama, OpenAI, OpenAICompatible

ALL: dict[str, type[Provider]] = {c.id: c for c in (
    Gemini, OpenAI, Anthropic, Ollama, OpenAICompatible, AceStep, ElevenMusic, OpenAIImages, FFmpeg)}


def _from_env(pid: str) -> Config:
    s = settings()
    url = {"ace_step": s.acestep_url, "ollama": s.ollama_url}.get(pid, "")
    key = {"ace_step": s.acestep_api_key, "eleven_music": s.elevenlabs_api_key, "gemini": s.gemini_api_key,
           "openai": s.openai_api_key, "anthropic": s.anthropic_api_key, "openai_images": s.openai_api_key}.get(pid, "")
    options = {"credits_per_minute": s.elevenlabs_credits_per_minute} if pid == "eleven_music" else {}
    return Config(pid, url, key, "", options)


def load(pid: str) -> tuple[Provider, bool]:
    """Devolve o provedor configurado e se ele está habilitado."""
    if pid not in ALL:
        raise KeyError(pid)
    cfg, enabled = _from_env(pid), True
    with session() as s:
        if row := s.get(ProviderConfig, pid):
            cfg = Config(pid, row.base_url or cfg.base_url, decrypt(row.api_key_enc) or cfg.api_key, row.model, cfg.options | (row.options or {}))
            enabled = row.enabled
    return ALL[pid](cfg), enabled


__all__ = ["ALL", "load", "ProviderError", "explain", "Config", "Provider"]
