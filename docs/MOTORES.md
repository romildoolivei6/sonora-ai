# Motores musicais

A configuração é feita no aplicativo, em **Ajustes > Inteligência artificial**, pela conta administradora. Também dá para usar o `.env`.

| | ACE-Step 1.5 | Eleven Music |
|---|---|---|
| Onde roda | No seu computador ou servidor | Na ElevenLabs |
| Custo | Sem cobrança por música | Créditos do seu plano, que precisa ser pago |
| Precisa de | Placa de vídeo, na prática | Chave de API |
| Duração | 10 s a 10 min | 3 s a 10 min |
| BPM, tom e compasso | Parâmetros próprios | Enviados como texto de estilo, sem garantia |
| Estilos a evitar | Não aceita | Aceita |
| Cancelar | O Sonora para de acompanhar, mas o motor pode terminar | Só enquanto está na fila |

## ACE-Step 1.5

Código e pesos sob licença MIT: <https://github.com/ACE-Step/ACE-Step-1.5>. O projeto recomenda a partir de 4 GB de memória de vídeo e cerca de 10 GB livres em disco para os modelos principais. Modelos maiores pedem mais.

**Direto no computador**

```bash
# instale o uv: https://docs.astral.sh/uv/
git clone https://github.com/ACE-Step/ACE-Step-1.5.git
cd ACE-Step-1.5
uv sync
uv run acestep-api
```

Os modelos são baixados na primeira execução. O endereço é `http://localhost:8001`.

- Se o servidor do Sonora roda em Docker no mesmo computador, use `http://host.docker.internal:8001`. Para o contêiner alcançar o ACE-Step, inicie-o com `ACESTEP_API_HOST=0.0.0.0`.
- Com pouca memória de vídeo, use `ACESTEP_INIT_LLM=false` e `ACESTEP_OFFLOAD_TO_CPU=true`.
- Se outras pessoas têm acesso à rede, defina `ACESTEP_API_KEY` e informe a mesma chave no aplicativo.

**Junto com o Sonora, em Docker**, com placa NVIDIA e [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html):

```bash
docker compose -f docker-compose.yml -f docker-compose.gpu.yml up -d
```

O ACE-Step não publica imagem oficial. O `docker/acestep/Dockerfile` monta uma a partir do repositório deles. Esse caminho com GPU não foi testado: veja o [relatório](TESTES.md).

**Planejar com o modelo de linguagem**, na tela do provedor, ativa a opção `thinking` do ACE-Step. Só ligue se o modelo de linguagem dele estiver carregado.

## Eleven Music

1. Tenha um [plano pago](https://elevenlabs.io/pricing) na ElevenLabs. A API de música não funciona no gratuito.
2. Crie uma chave em <https://elevenlabs.io/app/settings/api-keys>, com acesso a música. Para ver o saldo no aplicativo, libere também a leitura do usuário.
3. No aplicativo, abra Eleven Music, cole a chave e toque em **Salvar e testar**. O teste só consulta o saldo e não gasta créditos.

Antes de gerar, o aplicativo mostra a estimativa. Ela usa 900 créditos por minuto, valor aproximado da página de preços. Se mudar, ajuste `SONORA_ELEVENLABS_CREDITS_PER_MINUTE`.

O servidor nunca repete sozinho um pedido pago. Se a conexão cair no meio, a tarefa avisa que os créditos podem ter sido consumidos, para você conferir antes de tentar de novo.

## Provedores de letras

| Provedor | O que informar |
|---|---|
| Google Gemini, OpenAI, Anthropic Claude | Chave de API |
| Ollama | Endereço, como `http://host.docker.internal:11434`. Sem custo |
| Compatível com OpenAI | Endereço terminado em `/v1` e a chave, se houver |

Depois de **Salvar e testar**, escolha o **modelo**. A lista vem do próprio provedor. Modelos pequenos do Ollama escrevem letras mais simples e às vezes erram o formato.

## Capas

O aplicativo desenha capas sozinho e aceita imagens da galeria. Para gerar com IA, configure **OpenAI Imagens** com uma chave da OpenAI. É cobrado por imagem.
