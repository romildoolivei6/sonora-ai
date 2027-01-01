#!/usr/bin/env bash
# Cria uma música inteira pelo caminho da placa de vídeo (Vulkan) e compara com a do processador.
set -euo pipefail
sudo apt-get update -qq; sudo apt-get install -y -qq libvulkan-dev glslc spirv-headers mesa-vulkan-drivers vulkan-tools ninja-build ffmpeg > /dev/null
export GGML_VK_VISIBLE_DEVICES=0; vulkaninfo --summary 2>/dev/null | grep -E "deviceName|apiVersion" || true
r=$PWD; w=/tmp/v; mkdir -p $w/m; cd $w; git clone -q https://github.com/ServeurpersoCom/acestep.cpp ace; git -C ace checkout -q dea01b490beb0a58dfd6d4b8d37bfb8392236176; git -C ace submodule update -q --init --depth 1; python3 $r/scripts/ajustar-ace.py ace/src
cmake -S ace -B b -G Ninja -DCMAKE_BUILD_TYPE=Release -DGGML_VULKAN=ON -DGGML_OPENMP=OFF > cmake.log || { tail -20 cmake.log; exit 1; }; cmake --build b --target ace-synth > build.log || { tail -30 build.log; exit 1; }
for f in acestep-v15-turbo-Q4_K_M.gguf Qwen3-Embedding-0.6B-Q8_0.gguf vae-BF16.gguf; do curl -fsSL -o m/$f https://huggingface.co/Serveurperso/ACE-Step-1.5-GGUF/resolve/main/$f & done; wait
cat > p.json <<'J'
{"synth_model":"acestep-v15-turbo-Q4_K_M.gguf","caption":"Brazilian funk, baile funk, heavy bass, male vocals, Brazilian Portuguese vocals, clear vocals","lyrics":"[Verse 1]\nO chamado tocou, eu já fui embora\nDesliguei o crachá, tô de férias agora","bpm":130,"duration":10,"timesignature":"4","keyscale":"A minor","vocal_language":"pt","inference_steps":8,"seed":42,"output_format":"wav16"}
J
for d in CPU Vulkan0; do cp p.json $d.json; ini=$(date +%s); timeout 5400 ./b/ace-synth --models m --request $d.json --device $d --vae-chunk 384 --vae-overlap 24 > $d.log 2>&1 || { tail -30 $d.log; exit 1; }; echo "PLACA $d: $(( $(date +%s) - ini )) s"; grep -E "\[Load\] .*backend:|Total:|Decode:" $d.log; done
pip install -q --break-system-packages faster-whisper numpy
python3 - <<'P'
import numpy as np, subprocess
from faster_whisper import WhisperModel
m = WhisperModel("small", compute_type="int8"); a = {}
for d in ("CPU", "Vulkan0"):
    a[d] = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", f"{d}0.wav", "-f", "f32le", "-ac", "1", "-ar", "16000", "-"], capture_output=True).stdout, "float32")
    s, i = m.transcribe(a[d]); print("OUVIDO", d, i.language, " / ".join(x.text.strip() for x in s))
n = min(map(len, a.values())); print("SEMELHANÇA", round(float(np.corrcoef(a["CPU"][:n], a["Vulkan0"][:n])[0, 1]), 3))
P
