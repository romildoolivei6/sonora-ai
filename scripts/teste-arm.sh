#!/usr/bin/env bash
# Executa em um processador ARM os mesmos motores que vão no APK, sobre as bibliotecas do Android (imagem do Termux).
set -euo pipefail
L=${1:?pasta com os executáveis}; W=/tmp/arm; mkdir -p $W/m; chmod -R 777 $W; cp "$L"/*.so $W/; chmod 755 $W/*.so
H=https://huggingface.co
for f in acestep-v15-turbo-Q4_K_M.gguf Qwen3-Embedding-0.6B-Q8_0.gguf vae-BF16.gguf; do curl -fsSL -o $W/m/$f $H/Serveurperso/ACE-Step-1.5-GGUF/resolve/main/$f & done
curl -fsSL -o $W/m/gemma.gguf $H/unsloth/gemma-4-E2B-it-GGUF/resolve/main/gemma-4-E2B-it-Q4_0.gguf & wait
cat > $W/musica.json <<'J'
{"synth_model":"acestep-v15-turbo-Q4_K_M.gguf","caption":"Brazilian funk, baile funk, tamborzão beat, heavy bass, party, playful, humorous, male vocals, Brazilian Portuguese vocals, clear vocals, polished production","lyrics":"[Verse 1]\nO chamado tocou, eu já fui embora\nDesliguei o crachá, tô de férias agora\n\n[Chorus]\nReinicia aí, reinicia aí\nO analista de TI já não tá mais aqui","bpm":130,"duration":30,"timesignature":"4","vocal_language":"pt","inference_steps":8,"seed":42,"output_format":"mp3","mp3_bitrate":192}
J
chmod -R a+rwX $W
docker pull -q termux/termux-docker:aarch64
for v in 2 1; do
  ini=$(date +%s)
  docker run --rm -v $W:/w -w /w -e ACE_THREADS=4 -e TMPDIR=/w -e HOME=/w --entrypoint /w/libace_v$v.so termux/termux-docker:aarch64 --models /w/m --request /w/musica.json --vae-chunk 384 --vae-overlap 24 > $W/$v.log 2>&1 || { tail -30 $W/$v.log; exit 1; }
  echo "MOTOR de música v$v: $(( $(date +%s) - ini )) s"; grep -E "Step [18]/8|\[VAE\] Tile|Total:|Decode:|CPU|feature" $W/$v.log | head -20; mv $W/musica0.mp3 $W/v$v.mp3
done
docker run -d --name letras -p 8090:8090 -v $W:/w -w /w -e LLAMA_API_KEY=segredo -e TMPDIR=/w -e HOME=/w --entrypoint /w/libllama_v2.so termux/termux-docker:aarch64 -m /w/m/gemma.gguf -t 4 -c 3072 -np 1 -b 256 --host 0.0.0.0 --port 8090 --reasoning-budget 0 --no-webui --no-repack > /dev/null
for _ in $(seq 90); do curl -fs localhost:8090/health > /dev/null && break; sleep 1; done
test "$(curl -s -o /dev/null -w '%{http_code}' localhost:8090/v1/chat/completions -d '{}')" = 401 && echo "MOTOR de letras recusa quem não tem a senha"
ini=$(date +%s); curl -fsS localhost:8090/v1/chat/completions -H 'Authorization: Bearer segredo' -H 'content-type: application/json' -d '{"messages":[{"role":"user","content":"Escreva quatro versos curtos de samba sobre o mar."}],"max_tokens":200,"chat_template_kwargs":{"enable_thinking":false}}' | python3 -c "import json,sys;print(json.load(sys.stdin)['choices'][0]['message']['content'])" || { docker logs letras 2>&1 | tail -30; exit 1; }
echo "MOTOR de letras: $(( $(date +%s) - ini )) s"; docker rm -f letras > /dev/null
which ffmpeg > /dev/null || (sudo apt-get update -qq && sudo apt-get install -y -qq ffmpeg > /dev/null)
pip install -q --break-system-packages faster-whisper 2>/dev/null || pip install -q faster-whisper
python3 - <<'P'
import subprocess
import numpy
from faster_whisper import WhisperModel
m = WhisperModel("small", compute_type="int8")
for v in (2, 1):
    pcm = subprocess.run(["ffmpeg", "-v", "error", "-i", f"/tmp/arm/v{v}.mp3", "-f", "f32le", "-ac", "1", "-ar", "16000", "-"], capture_output=True).stdout
    s, i = m.transcribe(numpy.frombuffer(pcm, "float32"))
    print(f"OUVIDO v{v}:", i.language, round(i.language_probability, 2), " / ".join(x.text.strip() for x in s))
P
