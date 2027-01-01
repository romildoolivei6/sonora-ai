# Modelos

Os arquivos vêm do Hugging Face. O aplicativo confere o código SHA-256 de cada um antes de usar, retoma downloads interrompidos e apaga o que chegar com defeito.

## Música

Todos os modelos de música usam duas partes comuns, de 1,1 GB no total, baixadas uma vez só.

| Modelo | Download | Memória no pico | Recomendado para |
|---|---|---|---|
| ACE-Step 1.5 Leve (Q4_K_M) | 2,4 GB | 1,85 GB (medido) | 4 a 8 GB |
| ACE-Step 1.5 Equilibrado (Q6_K) | 2,9 GB | cerca de 2,4 GB (estimado) | escolha manual |
| ACE-Step 1.5 Alta (Q8_0) | 3,4 GB | 3,26 GB (medido) | 12 GB ou mais |
| ACE-Step 1.5 XL (Q4_K_M) | 3,8 GB | cerca de 3,9 GB (estimado) | escolha manual, 16 GB |

O Equilibrado e o XL não são recomendados sozinhos porque demoram mais.

## Letras

| Modelo | Download | Resultado nos testes |
|---|---|---|
| Gemma 4 E2B (Q4_0) | 2,8 GB | Letra com rima e sentido, no formato certo em 10 de 10 pedidos |
| Qwen 3.5 2B (Q4_0) | 1,1 GB | Letra fraca e repetitiva; só para celulares com 4 GB |

O Qwen 3.5 4B foi testado e ficou de fora: é maior, mais lento e escreveu pior que o Gemma.

## Como o aplicativo escolhe

1. Lê a memória, o espaço livre, as instruções do processador e quantos núcleos rápidos ele tem.
2. Marca cada modelo: **Roda bem** quando o pico usa até 40% da memória, **No limite** até 56%, e **Não cabe** acima disso.
3. Recomenda o melhor que roda bem. Se nenhum rodar bem, recomenda o mais leve que ainda cabe.

## Tempos medidos

Processador ARM de servidor (Neoverse N2), 4 núcleos, 8 etapas:

| Duração | Modelo | Criação | Montagem do áudio | Total |
|---|---|---|---|---|
| 30 s | Leve | 65 s | 108 s | 177 s |
| 30 s | Equilibrado | 116 s | 96 s (blocos maiores) | 215 s |

Um celular varia conforme o processador e o calor. Por isso a primeira previsão é uma estimativa; depois da primeira música, o aplicativo usa a velocidade medida no próprio aparelho.
