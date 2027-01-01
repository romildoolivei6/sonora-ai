"""Percorre o servidor do Sonora com os motores reais: conversa, letra, aprovação, geração, download e exportação."""
import json
import pathlib
import time
import uuid

import httpx

OUT = pathlib.Path("/tmp/motor")
OUT.mkdir(exist_ok=True)
c = httpx.Client(base_url="http://127.0.0.1:8080", timeout=1500)


def must(r):
    assert r.status_code < 300, (r.status_code, r.text[:800])
    return r


for _ in range(60):
    try:
        must(c.get("/health"))
        break
    except httpx.HTTPError:
        time.sleep(1)
t = must(c.post("/auth/register", json={"name": "Teste", "email": "t@t.co", "password": "senha-forte", "setup_code": "TESTE123"})).json()
c.headers["Authorization"] = f"Bearer {t['access_token']}"

print("Ollama:", must(c.post("/providers/ollama/test")).json())
must(c.put("/providers/ollama", json={"model": "qwen2.5:3b"}))
start = time.time()
ask = "Crie uma música engraçada sobre um analista de TI que está saindo de férias e deixando todos os problemas para os colegas. Quero uma batida de funk brasileiro."
r = must(c.post("/assistant/chat", json={"provider": "ollama", "messages": [{"role": "user", "content": ask}]})).json()
print(f"Conversa em {time.time() - start:.0f}s:\n{json.dumps(r, ensure_ascii=False, indent=1)}")
draft = r["draft"]
linhas = [x for x in draft["lyrics"].splitlines() if x.strip() and not x.startswith("[")]
boas = len(linhas) >= 4
for ideia in ("Um sertanejo para o aniversário de casamento dos meus pais", "Uma canção de ninar para a Helena", "Um pagode sobre o churrasco de domingo"):
    d = must(c.post("/assistant/chat", json={"provider": "ollama", "messages": [{"role": "user", "content": ideia}]})).json()["draft"] or {}
    n = [x for x in d.get("lyrics", "").splitlines() if x.strip() and not x.startswith("[")]
    boas += len(n) >= 4
    print(f"--- {ideia}: {len(n)} linhas, {d.get('genre')}, {d.get('language')}\n{d.get('lyrics')}")
print(f"Letras aproveitáveis: {boas} de 4")
assert draft["title"] and boas >= 3, "o assistente não criou a letra"
r2 = must(c.post("/assistant/chat", json={"provider": "ollama", "draft": draft, "messages": [{"role": "user", "content": ask}, {"role": "assistant", "content": r["reply"]}, {"role": "user", "content": "Mude o título para Chamado Fechado."}]})).json()
print("Revisão:", r2["reply"], "|", (r2["draft"] or {}).get("title"))

print("Esperando o ACE-Step carregar o modelo...")
end = time.time() + 3600
while True:
    check = must(c.post("/providers/ace_step/test")).json()
    if check["ok"]:
        break
    assert time.time() < end, check
    time.sleep(15)
print("ACE-Step:", check)

lyrics = ("[Verso 1]\nO chamado tocou, eu já fui embora\nDesliguei o crachá, tô de férias agora\n\n"
          "[Refrão]\nReinicia aí, reinicia aí\nO analista de TI já não tá mais aqui")
comp = {**draft, "title": "Férias do Analista de TI", "lyrics": lyrics, "genre": "Funk brasileiro", "vocals": ["Voz masculina"], "duration_s": 30, "bpm": 130, "seed": 42, "quality": "Padrão"}
tid = str(uuid.uuid4())
start = time.time()
must(c.post("/generations", json={"id": tid, "provider": "ace_step", "composition": comp, "versions": 1}))
last = ""
while True:
    g = must(c.get(f"/generations/{tid}")).json()
    if g["status"] != last:
        last = g["status"]
        print(f"{time.time() - start:6.0f}s  {last}")
    if last in ("completed", "failed", "cancelled"):
        break
    assert time.time() - start < 7200
    time.sleep(5)
assert last == "completed", g["error"]
s = g["songs"][0]
print(json.dumps({k: v for k, v in s.items() if k != "params"}, ensure_ascii=False), s["params"]["result"])
assert abs(s["duration_ms"] - 30000) < 3000, s["duration_ms"]
(OUT / "musica-original.mp3").write_bytes(must(c.get(f"/songs/{s['id']}/audio")).content)
for f in ("mp3", "wav", "aac"):
    data = must(c.get(f"/songs/{s['id']}/export", params={"format": f})).content
    print(f, len(data))
    (OUT / f"exportada.{'m4a' if f == 'aac' else f}").write_bytes(data)
(OUT / "resultado.json").write_text(json.dumps({"conversa": r, "revisao": r2, "tarefa": g}, ensure_ascii=False, indent=1))
print("MOTOR REAL: OK")
