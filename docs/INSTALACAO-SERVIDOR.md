# Instalação do servidor

## O que você precisa

- Um computador com Windows 10/11 ou Linux, ou um servidor na internet.
- [Docker](https://docs.docker.com/get-docker/). No Windows, instale o Docker Desktop e deixe-o aberto.
- Para gerar música no próprio computador: uma placa NVIDIA. Veja [Motores musicais](MOTORES.md).

O servidor do Sonora é leve. Quem exige placa de vídeo é o ACE-Step, que é separado e opcional.

## Instalar

**Linux**

```bash
bash scripts/iniciar.sh
```

**Windows**, no PowerShell, dentro da pasta do projeto:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\iniciar.ps1
```

Ao terminar, o script mostra o endereço para digitar no aplicativo e o código de instalação. O código é pedido só na criação da primeira conta, que vira a administradora. Para vê-lo de novo: `docker compose logs sonora`.

### O celular não conecta?

- O celular e o computador precisam estar na mesma rede Wi-Fi ou VPN.
- Use o endereço de rede do computador, como `192.168.0.10:8080`. `localhost` só vale no próprio computador.
- No Windows, permita a porta 8080 no Firewall para redes privadas.

## Usar fora de casa

**VPN (mais simples).** Instale o [Tailscale](https://tailscale.com/) no computador e no celular e use o endereço `100.x.x.x:8080` do computador. Não precisa abrir porta no roteador.

**Internet, com HTTPS.** Em um servidor com domínio apontado para ele, edite o `.env`:

```
SONORA_DOMAIN=sonora.seudominio.com.br
SONORA_TRUST_PROXY=true
SONORA_BIND=127.0.0.1
```

E suba com `docker compose --profile https up -d`. O certificado é emitido e renovado sozinho. As portas 80 e 443 precisam estar abertas.

O aplicativo recusa `http://` para endereços da internet, para a sua senha não trafegar sem proteção. Não exponha a porta 8080 diretamente.

## Sem Docker

Precisa de Python 3.12 ou mais novo e do FFmpeg.

```bash
cd backend
python -m venv .venv
. .venv/bin/activate            # Windows: .venv\Scripts\activate
pip install -r requirements.txt
uvicorn sonora.main:app --host 0.0.0.0 --port 8080
```

Os dados ficam em `backend/data`. Use sempre um único processo: a fila de geração fica na memória dele.

## Opções

Todas estão em `.env.example`, com explicação. As mais usadas:

| Variável | Para quê |
|---|---|
| `SONORA_PORT` | Porta, 8080 se não mudar |
| `SONORA_ALLOW_REGISTRATION` | `true` deixa outras pessoas criarem conta. Cada uma vê só as próprias músicas |
| `SONORA_GENERATIONS_PER_HOUR` | Limite de gerações por pessoa |
| `SONORA_DATABASE_URL` | PostgreSQL no lugar do SQLite |

Para PostgreSQL, preencha `POSTGRES_PASSWORD` e `SONORA_DATABASE_URL` e suba com `docker compose --profile postgres up -d`. Para uso pessoal, o SQLite basta. O servidor não usa Redis, porque a fila roda em um processo só e fica gravada no banco.

## Esqueci a senha

No computador do servidor:

```bash
docker compose exec sonora python -m sonora.trocar_senha pessoa@exemplo.com
```

## Backup e atualização

Tudo fica no volume `sonora-data`: banco, músicas, capas e a chave que protege as credenciais.

```bash
docker compose stop sonora
docker run --rm -v sonora-ai_sonora-data:/d -v "$PWD":/b alpine tar czf /b/sonora-backup.tgz -C /d .
docker compose start sonora
```

Guarde esse arquivo com cuidado, porque ele contém a chave de cifra. O nome do volume começa com o nome da pasta do projeto; confira com `docker volume ls`.

Para atualizar, baixe a versão nova do código e rode o script de novo. Os dados são mantidos.
