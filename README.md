# Sonora AI

Aplicativo para Android e Windows, em português, que cria músicas cantadas **dentro do próprio aparelho**. Você conversa: conta a ideia ou cola uma letra pronta, confere e toca em gerar. A música aparece na conversa, com os botões de ouvir, baixar e compartilhar.

Não tem conta, servidor, chave de API, assinatura nem anúncio. A internet só é usada para baixar os modelos, uma vez, e para procurar atualizações quando você pede.

## No Windows

A mesma conversa do celular, com mais espaço e controle: painel de ajustes, letra editável ao lado, biblioteca em tabela, player fixo, várias versões por vez, refazer um trecho e mudar o estilo de uma música pronta.

| Item | Mínimo | Confortável |
|---|---|---|
| Windows | 10, versão 1903 ou mais nova, 64 bits | 11 |
| Memória | 8 GB | 16 GB |
| Placa de vídeo | não precisa | com Vulkan e 6 GB ou mais |
| Espaço | 6 GB | 20 GB, para ter vários modelos |

O instalador não pede administrador. Ele não tem assinatura digital paga, então o Windows pode mostrar o aviso do SmartScreen na primeira vez.

Músicas, conversas e modelos ficam em `%LOCALAPPDATA%\Sonora AI`. A variável `SONORA_DADOS` muda essa pasta.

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
app/lib/ui/desktop janela do computador: painéis, biblioteca, player e configurações
app/android/       leitura do aparelho, Downloads, compartilhar e serviço em segundo plano
app/windows/       janela, diálogos do sistema, barra de tarefas e avisos
scripts/           compilação dos motores e teste no emulador
```

## Compilar

```bash
export ANDROID_NDK=/caminho/do/ndk
bash scripts/compilar-motores.sh arm64-v8a
cd app && flutter pub get && flutter test
flutter build apk --release --target-platform android-arm64
```

Para Windows, em um terminal do Visual Studio com o Vulkan SDK:

```powershell
./scripts/compilar-motores-windows.ps1
./scripts/preparar-motores.ps1
cd app; flutter build windows --release
```

Sem `app/android/key.properties`, o APK sai sem assinatura. A chave fica fora do repositório e precisa ser sempre a mesma para que uma versão instale por cima da outra.

## Documentação

- [Modelos e tempos](docs/MODELOS.md)
- [O que foi testado, e o que não foi](docs/TESTES.md)
- [Licenças](docs/LICENCAS.md)
- [Histórico de versões](CHANGELOG.md)

A versão 1, que usava um servidor próprio, está no histórico do Git até o commit `d1283a3`.
