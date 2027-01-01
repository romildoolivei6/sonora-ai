#!/usr/bin/env bash
# Compila o acestep.cpp e o llama.cpp para Android e coloca os executáveis em app/android/app/src/main/jniLibs.
# Uso: ANDROID_NDK=/caminho/do/ndk bash scripts/compilar-motores.sh [arm64-v8a] [x86_64]
set -euo pipefail
ACE=dea01b490beb0a58dfd6d4b8d37bfb8392236176
LLAMA=${LLAMA_COMMIT:-$(cat "$(dirname "$0")/llama-commit.txt")}
raiz=$(cd "$(dirname "$0")/.." && pwd); w=${WORK:-/tmp/motores}; mkdir -p "$w"
[ -d "$w/ace" ] || { git clone -q https://github.com/ServeurpersoCom/acestep.cpp "$w/ace"; git -C "$w/ace" checkout -q $ACE; git -C "$w/ace" submodule update -q --init --depth 1
  python3 - "$w/ace/src" <<'P'
import pathlib, sys
src = pathlib.Path(sys.argv[1])
def patch(name, old, new):
    p = src / name; s = p.read_text(); assert s.count(old) == 1, (name, old); p.write_text(s.replace(old, new))
# Número de núcleos escolhido pelo aplicativo
patch("backend.h", "int n = (int) std::thread::hardware_concurrency() / 2;", 'const char * e = getenv("ACE_THREADS");\n    if (e && atoi(e) > 0) {\n        return atoi(e);\n    }\n    int n = (int) std::thread::hardware_concurrency() / 2;')
# Andamento da montagem do áudio, bloco a bloco
patch("vae.h", "        // Determine upsample factor from first tile\n", '        fprintf(stderr, "[VAE] Tile %d/%d\\n", i + 1, num_steps);\n\n        // Determine upsample factor from first tile\n')
P
}
[ -d "$w/llama" ] || { git init -q "$w/llama"; git -C "$w/llama" fetch -q --depth 1 https://github.com/ggml-org/llama.cpp $LLAMA; git -C "$w/llama" checkout -q FETCH_HEAD; }

# android-28 evita a memória por thread nativa (ELF TLS), que nem toda versão do sistema trata igual. O aplicativo exige Android 10.
compila() { # abi variante opções...
  local abi=$1 v=$2; shift 2; local out="$raiz/app/android/app/src/main/jniLibs/$abi"; mkdir -p "$out"
  local comum=(-G Ninja -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK/build/cmake/android.toolchain.cmake" -DANDROID_ABI=$abi -DANDROID_PLATFORM=android-28 -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release
    -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_LLAMAFILE=ON -DCMAKE_EXE_LINKER_FLAGS="-Wl,-z,max-page-size=16384" "$@")
  cmake -S "$w/ace" -B "$w/b/ace-$abi-$v" "${comum[@]}" > "$w/cmake.log" 2>&1 || { tail -30 "$w/cmake.log"; exit 1; }
  cmake --build "$w/b/ace-$abi-$v" --target ace-synth > "$w/build.log" 2>&1 || { grep -E "error|FAILED" -A6 "$w/build.log" | head -40; exit 1; }
  cmake -S "$w/llama" -B "$w/b/llama-$abi-$v" "${comum[@]}" -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_WEBUI=OFF > "$w/cmake.log" 2>&1 || { tail -30 "$w/cmake.log"; exit 1; }
  cmake --build "$w/b/llama-$abi-$v" --target llama-server > "$w/build.log" 2>&1 || { grep -E "error|FAILED" -A6 "$w/build.log" | head -40; exit 1; }
  local strip; strip=$(ls "$ANDROID_NDK"/toolchains/llvm/prebuilt/*/bin/llvm-strip)
  "$strip" -o "$out/libace_v$v.so" "$(find "$w/b/ace-$abi-$v" -name ace-synth -type f)"
  "$strip" -o "$out/libllama_v$v.so" "$(find "$w/b/llama-$abi-$v" -name llama-server -type f)"
  ls -la "$out"
}
for abi in "${@:-arm64-v8a}"; do case $abi in
  arm64-v8a) compila $abi 1 -DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16; compila $abi 2 -DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16+i8mm ;;
  x86_64) compila $abi 1 -DGGML_AVX=ON -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON -DGGML_BMI2=ON ;;
esac; done
