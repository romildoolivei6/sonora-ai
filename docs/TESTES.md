# Testes da versão 2.0.0

Resultados de 1º de janeiro de 2027. Nada aqui foi simulado: os modelos foram baixados e executados de verdade, salvo onde está escrito "motor de teste".

## Testes automáticos

37 testes, todos aprovados, com análise do código sem avisos:

- entendimento do pedido, letra colada, troca de estilo, voz e duração
- escolha do modelo conforme a memória e o processador
- download com queda de conexão, retomada e arquivo adulterado
- geração, cancelamento, falta de memória e arquivo de modelo com defeito (motor de teste)
- conversa criada na versão 1 aberta na versão 2
- telas em 5 tamanhos, 2 temas e letra ampliada, com tamanho dos botões, rótulos e contraste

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

RESULTADO_EMULADOR

## O que não foi testado

- **Celular físico.** Tempo real, aquecimento, consumo de bateria e memória com outros aplicativos abertos só serão conhecidos no aparelho.
- Celulares com 4 ou 6 GB de memória.
- Modelos Equilibrado, Alta e XL dentro do aplicativo. O Equilibrado e o Alta geraram música só no servidor ARM.
- Qwen 3.5 2B dentro do aplicativo; ele foi avaliado só no servidor ARM.
- Atualização pelo botão do aplicativo, porque ainda não há versão publicada no GitHub.
- Compartilhamento até o fim no WhatsApp e no Telegram. O menu do Android abriu com o arquivo certo.

## Correção sobre a versão 1

A documentação da 1.0.0 dizia que a letra com o qwen2.5:3b acertou 4 de 4. Uma rodada posterior acertou só 2 de 4.
