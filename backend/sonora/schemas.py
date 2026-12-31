import re
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, field_validator

Short = Annotated[str, StringConstraints(strip_whitespace=True, max_length=200)]
Label = Annotated[str, StringConstraints(strip_whitespace=True, max_length=80)]


class In(BaseModel):
    model_config = ConfigDict(extra="ignore")


class Setup(In):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
    email: Annotated[str, StringConstraints(strip_whitespace=True, to_lower=True, max_length=254, pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$")]
    password: Annotated[str, StringConstraints(min_length=8, max_length=200)]
    setup_code: str = ""


class LoginIn(In):
    email: Annotated[str, StringConstraints(strip_whitespace=True, to_lower=True, max_length=254)]
    password: Annotated[str, StringConstraints(max_length=200)]


class Refresh(In):
    refresh_token: Annotated[str, StringConstraints(max_length=200)]


class PasswordIn(In):
    password: Annotated[str, StringConstraints(max_length=200)]


class ProviderIn(In):
    base_url: Annotated[str, StringConstraints(strip_whitespace=True, max_length=500)] | None = None
    api_key: Annotated[str, StringConstraints(strip_whitespace=True, max_length=500)] | None = None  # "" apaga, None mantém
    model: Short | None = None
    options: dict[str, str | int | float | bool] | None = None
    enabled: bool | None = None

    @field_validator("base_url")
    @classmethod
    def _url(cls, v):
        if v and not re.match(r"^https?://[^\s/]+", v):
            raise ValueError("O endereço precisa começar com http:// ou https://")
        return v


class Composition(In):
    """Parâmetros de uma composição. São os mesmos no assistente e no modo avançado."""
    title: Short = ""
    description: Annotated[str, StringConstraints(max_length=1000)] = ""
    theme: Annotated[str, StringConstraints(max_length=1000)] = ""
    lyrics: Annotated[str, StringConstraints(max_length=6000)] = ""
    language: Literal["pt", "en", "es", "it", "fr", "de", "ja", "ko"] = "pt"
    genre: Label = ""
    subgenre: Label = ""
    mood: Label = ""
    vocals: list[Label] = Field(default=[], max_length=10)
    instruments: list[Label] = Field(default=[], max_length=20)
    bpm: int | None = Field(default=None, ge=30, le=300)
    key: Annotated[str, StringConstraints(max_length=20)] | None = None
    time_signature: Literal[2, 3, 4, 6] | None = None
    intensity: Literal["", "Baixa", "Média", "Alta"] = ""
    energy: Literal["", "Baixa", "Média", "Alta"] = ""
    production: Annotated[str, StringConstraints(max_length=300)] = ""
    avoid: list[Label] = Field(default=[], max_length=20)
    seed: int | None = Field(default=None, ge=0, le=2147483647)
    quality: Literal["", "Rápida", "Padrão", "Alta"] = ""
    style_prompt: Annotated[str, StringConstraints(max_length=600)] = ""
    duration_s: int = Field(default=120, ge=3, le=600)


class GenerateIn(In):
    id: UUID  # criado no aparelho: repetir o envio não repete a cobrança
    provider: Label
    project_id: Annotated[str, StringConstraints(max_length=36)] = ""
    composition: Composition
    versions: int = Field(default=1, ge=1, le=4)


class EstimateIn(In):
    provider: Label
    composition: Composition
    versions: int = Field(default=1, ge=1, le=4)


class Message(In):
    role: Literal["user", "assistant"]
    content: Annotated[str, StringConstraints(max_length=8000)]


class ChatIn(In):
    provider: Label
    messages: list[Message] = Field(min_length=1, max_length=60)
    draft: Composition | None = None


class LyricsIn(In):
    provider: Label
    action: Literal["create", "improve", "chorus", "rewrite", "title"]
    composition: Composition
    selection: Annotated[str, StringConstraints(max_length=4000)] = ""
    instruction: Annotated[str, StringConstraints(max_length=1000)] = ""


class ProjectIn(In):
    title: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)]
    data: dict = {}
    updated_at: int = Field(ge=0)
    deleted: bool = False


class SongPatch(In):
    title: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)]


class CoverIn(In):
    provider: Label
    prompt: Annotated[str, StringConstraints(strip_whitespace=True, min_length=3, max_length=1000)]
