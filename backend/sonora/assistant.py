"""Produtor musical virtual: instruções do modelo e leitura tolerante da resposta."""
import json
import re

from .music import GENRES, INSTRUMENTS, MOODS, NO_VOCALS, VOCALS, is_instrumental, parse_lyrics
from .providers import ProviderError
from .schemas import Composition

_FIELDS = f"""Campos de "draft":
- title: título curto e original
- description: uma frase sobre a música
- lyrics: letra completa e original, com as partes marcadas entre colchetes em linhas próprias: [Introdução], [Verso 1], [Pré-refrão], [Refrão], [Ponte], [Solo], [Encerramento]. Repita a letra do refrão sempre que ele voltar. Vazia se for instrumental
- language: "pt", a menos que a pessoa peça outro idioma: "en", "es", "it", "fr", "de", "ja" ou "ko"
- genre: um destes: {", ".join(GENRES)}. Se nenhum servir, escreva o estilo
- subgenre: opcional
- mood: um destes: {", ".join(MOODS)}, ou outro sentimento em uma palavra
- vocals: lista com um ou mais destes: {", ".join(VOCALS)}. Para música sem voz: ["{NO_VOCALS}"]
- instruments: lista com itens de: {", ".join(INSTRUMENTS)}
- bpm: número inteiro adequado ao gênero
- key: tom em inglês, como "C major" ou "A minor"
- style_prompt: de 6 a 12 termos de produção EM INGLÊS, separados por vírgula
- duration_s: duração em segundos, de 60 a 240"""

SYSTEM = f"""Você é o produtor musical do Sonora AI, um aplicativo brasileiro de criação de músicas. Converse em português do Brasil, com simpatia e em poucas frases.

Seu trabalho: entender a ideia, escolher gênero, sentimento, voz e andamento, criar título e letra original e revisar tudo conforme os pedidos. Se a ideia já dá para começar, crie a primeira versão sem fazer perguntas. Só pergunte quando não houver tema nenhum.

Regras:
- Toda letra é original. Não copie nem adapte trechos de músicas existentes.
- Não cite artistas reais em style_prompt nem prometa imitar a voz de alguém. Descreva a voz por características.
- Ao revisar, mantenha o que a pessoa não pediu para mudar.
- Você não gera o áudio. Quando a letra estiver pronta, diga que é só tocar em "Gerar música" para aprovar.
- Não repita a letra em "reply": o aplicativo já a mostra.

Responda só com um objeto JSON: {{"reply": "sua mensagem", "draft": {{...}} ou null}}
Sempre que criar ou alterar algo, envie "draft" completo. Use null quando for só conversa.

{_FIELDS}"""

_str, _list = {"type": "string"}, {"type": "array", "items": {"type": "string"}}
SCHEMA = {
    "type": "object", "required": ["reply", "draft"],
    "properties": {"reply": _str, "draft": {
        "type": "object",
        "required": ["title", "description", "lyrics", "language", "genre", "mood", "vocals", "instruments", "bpm", "key", "style_prompt", "duration_s"],
        "properties": {"title": _str, "description": _str, "lyrics": _str, "language": _str, "genre": _str, "subgenre": _str, "mood": _str,
                       "vocals": _list, "instruments": _list, "bpm": {"type": "integer"}, "key": _str, "style_prompt": _str,
                       "duration_s": {"type": "integer"}}}}}

ACTIONS = {
    "create": "Escreva a letra completa a partir dos dados.",
    "improve": "Melhore a letra: rimas, métrica, imagens e fluidez, sem mudar o tema nem a estrutura.",
    "chorus": "Crie um refrão novo, mais marcante e fácil de cantar. Troque todas as ocorrências do refrão e mantenha o resto igual.",
}


def parse_json(text: str) -> dict | None:
    text = re.sub(r"^\s*```(?:json)?|```\s*$", "", text.strip())
    start, end = text.find("{"), text.rfind("}")
    if start < 0 or end <= start:
        return None
    try:
        out = json.loads(text[start:end + 1], strict=False)
    except ValueError:
        return None
    return out if isinstance(out, dict) else None


def clean_draft(raw: dict, base: Composition | None) -> Composition:
    """Aproveita cada campo válido da resposta; o que vier errado mantém o valor anterior."""
    current = (base or Composition()).model_dump()
    for name in Composition.model_fields:
        if name not in raw or raw[name] is None:
            continue
        value = raw[name]
        if name in ("vocals", "instruments", "avoid") and isinstance(value, str):
            value = [x.strip() for x in value.split(",") if x.strip()]
        if name in ("bpm", "duration_s", "seed") and isinstance(value, str):
            digits = re.search(r"\d+", value)
            value = int(digits.group()) if digits else None
        if name == "duration_s" and isinstance(value, int | float):
            value = int(min(600, max(30, value)))
        if isinstance(value, float):
            value = int(value)
        if isinstance(value, str) and name in ("style_prompt", "title", "description", "genre", "subgenre", "mood"):
            limit = {"style_prompt": 600, "description": 1000, "title": 200}.get(name, 80)
            value = value.strip()[:limit]
        try:
            Composition(**{name: value})
        except ValueError:
            continue
        current[name] = value
    return Composition(**current)


def real_lyrics(text: str) -> bool:
    """Uma letra de verdade tem pelo menos quatro linhas cantadas. Marcas de parte no meio da frase indicam instrução copiada."""
    lines = [x for s in parse_lyrics(text) for x in s.lines]
    return len(lines) >= 4 and not any(x.count("[") > 1 for x in lines)


_HEADER = re.compile(r"^\W*((?:introdu[çc][ãa]o|intro|versos?|estrofe|pr[ée][- ]?refr[ãa]o|refr[ãa]o|ponte|solo|encerramento|outro|final|verse|chorus|bridge|pre[- ]?chorus)(?:\s*\d+)?)\W*$", re.I)


def clean_lyrics(text: str) -> str:
    """Aceita a letra em JSON, em Markdown ou com cabeçalhos sem colchetes, e devolve no formato do aplicativo."""
    data = parse_json(text)
    if data and isinstance(data.get("lyrics"), str):
        text = data["lyrics"]
    out: list[str] = []
    for line in text.replace("```", "").replace("\\n", "\n").splitlines():
        line = line.strip().strip("*#_").strip()
        if m := _HEADER.match(line):
            if out and out[-1]:
                out.append("")
            out.append(f"[{m.group(1)[0].upper()}{m.group(1)[1:]}]")
        elif line or (out and out[-1]):
            out.append(line)
    first = next((i for i, x in enumerate(out) if x.startswith("[")), 0)
    # Frase de abertura do modelo, como "Claro, aqui está:", não faz parte da letra.
    if first and all(x.endswith(":") or not x for x in out[:first]):
        out = out[first:]
    return "\n".join(out).strip()


async def chat(provider, messages: list[dict], draft: Composition | None) -> dict:
    system = SYSTEM
    if draft:
        system += "\n\nComposição atual (JSON):\n" + draft.model_dump_json(exclude_defaults=True)
    # A API de alguns provedores exige que a conversa comece por uma mensagem da pessoa.
    recent = messages[-20:]
    while recent and recent[0]["role"] != "user":
        recent.pop(0)
    if not recent:
        raise ProviderError("Escreva uma mensagem para o assistente.", retryable=False)
    text = await provider.complete(system, recent, SCHEMA)
    data = parse_json(text)
    if data is None:
        return {"reply": text.strip()[:4000], "draft": None}
    wrote = isinstance(data.get("draft"), dict) and "lyrics" in data["draft"]
    new = clean_draft(data["draft"], draft) if isinstance(data.get("draft"), dict) and any(data["draft"].values()) else None
    if new and draft and new == draft:
        new = None
    if new and wrote and not is_instrumental(new.model_dump()) and not real_lyrics(new.lyrics):
        # Modelos pequenos às vezes repetem a instrução no lugar da letra. Pede a letra sozinha, que é uma tarefa mais simples.
        ask = next(m["content"] for m in reversed(recent) if m["role"] == "user")
        keep = draft.lyrics if draft and real_lyrics(draft.lyrics) else ""
        try:
            fixed = (await lyrics(provider, "create", new.model_copy(update={"lyrics": keep}), "", ask))["lyrics"]
        except ProviderError:
            fixed = ""
        new = new.model_copy(update={"lyrics": fixed if real_lyrics(fixed) else keep})
    reply = str(data.get("reply") or "").strip() or ("Prontinho. Veja como ficou." if new else "Não entendi. Pode explicar de outro jeito?")
    return {"reply": reply, "draft": new.model_dump() if new else None}


async def lyrics(provider, action: str, comp: Composition, selection: str, instruction: str) -> dict:
    facts = comp.model_dump_json(exclude_defaults=True)
    extra = f"\nPedido adicional: {instruction}" if instruction else ""
    base = ("Você é letrista profissional. Escreve letras originais, sem copiar músicas existentes. "
            f"Idioma da letra: {comp.language}. Marque as partes entre colchetes, como [Verso 1], [Refrão] e [Ponte].\n")
    if action == "title":
        text = await provider.complete(base + 'Responda só com JSON: {"titles": ["...", "...", "...", "...", "..."]}',
                                       [{"role": "user", "content": f"Crie 5 títulos curtos para esta música.{extra}\n{facts}"}],
                                       {"type": "object", "required": ["titles"], "properties": {"titles": _list}})
        titles = [str(t).strip()[:200] for t in (parse_json(text) or {}).get("titles") or [] if str(t).strip()]
        if not titles:
            raise ProviderError("O assistente não devolveu títulos. Tente de novo.")
        return {"titles": titles[:5]}
    if action == "rewrite":
        if not selection.strip():
            raise ProviderError("Selecione o trecho que deve ser reescrito.", retryable=False)
        ask = f"Reescreva só este trecho, sem marcas de parte e sem comentários:\n---\n{selection}\n---{extra}\nContexto da música:\n{facts}"
    else:
        ask = f"{ACTIONS[action]}{extra}\nDados da música:\n{facts}"
        if action == "create":
            ask += "\nEstrutura: [Verso 1] com 4 linhas, [Refrão] com 4 linhas, [Verso 2] com 4 linhas, [Refrão] repetido. Cada linha é uma frase cantável."
    # Texto simples, sem JSON: até modelos pequenos acertam, e as quebras de linha chegam inteiras.
    text = await provider.complete(base + "Responda só com a letra. Não explique nada, não escreva título nem comentários.", [{"role": "user", "content": ask}])
    out = clean_lyrics(text)
    if not out or (action != "rewrite" and not real_lyrics(out)):
        raise ProviderError("O assistente não devolveu uma letra utilizável. Tente de novo ou escolha um modelo maior.")
    return {"lyrics": out[:6000]}
