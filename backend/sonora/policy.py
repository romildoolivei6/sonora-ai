"""Barreiras simples contra imitação de voz de pessoas reais.

É um filtro de termos: pega pedidos explícitos, não substitui a moderação dos próprios provedores.
A letra não passa por aqui, porque citar alguém em uma letra é legítimo.
"""
import re

_PATTERNS = [
    r"\bclon\w*\b.{0,40}\b(voz|vozes|voice|cantor\w*|singer)\b",
    r"\b(voz|voice)\b.{0,20}\b(clonad[ao]|cloned|id[êe]ntic[ao]|igual(zinha)?\s+[àa]?)\b",
    r"\bimit\w+\b.{0,40}\b(voz|vozes|voice|cantor\w*|singer|artista|artist)\b",
    r"\b(com|usando|use|na)\s+a\s+voz\s+d[aeo]\s+(?-i:[A-ZÁÉÍÓÚÂÊÔÃÕÇ])",
    r"\b(in|with|using)\s+the\s+voice\s+of\s+(?-i:[A-Z])",
    r"\bcant(e|ad[ao])\s+(como|igual)\s+(a|o|ao|à)?\s*(?-i:[A-ZÁÉÍÓÚÂÊÔÃÕÇ])",
]
_RE = [re.compile(p, re.I) for p in _PATTERNS]
MESSAGE = ("O Sonora AI não imita a voz de artistas ou pessoas reais. "
           "Descreva a voz por características, como grave, suave ou rasgada.")


def voice_imitation(*texts: str | None) -> bool:
    return any(r.search(t) for t in texts if t for r in _RE)
