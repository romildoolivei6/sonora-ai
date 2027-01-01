"""Mede tempo e memória dos modelos locais em um processador ARM de 4 núcleos, parecido com os núcleos rápidos de um celular."""
import json
import pathlib
import re
import subprocess
import time

OUT = pathlib.Path("/tmp/medida")
OUT.mkdir(exist_ok=True)
LYR = ("[Verse 1]\nO chamado tocou, eu já fui embora\nDesliguei o crachá, tô de férias agora\n\n"
       "[Chorus]\nReinicia aí, reinicia aí\nO analista de TI já não tá mais aqui")
TAGS = "Brazilian funk, baile funk, tamborzão beat, playful, humorous, percussion, synthesizers, male vocals, Brazilian Portuguese vocals"


def run(cmd, **k):
    t = time.time()
    p = subprocess.run(["/usr/bin/time", "-v", *cmd], capture_output=True, text=True, errors="replace", **k)
    rss = int(re.search(r"Maximum resident set size \(kbytes\): (\d+)", p.stderr).group(1)) / 1024
    return p, time.time() - t, rss


rows = []
for build in ("comum", "blas", "kleidi"):
    for model, secs, chunk, over in ((("Q4_K_M", 30, 384, 24), ("Q4_K_M", 30, 384, 64), ("Q6_K", 30, 1024, 64)) if build == "blas" else (("Q4_K_M", 30, 384, 24),)):
        name = f"{build}-{model}-{secs}s-v{chunk}-{over}"
        req = OUT / f"{name}.json"
        req.write_text(json.dumps({"caption": TAGS, "lyrics": LYR, "bpm": 130, "duration": secs, "keyscale": "A minor", "timesignature": "4", "vocal_language": "pt",
                                   "inference_steps": 8, "seed": 42, "synth_model": f"acestep-v15-turbo-{model}.gguf", "output_format": "mp3", "mp3_bitrate": 192}))
        p, t, rss = run([f"/tmp/ace/{build}/ace-synth", "--models", "/tmp/m", "--request", str(req), "--vae-chunk", str(chunk), "--vae-overlap", str(over)])
        (OUT / f"{name}.log").write_text(p.stderr)
        rows.append((name, round(t), round(rss), p.returncode))
        print(rows[-1], flush=True)
        print("\n".join(x for x in p.stderr.splitlines() if re.search(r"Total|Decode:|FATAL|ERROR", x))[:1500], flush=True)
