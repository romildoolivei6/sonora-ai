#!/usr/bin/env bash
# Sobe o servidor do Sonora AI e mostra o endereço e o código de instalação.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v docker >/dev/null || { echo "Instale o Docker primeiro: https://docs.docker.com/get-docker/"; exit 1; }
[ -f .env ] || { cp .env.example .env; chmod 600 .env; }
docker compose up -d --build
porta=$(grep -E '^SONORA_PORT=' .env | cut -d= -f2 || true); porta=${porta:-8080}
for _ in $(seq 60); do
  if saude=$(curl -fs "http://127.0.0.1:$porta/health"); then break; fi
  sleep 1
done
[ -n "${saude:-}" ] || { echo "O servidor não respondeu. Veja: docker compose logs sonora"; exit 1; }
ip=$( (hostname -I 2>/dev/null || true) | awk '{print $1}')
echo
echo "Servidor pronto. No aplicativo, use: http://${ip:-IP-DESTE-COMPUTADOR}:$porta"
case "$saude" in *'"needs_setup":true'*)
  codigo=$(docker compose exec -T sonora python -c "from sonora.config import settings; print(settings().effective_setup_code)")
  echo "Código de instalação para criar a primeira conta: $codigo" ;;
esac
