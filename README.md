# Sonora AI

Estúdio musical com inteligência artificial para Android. Você conta a ideia, o assistente escreve a letra, você aprova, e um motor musical gera a música completa. Também dá para escrever a letra à mão e controlar gênero, voz, instrumentos, andamento e tom.

São duas peças:

- **`app/`**: o aplicativo Android, em Flutter.
- **`backend/`**: o servidor, em FastAPI. Guarda as chaves dos provedores, fala com os motores e organiza a fila de geração. Você instala no seu computador ou em um servidor na internet.

Sem servidor, o aplicativo funciona para escrever letras, organizar projetos e ouvir músicas do aparelho. Gerar músicas exige o servidor com pelo menos um motor configurado.

## Começar

1. **Instale o APK** no celular (Android 10 ou mais novo).
2. **Suba o servidor**, com Docker instalado:
   - Linux: `bash scripts/iniciar.sh`
   - Windows: clique com o botão direito em `scripts/iniciar.ps1` e escolha Executar com o PowerShell.
3. O script mostra o **endereço** e o **código de instalação**. Digite os dois no aplicativo.
4. Em **Ajustes > Inteligência artificial**, configure um provedor de letras e um motor musical.

| Manual | Para quê |
|---|---|
| [Instalação do servidor](docs/INSTALACAO-SERVIDOR.md) | Windows, Linux, Docker, HTTPS, backup e atualização |
| [Motores musicais](docs/MOTORES.md) | ACE-Step 1.5 e Eleven Music |
| [Credenciais](docs/CREDENCIAIS.md) | Chaves de API, chave de assinatura e o que nunca publicar |
| [API do servidor](docs/API.md) | Endpoints |
| [Funcionalidades](docs/FUNCIONALIDADES.md) | O que está pronto e o que está pendente |
| [Relatório de testes](docs/TESTES.md) | O que foi testado, onde e como |
| [Licenças](docs/LICENCAS.md) | Dependências, motores e fontes |

## Desenvolvimento

```bash
# Servidor
cd backend
python -m venv .venv && . .venv/bin/activate
pip install -r requirements-dev.txt
pytest
uvicorn sonora.main:app --port 8080

# Aplicativo
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Sem `app/android/key.properties`, o APK de release sai sem assinatura. Veja [Credenciais](docs/CREDENCIAIS.md).

### Onde fica cada coisa

| Caminho | Conteúdo |
|---|---|
| `app/lib/data` | Modelos, banco local, cliente do servidor e regras do estúdio (`state.dart`) |
| `app/lib/services` | Player, capas desenhadas, espectro, atualização e ponte com o Android |
| `app/lib/ui` | Telas |
| `app/android/.../music` | Kotlin: arquivos, compartilhamento, análise do áudio e aviso em segundo plano |
| `backend/sonora/providers` | Um arquivo por tipo de provedor. Novos provedores herdam de `base.py` |
| `backend/sonora/runner.py` | Fila de geração, retomada e proteção contra cobrança dupla |

### Adicionar um motor musical

Crie uma classe que herde de `MusicGenerationProvider`, declare em `capabilities()` o que o motor aceita e registre em `providers/__init__.py`. O aplicativo lê essa declaração: parâmetros não aceitos aparecem desligados, com o motivo.
