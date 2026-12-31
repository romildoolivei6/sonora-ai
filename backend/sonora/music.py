"""Vocabulário musical: traduz as escolhas em português para o inglês que os motores entendem."""
import re
from dataclasses import dataclass, field

GENRES = {
    "Funk brasileiro": "Brazilian funk, baile funk, tamborzão beat",
    "Sertanejo": "Brazilian sertanejo, viola caipira, acoustic guitar",
    "Sertanejo universitário": "sertanejo universitário, modern Brazilian country pop, accordion",
    "Gospel": "contemporary gospel, worship",
    "Pop": "modern pop",
    "Rock": "rock, electric guitars",
    "Rap": "rap, boom bap",
    "Trap": "trap, 808 bass, hi-hat rolls",
    "Hip-hop": "hip-hop",
    "Eletrônica": "electronic dance music",
    "Forró": "Brazilian forró, accordion, zabumba, triangle",
    "Piseiro": "Brazilian piseiro, electronic forró, keyboard lead",
    "Pagode": "Brazilian pagode, cavaquinho, pandeiro",
    "Samba": "Brazilian samba, surdo, cavaquinho, tamborim",
    "Reggae": "reggae, offbeat guitar skank",
    "Jazz": "jazz",
    "Blues": "blues",
    "Música clássica": "classical music, orchestral",
    "Lo-fi": "lo-fi hip hop, warm vinyl texture",
    "Música cinematográfica": "cinematic orchestral score",
    "Instrumental": "instrumental",
}
VOCALS = {
    "Voz masculina": "male vocals", "Voz feminina": "female vocals", "Dueto": "male and female duet",
    "Coral": "choir vocals", "Voz suave": "soft, gentle vocals", "Voz intensa": "powerful, intense vocals",
    "Voz grave": "deep low-pitched vocals", "Voz aguda": "high-pitched vocals", "Rap": "rap vocals",
}
NO_VOCALS = "Sem vocais"
INSTRUMENTS = {
    "Violão": "acoustic guitar", "Guitarra": "electric guitar", "Piano": "piano", "Teclado": "keyboard",
    "Bateria": "drums", "Baixo": "bass guitar", "Percussão": "percussion", "Sintetizadores": "synthesizers",
    "Saxofone": "saxophone", "Violino": "violin", "Instrumentos eletrônicos": "electronic instruments",
}
MOODS = {
    "Alegre": "happy, upbeat", "Engraçado": "playful, humorous", "Romântico": "romantic", "Emocionante": "emotional, moving",
    "Triste": "sad, melancholic", "Animado": "energetic, party", "Calmo": "calm, relaxing", "Motivador": "uplifting, motivational",
    "Nostálgico": "nostalgic", "Sombrio": "dark, moody", "Épico": "epic, grand",
}
LEVELS = {"Baixa": "low", "Média": "medium", "Alta": "high"}
LANGUAGES = {"pt": "Brazilian Portuguese", "en": "English", "es": "Spanish", "it": "Italian", "fr": "French",
             "de": "German", "ja": "Japanese", "ko": "Korean"}

SECTIONS = [
    (r"introdu[çc][ãa]o|intro", "Intro"), (r"pr[ée][- ]?refr[ãa]o|pre[- ]?chorus", "Pre-Chorus"),
    (r"refr[ãa]o|chorus", "Chorus"), (r"versos?|verse|estrofe", "Verse"), (r"ponte|bridge", "Bridge"),
    (r"solo|instrumental", "Instrumental Solo"), (r"encerramento|final|outro", "Outro"),
]
_TAG = re.compile(r"^\s*\[([^\]]{1,60})\]\s*$")


@dataclass
class Section:
    name: str
    lines: list[str] = field(default_factory=list)


def section_name(raw: str) -> str:
    number = re.search(r"\d+", raw)
    for pattern, english in SECTIONS:
        if re.match(rf"\s*(?:{pattern})\b", raw, re.I):
            return f"{english} {number.group()}" if number else english
    return raw.strip()


def parse_lyrics(text: str) -> list[Section]:
    sections: list[Section] = []
    for line in text.splitlines():
        if m := _TAG.match(line):
            sections.append(Section(section_name(m.group(1))))
        elif line.strip():
            if not sections:
                sections.append(Section("Verse"))
            sections[-1].lines.append(line.strip())
    return sections


def lyrics_for_engine(text: str) -> str:
    return "\n\n".join("\n".join([f"[{s.name}]", *s.lines]) for s in parse_lyrics(text))


def is_instrumental(req: dict) -> bool:
    return NO_VOCALS in req.get("vocals", []) or req.get("genre") == "Instrumental"


def style_terms(req: dict, *, tempo_terms: bool) -> list[str]:
    """Lista de estilos em inglês, sem repetição. `tempo_terms` inclui BPM, tom e compasso como texto."""
    out: list[str] = []

    def add(value: str | None):
        for part in (value or "").split(","):
            part = part.strip()[:200]
            if part and part.lower() not in (x.lower() for x in out):
                out.append(part)

    genre = req.get("genre", "")
    add(GENRES.get(genre, genre))
    add(req.get("subgenre"))
    add(req.get("style_prompt"))
    add(MOODS.get(req.get("mood", ""), req.get("mood")))
    for i in req.get("instruments", []):
        add(INSTRUMENTS.get(i, i))
    if is_instrumental(req):
        add("instrumental")
    else:
        for v in req.get("vocals", []):
            add(VOCALS.get(v, v))
        add(f"{LANGUAGES.get(req.get('language', 'pt'), 'Brazilian Portuguese')} vocals")
    if lvl := LEVELS.get(req.get("energy", "")):
        add(f"{lvl} energy")
    if lvl := LEVELS.get(req.get("intensity", "")):
        add(f"{lvl} intensity")
    add(req.get("production"))
    if tempo_terms:
        if req.get("bpm"):
            add(f"{req['bpm']} BPM")
        add(req.get("key"))
        if req.get("time_signature"):
            add(f"{req['time_signature']}/4 time" if req["time_signature"] != 6 else "6/8 time")
    return out
