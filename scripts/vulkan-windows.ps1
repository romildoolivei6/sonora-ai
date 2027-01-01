# Instala o Vulkan SDK e, para testar sem placa de vídeo, o Vulkan por software do Mesa (lavapipe).
param([switch]$SoTeste)
$ErrorActionPreference = 'Stop'; $v = '1.4.313.2'; $t = $env:RUNNER_TEMP
if (!$SoTeste) {
  curl.exe -fsSL -o "$t\sdk.exe" "https://sdk.lunarg.com/sdk/download/$v/windows/vulkansdk-windows-X64-$v.exe"
  Start-Process -Wait "$t\sdk.exe" -ArgumentList '--accept-licenses', '--default-answer', '--confirm-command', 'install'
  "VULKAN_SDK=C:\VulkanSDK\$v" >> $env:GITHUB_ENV; "C:\VulkanSDK\$v\bin" >> $env:GITHUB_PATH
} else {
  curl.exe -fsSL -o "$t\rt.zip" "https://sdk.lunarg.com/sdk/download/1.4.370.0/windows/VulkanRT-X64-1.4.370.0-Components.zip"; Expand-Archive "$t\rt.zip" "$t\rt"
  Copy-Item (Get-ChildItem "$t\rt" -Recurse -Filter vulkan-1.dll | Where-Object FullName -match 'x64' | Select-Object -First 1).FullName C:\Windows\System32\
  if (!(Test-Path C:\Windows\System32\vulkan-1.dll)) { throw 'sem o carregador do Vulkan' }
  curl.exe -fsSL -o "$t\mesa.7z" https://github.com/pal1000/mesa-dist-win/releases/download/25.1.5/mesa3d-25.1.5-release-msvc.7z; 7z x "$t\mesa.7z" "-o$t\mesa" -y | Out-Null
  $icd = (Get-ChildItem "$t\mesa\x64" -Filter 'lvp_icd*.json' | Select-Object -First 1).FullName; # O carregador ignora VK_DRIVER_FILES em processos de administrador; o registro vale para todos.
  New-Item -Force HKLM:\SOFTWARE\Khronos\Vulkan\Drivers | Out-Null; New-ItemProperty -Force -Path HKLM:\SOFTWARE\Khronos\Vulkan\Drivers -Name $icd -Value 0 -PropertyType DWord | Out-Null
  $info = (Get-ChildItem "$t\rt" -Recurse -Filter vulkaninfo*.exe | Where-Object FullName -match 'x64' | Select-Object -First 1).FullName
  Write-Output "Vulkan por software: $icd"; if ($info) { & $info --summary 2>&1 | Select-Object -Last 25 }; exit 0
}
