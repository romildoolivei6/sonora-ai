# Sonora AI

Aplicativo Android em português que cria músicas cantadas **dentro do próprio celular**. Você conversa: conta a ideia ou cola uma letra pronta, confere e toca em gerar. A música aparece na conversa, com os botões de ouvir, baixar e compartilhar.

Não tem conta, servidor, chave de API, assinatura nem anúncio. A internet só é usada para baixar os modelos, uma vez, e para procurar atualizações quando você pede.

## O que o celular precisa ter

| Item | Mínimo | Confortável |
|---|---|---|
| Android | 10 | 12 ou mais novo |
| Processador | ARM de 64 bits com `dotprod` e `fp16` (a maioria dos lançados desde 2019) | com `i8mm` (a maioria dos topos de linha desde 2022) |
| Memória | 4 GB, no limite | 8 GB |
| Espaço | 3,5 GB | 7 GB |

Ao abrir, o aplicativo lê esses dados e recomenda a melhor combinação. A lista completa está em [docs/MODELOS.md](docs/MODELOS.md).

## Como funciona

| Parte | Tecnologia |
|---|---|
| Aplicativo | Flutter, com Kotlin para o serviço em segundo plano |
| Música e voz | [ACE-Step 1.5](https://github.com/ace-step/ACE-Step-1.5), pelo [acestep.cpp](https://github.com/ServeurpersoCom/acestep.cpp) |
| Letras | Gemma 4 E2B ou Qwen 3.5 2B, pelo [llama.cpp](https://github.com/ggml-org/llama.cpp) |

Os dois motores são programas em C++ dentro do APK, executados como processos separados. Se um deles falhar, o aplicativo continua aberto e explica o que houve. O andamento mostrado vem das mensagens do próprio motor.

```
app/lib/ai/        modelos, escolha por aparelho, download, motores e entendimento do pedido
app/lib/data/      banco local e estado
app/lib/ui/        conversa, cartão da música, modelos e menu
app/android/       leitura do aparelho, Downloads, compartilhar e serviço em segundo plano
scripts/           compilação dos motores e teste no emulador
```

## Compilar

```bash
export ANDROID_NDK=/caminho/do/ndk
bash scripts/compilar-motores.sh arm64-v8a
cd app && flutter pub get && flutter test
flutter build apk --release --target-platform android-arm64
```

Sem `app/android/key.properties`, o APK sai sem assinatura. A chave fica fora do repositório e precisa ser sempre a mesma para que uma versão instale por cima da outra.

## Documentação

- [Modelos e tempos](docs/MODELOS.md)
- [O que foi testado, e o que não foi](docs/TESTES.md)
- [Licenças](docs/LICENCAS.md)
- [Histórico de versões](CHANGELOG.md)

A versão 1, que usava um servidor próprio, está no histórico do Git até o commit `d1283a3`.
