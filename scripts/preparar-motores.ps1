# Últimos ajustes nos motores: caminhos com acento (UTF-8), nenhuma janela preta ao abrir e as bibliotecas do Visual C++ ao lado.
$ErrorActionPreference = 'Stop'; $PSNativeCommandUseErrorActionPreference = $true
$m = "$(Split-Path $PSScriptRoot)\motores-windows"
@'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0"><application xmlns="urn:schemas-microsoft-com:asm.v3"><windowsSettings>
<activeCodePage xmlns="http://schemas.microsoft.com/SMI/2019/WindowsSettings">UTF-8</activeCodePage>
<longPathAware xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">true</longPathAware>
</windowsSettings></application></assembly>
'@ | Set-Content -Encoding utf8NoBOM "$env:TEMP\utf8.manifest"
Get-ChildItem "$m\letras" -Filter 'llama-*-impl.dll' | Where-Object Name -ne 'llama-server-impl.dll' | Remove-Item  # ferramentas que o aplicativo não usa
foreach ($e in Get-ChildItem $m -Recurse -Filter *.exe) {
  mt.exe -nologo -manifest "$env:TEMP\utf8.manifest" "-outputresource:$($e.FullName);1"
  editbin.exe /NOLOGO /SUBSYSTEM:WINDOWS $e.FullName
}
$crt = (Get-ChildItem "$env:VCToolsRedistDir\x64" -Directory -Filter 'Microsoft.VC*.CRT' | Select-Object -First 1).FullName
foreach ($d in "$m\musica", "$m\letras") { Copy-Item "$crt\*.dll" $d -Force }
"CRT=$crt" >> $env:GITHUB_ENV
