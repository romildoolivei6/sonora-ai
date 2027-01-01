# Funcionalidades

## Prontas

**Criação**
- Conversa com o assistente, com contexto do projeto, letra no próprio chat e ações rápidas.
- Modo avançado: gênero, subgênero, sentimento, voz, instrumentos, idioma, duração, versões, BPM, tom, compasso, energia, intensidade, produção, estilos a evitar, seed e qualidade. O que o motor não aceita aparece desligado, com o motivo.
- Editor de letras: partes, arrastar para reordenar, desfazer e refazer, versões, contador, salvamento automático, gerar, melhorar, trocar refrão, reescrever trecho e sugerir títulos.
- Aprovação da letra final e estimativa de custo antes de gerar.

**Geração**
- ACE-Step 1.5 e Eleven Music pelas APIs oficiais, com até 4 versões por pedido.
- Tarefas gravadas, retomadas depois de fechar o aplicativo ou reiniciar o servidor.
- Aviso do Android quando a música fica pronta, mesmo com o aplicativo fechado.
- Um pedido repetido não gera cobrança dupla. Andamento sem porcentagem inventada.

**Ouvir e organizar**
- Player em segundo plano, com controles na notificação, tela de bloqueio, fones e Bluetooth; fila, aleatório, repetição e velocidade.
- Onda e espectro medidos no áudio real.
- Letra na reprodução e sincronização linha a linha, feita pela pessoa.
- Biblioteca com pesquisa, filtros, ordenação, favoritos, playlists, importação e lixeira de 30 dias.
- Projetos com histórico, duplicação, comparação A/B no mesmo ponto da música e reaproveitamento de parâmetros.

**Capas e exportação**
- Capas desenhadas pelo aplicativo, da galeria ou por IA.
- MP3, WAV e AAC com título, letra e capa quando o formato permite; TXT e LRC.
- Downloads, WhatsApp, Telegram e menu do Android.

**Sistema**
- Tema claro, escuro e automático, com seis cores de destaque.
- Vários servidores, conta, backup e restauração, diagnóstico e verificação de atualizações.
- Funciona sem servidor para letras, projetos e músicas do aparelho.

## Limites conhecidos

| Item | Situação |
|---|---|
| Modo nuvem | Funciona com um servidor que você hospeda. Não existe um serviço Sonora AI pronto na internet |
| Letra sincronizada automática | Não feita. A documentação da ElevenLabs cita marcações de tempo, mas não descreve o formato. A sincronização é manual |
| Cancelar | Depende do motor. No Eleven Music, só enquanto está na fila |
| Converter músicas importadas | O áudio importado não sai do aparelho, então é exportado no formato original |
| Imitação de voz | O bloqueio reconhece pedidos explícitos por palavras. Não substitui a moderação dos provedores |
| Recuperar senha | Não há envio de e-mail. A senha é trocada no computador do servidor, com o comando descrito no manual de instalação |
| Redis e várias cópias do servidor | Não usados. A fila roda em um único processo |
| Mudanças futuras no banco do servidor | As tabelas são criadas sozinhas. Uma ferramenta de migração será necessária quando o formato mudar |
