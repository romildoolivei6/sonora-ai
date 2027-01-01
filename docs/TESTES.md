# Relatório de testes, versão 1.0.0

Data: 31/12/2026. Tudo foi executado nas máquinas do GitHub e em ambiente Linux. **Nenhum teste foi feito em celular físico.**

## Resumo

| O quê | Resultado |
|---|---|
| Servidor: testes automáticos | 53 de 53, em SQLite e em PostgreSQL |
| Servidor: instalação do zero com Docker, criação de conta e reinício | Passou |
| Aplicativo: `flutter analyze` | Sem erros nem avisos |
| Aplicativo: testes unitários, de integração e de interface | 34 de 34 |
| Emulador Android 12 e Android 16: fluxo completo | Passou nos dois |
| APK de release: instalar, abrir, reabrir e atualizar por cima | Passou nos dois |
| Geração com motor real, ACE-Step 1.5 | Passou |
| Letras com modelo real, qwen2.5:3b no Ollama | 4 de 4 aproveitáveis |

## Com motores reais

O fluxo `Motor real` sobe o ACE-Step 1.5 e o Ollama oficiais e percorre o servidor do Sonora: conversa, letra, geração, download e exportação. A máquina não tem placa de vídeo, então tudo roda no processador.

- Música de 30 segundos com voz, modelo `acestep-v15-turbo`: 8 min 40 s na primeira rodada e 5 min 37 s na segunda. Com placa de vídeo é muito mais rápido.
- O arquivo tem 30,0 s, volume médio de -16,7 LUFS e foi exportado em MP3, WAV e AAC com título e gênero.
- A primeira rodada mostrou que o modelo pequeno às vezes copia a instrução no lugar da letra. O servidor passou a perceber isso e pedir a letra de novo.

A qualidade musical não foi avaliada por ouvido humano, só por medição do áudio.

## No emulador

O aplicativo real conversa com o servidor real. O motor e o modelo de letras são de teste e respondem no formato oficial com um tom fixo.

1. Primeira execução, conexão, criação da conta e escolha do modelo.
2. Conversa, letra, aprovação com custo, geração e download.
3. Reprodução, com onda e espectro calculados no áudio baixado, letra, favorito e pausa.
4. Música tocando com o aplicativo fora da tela, com título na central de mídia e pausa por botão de mídia.
5. Aviso de música pronta com o aplicativo fora da tela.
6. Modo avião: música baixada toca, e a conexão volta depois.
7. Exportação em três formatos, gravação em Downloads, importação de áudio, backup e restauração.
8. Sessão procurada em todos os arquivos do aplicativo: não aparece legível.

Interface: 26 telas abertas em 320x640, 384x832, 384x832 com letra 1,6 vez maior e na horizontal, sem texto estourando.

O APK entregue tem o mesmo conteúdo do que foi testado, conferido arquivo por arquivo. Só a assinatura mudou: os testes usaram uma chave provisória.

## Defeitos encontrados e corrigidos

- O APK de release travava ao abrir, porque o otimizador removia uma classe usada pelo aviso em segundo plano.
- O download não avisava que tinha terminado, e a música não começava a tocar.
- Faltava uma dependência na instalação limpa do servidor.
- A barra de posição do player tinha um erro de acessibilidade.
- A restauração de backup contava itens que já existiam.

## Não testado

| Item | Por quê |
|---|---|
| Eleven Music | Não há chave, e gerar consome créditos pagos. O pedido segue a documentação oficial e foi testado contra um servidor que valida os limites dela |
| Google Gemini, OpenAI, Anthropic Claude e capas por IA | Não há chaves. Testados só contra servidores falsos |
| ACE-Step com placa NVIDIA e `docker-compose.gpu.yml` | Não há placa disponível. O arquivo foi só validado |
| Celular físico, fones e Bluetooth | Não há aparelho |
| Envio pelo WhatsApp e Telegram, seletor de arquivos e galeria | Dependem de outros aplicativos e de toque em telas do sistema |
| Verificar atualizações, baixar e instalar | Precisa de uma release pública no GitHub |
| HTTPS com domínio, perfil `https` | Precisa de um domínio |
| Script do Windows | Escrito, mas não executado |
