#!/usr/bin/env bash
# Roda os motores de Windows com os modelos de verdade: processador e placa de vídeo (aqui, Vulkan por software).
set -uo pipefail
M=$PWD/motores-windows; W=/d/teste; mkdir -p $W/m 2>/dev/null || W=/c/teste; mkdir -p $W/m; cd $W; H=https://huggingface.co
for f in acestep-v15-turbo-Q4_K_M.gguf Qwen3-Embedding-0.6B-Q8_0.gguf vae-BF16.gguf acestep-5Hz-lm-0.6B-Q8_0.gguf; do curl -fsSL -o m/$f $H/Serveurperso/ACE-Step-1.5-GGUF/resolve/main/$f & done
mkdir -p l; curl -fsSL -o l/gemma.gguf $H/unsloth/gemma-4-E2B-it-GGUF/resolve/main/gemma-4-E2B-it-Q4_0.gguf & wait; ls -la m l
export GGML_VK_VISIBLE_DEVICES=0  # aceita o Vulkan por software, que o motor ignora sozinho
echo "== dispositivos"; "$M/letras/llama-server.exe" --list-devices 2>&1 | tail -8
pedido() { python - "$@" <<'P'
import json, sys
d = {"synth_model": "acestep-v15-turbo-Q4_K_M.gguf", "lm_model": "acestep-5Hz-lm-0.6B-Q8_0.gguf", "caption": "Brazilian funk, baile funk, heavy bass, male vocals, Brazilian Portuguese vocals", "lyrics": "[Verse 1]\nO chamado tocou, eu já fui embora\nDesliguei o crachá, tô de férias agora\n\n[Chorus]\nReinicia aí, reinicia aí\nO analista de TI já não tá mais aqui",
     "bpm": 130, "duration": 20, "timesignature": "4", "keyscale": "A minor", "vocal_language": "pt", "inference_steps": 8, "seed": 42, "output_format": "mp3", "mp3_bitrate": 192}
d.update(json.loads(sys.argv[2])); json.dump(d, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False)
P
}
roda() { local n=$1; shift; local ini=$(date +%s); timeout 3000 "$@" > $n.log 2>&1; local c=$?; echo "== $n: código $c em $(( $(date +%s) - ini )) s"; grep -E "ggml_vulkan: [0-9]|load_backend|backend:|Total:|Decode:|FATAL|ERROR|Tile [0-9]+/|codes," $n.log | head -24; [ $c = 0 ] || tail -12 $n.log; }
pedido gpu.json '{"duration":10,"output_format":"wav16"}'; cp gpu.json curta.json; roda curta "$M/musica/ace-synth.exe" --models m --request curta.json --device CPU --vae-chunk 384 --vae-overlap 24
roda gpu env GGML_VK_DISABLE_COOPMAT=1 GGML_VK_DISABLE_COOPMAT2=1 "$M/musica/ace-synth.exe" --models m --request gpu.json --device Vulkan0 --vae-chunk 384 --vae-overlap 24
pedido cpu.json '{}'; roda cpu "$M/musica/ace-synth.exe" --models m --request cpu.json --device CPU --vae-chunk 384 --vae-overlap 24
pedido plano.json '{}'; roda plano "$M/musica/ace-lm.exe" --models m --request plano.json --device CPU; ls -la plano*; python -c "import json;d=json.load(open('plano0.json',encoding='utf-8'));print({k:(v if len(str(v))<90 else str(len(v))+' caracteres') for k,v in d.items()})"
pedido refaz.json '{"task_type":"repaint","repainting_start":5,"repainting_end":12}'; roda refaz "$M/musica/ace-synth.exe" --models m --request refaz.json --src-audio cpu0.mp3 --device CPU --vae-chunk 384 --vae-overlap 24
pedido estilo.json '{"task_type":"cover-nofsq","caption":"Brazilian forró, accordion, zabumba, triangle, festive, female vocals","audio_cover_strength":0.4,"output_format":"wav24"}'; roda estilo "$M/musica/ace-synth.exe" --models m --request estilo.json --src-audio cpu0.mp3 --ref-audio cpu0.mp3 --device CPU --vae-chunk 384 --vae-overlap 24
ls -la *.mp3 *.wav
LLAMA_API_KEY=x "$M/letras/llama-server.exe" -m l/gemma.gguf --device none -c 3072 -np 1 --port 8099 --reasoning-budget 0 --no-webui > letras.log 2>&1 & p=$!
for i in $(seq 90); do curl -fs localhost:8099/health > /dev/null && break; sleep 1; done
curl -s localhost:8099/v1/chat/completions -H 'Authorization: Bearer x' -H 'content-type: application/json' -d '{"messages":[{"role":"user","content":"Escreva dois versos de samba sobre o mar."}],"max_tokens":80,"chat_template_kwargs":{"enable_thinking":false}}' | tail -c 900; echo; grep -E "load_backend|error" letras.log | head; kill $p
which ffmpeg > /dev/null || choco install ffmpeg -y --no-progress | tail -1
pip install -q faster-whisper numpy 2>&1 | tail -1
python - <<'P'
import glob, subprocess, numpy
from faster_whisper import WhisperModel
m = WhisperModel("small", compute_type="int8")
le = lambda f: numpy.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", f, "-f", "f32le", "-ac", "1", "-ar", "48000", "-"], capture_output=True).stdout, "float32")
a, b = le("curta0.wav"), le("gpu0.wav"); n = min(len(a), len(b)); print("PLACA x PROCESSADOR, semelhança do som:", round(float(numpy.corrcoef(a[:n], b[:n])[0, 1]), 3))
for f in sorted(glob.glob("*.mp3") + glob.glob("*.wav")):
    pcm = subprocess.run(["ffmpeg", "-v", "error", "-i", f, "-f", "f32le", "-ac", "1", "-ar", "16000", "-"], capture_output=True).stdout
    s, i = m.transcribe(numpy.frombuffer(pcm, "float32")); print("OUVIDO", f, i.language, " / ".join(x.text.strip() for x in s).encode("ascii", "replace").decode())
P
