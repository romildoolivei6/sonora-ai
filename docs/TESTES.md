# Testes

Resultados de 1º de janeiro de 2027. Nada aqui foi simulado: os modelos foram baixados e executados de verdade, salvo onde está escrito "motor de teste".

## Testes automáticos

63 testes, todos aprovados, com análise do código sem avisos:

- entendimento do pedido, letra colada, troca de estilo, voz e duração
- escolha do modelo conforme a memória e o processador
- download com queda de conexão, retomada e arquivo adulterado
- geração, cancelamento, falta de memória e arquivo de modelo com defeito (motor de teste)
- conversa criada na versão 1 aberta na versão 2
- escolha entre placa de vídeo e processador, teste de velocidade com conferência do som, várias versões, WAV, arranjador e alteração de músicas prontas
- telas do computador em 4 tamanhos, com letra ampliada, atalhos e diálogos
- telas do celular em 5 tamanhos, 2 temas e letra ampliada, com tamanho dos botões, rótulos e contraste

## Motores do APK em processador ARM

Os executáveis que vão no APK rodaram em um servidor ARM (Neoverse N2, 4 núcleos), sobre bibliotecas do Android 9 (imagem do Termux). O aplicativo em si não roda nesse teste.

| Item | Resultado |
|---|---|
| Música de 30 s, processador com `i8mm` | 168 s |
| Música de 30 s, processador sem `i8mm` | 165 s |
| Letra curta com o Gemma 4 | 4 s |
| Reconhecedor de voz ouvindo a música | português; entendeu quase toda a letra, com erros em algumas palavras |

Esse teste encontrou um travamento do motor de letras que o emulador não mostrava. Foi corrigido na compilação dos motores.

## Aplicativo em emuladores Android 12 e 16

Emuladores x86 com 8 GB de memória e os modelos de verdade:

| Item | Android 12 | Android 16 |
|---|---|---|
| Baixar os modelos, com pausa e retomada | sim | sim |
| Modo avião: letra e música criadas sem internet | sim | sim |
| Criação com a tela apagada e aviso no fim | sim | sim |
| Ouvir, salvar em Downloads e abrir o compartilhar | sim | sim |
| Instalar por cima da 1.0.0 e manter a conversa | sim | sim |
| APK final: criar e salvar música, reabrir sem travar | sim | sim |
| APK final: escrever a letra a partir do teclado | não terminou em 10 min | sim |

O último item do Android 12 ficou lento porque o próprio teste disputava o processador do emulador. Na mesma máquina, sem essa disputa, a letra saiu em 30 s.

O dono do projeto instalou a 2.0.0 em um Galaxy S25 FE e confirmou que funcionou.

## Windows

Instalador e aplicativo em um Windows Server, com 16 GB de memória, sem placa de vídeo e com placa de som virtual:

- o instalador não pede administrador, cria o atalho, atualiza por cima e desinstala sem apagar as músicas
- uma janela só, nenhuma janela preta e nenhum motor aberto depois de fechar
- pasta de dados com acento no nome
- download dos modelos, letra enviada com Enter, música em MP3 e em WAV, arranjador, refazer trecho e mudar estilo
- tocar, salvar duas vezes sem sobrescrever e cancelar no meio

| Tarefa, com 2 núcleos | Tempo |
|---|---|
| Letra com o Gemma 4 E2B | 75 s |
| Música de 20 s, modelo Leve | 92 s |
| Música de 20 s com arranjador, em WAV | 150 s |
| Refazer 7 s de uma música de 20 s | 189 s |
| Mudar o estilo de uma música de 20 s | 190 s |

## Placa de vídeo

Não havia placa de vídeo real para testar. O motor de Windows rodou com um Vulkan por software (Mesa lavapipe), que passa pelo mesmo código, mas é muito mais lento que o processador. Por isso não há número de velocidade para placas.

O teste encontrou um defeito: com as "matrizes cooperativas" ligadas, a música saía como ruído. Com elas desligadas, o som da placa ficou com 0,84 de correlação com o do processador, e um reconhecedor de voz entendeu a mesma letra. O aplicativo usa esse modo seguro por padrão. O teste de velocidade, em Configurações, compara o som da placa com o do processador e só liga o modo rápido se ele estiver certo.

## O que não foi testado

- **Placa de vídeo real**, da NVIDIA, AMD ou Intel: velocidade e compatibilidade.
- Celular físico: só houve a confirmação de uso do dono, sem medição de tempo, calor ou bateria.
- Windows 10 e 11 em computadores comuns; o teste foi no Windows Server.
- Modelos XL e Estúdio, arranjador 4B, e os Gemma E4B e 12B dentro do aplicativo. Os dois Gemma foram avaliados só em servidor.
- Celulares com 4 ou 6 GB de memória.
- Modelos Equilibrado, Alta e XL dentro do aplicativo. O Equilibrado e o Alta geraram música só no servidor ARM.
- Qwen 3.5 2B dentro do aplicativo; ele foi avaliado só no servidor ARM.
- Atualização pelo botão do aplicativo, porque ainda não há versão publicada no GitHub.
- Compartilhamento até o fim no WhatsApp e no Telegram. O menu do Android abriu com o arquivo certo.

## Correção sobre a versão 1

A documentação da 1.0.0 dizia que a letra com o qwen2.5:3b acertou 4 de 4. Uma rodada posterior acertou só 2 de 4.
