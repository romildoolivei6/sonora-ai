# Compila os motores para Windows, com placa de vídeo (Vulkan) e todas as variantes de processador.
# Precisa do Visual Studio Build Tools, do Ninja, do Python e do Vulkan SDK. Rode em um terminal do desenvolvedor x64.
$ErrorActionPreference = 'Stop'; $PSNativeCommandUseErrorActionPreference = $true
$raiz = Split-Path $PSScriptRoot; $w = if ($env:WORK) { $env:WORK } else { "$env:TEMP\motores" }; $saida = "$raiz\motores-windows"
New-Item -ItemType Directory -Force $w, "$saida\musica", "$saida\letras" | Out-Null
$ACE = 'dea01b490beb0a58dfd6d4b8d37bfb8392236176'; $LLAMA = (Get-Content "$PSScriptRoot\llama-commit.txt").Trim()
if (!(Test-Path "$w\ace")) {
  git clone -q https://github.com/ServeurpersoCom/acestep.cpp "$w\ace"; git -C "$w\ace" checkout -q $ACE; git -C "$w\ace" submodule update -q --init --depth 1
  python "$PSScriptRoot\ajustar-ace.py" "$w\ace\src"
}
if (!(Test-Path "$w\llama")) { git init -q "$w\llama"; git -C "$w\llama" fetch -q --depth 1 https://github.com/ggml-org/llama.cpp $LLAMA; git -C "$w\llama" checkout -q FETCH_HEAD }
$comum = '-G', 'Ninja', '-DCMAKE_BUILD_TYPE=Release', '-DGGML_BACKEND_DL=ON', '-DGGML_NATIVE=OFF', '-DGGML_CPU_ALL_VARIANTS=ON', '-DGGML_OPENMP=OFF', '-DGGML_VULKAN=ON', '-DBUILD_SHARED_LIBS=ON'
cmake -S "$w\ace" -B "$w\b-ace" @comum | Select-Object -Last 3
cmake --build "$w\b-ace" | Select-Object -Last 3
cmake -S "$w\llama" -B "$w\b-llama" @comum -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_WEBUI=OFF | Select-Object -Last 3
cmake --build "$w\b-llama" --target llama-server | Select-Object -Last 3
# As variantes de processador e a placa de vídeo são bibliotecas carregadas ao abrir; o alvo acima não as inclui.
cmake --build "$w\b-llama" | Select-Object -Last 2
Copy-Item "$w\b-ace\ace-synth.exe", "$w\b-ace\ace-lm.exe", "$w\b-ace\mp3-codec.exe" "$saida\musica"; Get-ChildItem "$w\b-ace" -Filter 'ggml*.dll' | Copy-Item -Destination "$saida\musica"
Copy-Item "$w\b-llama\bin\llama-server.exe" "$saida\letras"; Get-ChildItem "$w\b-llama\bin" -Filter '*.dll' | Copy-Item -Destination "$saida\letras"
Get-ChildItem "$saida\musica", "$saida\letras" | Select-Object Name, Length | Format-Table -AutoSize
