# Sobe o servidor do Sonora AI no Windows e mostra o endereço e o código de instalação.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Write-Host 'Instale o Docker Desktop primeiro: https://docs.docker.com/desktop/'; exit 1 }
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
docker compose up -d --build
if ($LASTEXITCODE -ne 0) { exit 1 }
$linha = Select-String -Path .env -Pattern '^SONORA_PORT=(\d+)' | Select-Object -First 1
$porta = if ($linha) { $linha.Matches[0].Groups[1].Value } else { '8080' }
$saude = $null
foreach ($i in 1..60) { try { $saude = Invoke-RestMethod "http://127.0.0.1:$porta/health"; break } catch { Start-Sleep 1 } }
if (-not $saude) { Write-Host 'O servidor não respondeu. Veja: docker compose logs sonora'; exit 1 }
$ip = (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1).IPv4Address.IPAddress
Write-Host "`nServidor pronto. No aplicativo, use: http://${ip}:$porta"
if ($saude.needs_setup) {
  $codigo = docker compose exec -T sonora python -c 'from sonora.config import settings; print(settings().effective_setup_code)'
  Write-Host "Código de instalação para criar a primeira conta: $codigo"
}
