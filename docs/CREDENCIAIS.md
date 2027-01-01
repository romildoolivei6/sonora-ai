# Credenciais

## Onde cada segredo fica

| Segredo | Onde fica | Proteção |
|---|---|---|
| Chaves dos provedores | No servidor, no banco | Cifradas. Nunca voltam para o aplicativo nem aparecem nos registros |
| Chave de cifra | `/data/.chave-secreta`, ou `SONORA_SECRET_KEY` | Permissão só do servidor |
| Sua senha | No servidor | Só o resumo Argon2 é guardado |
| Sessão do aplicativo | No celular | Cifrada com chave do Android Keystore |
| Chave de assinatura do APK | Fora do repositório, com você | Senha |

O APK não contém nenhuma chave de provedor.

Trocar o endereço de um provedor exige digitar a chave de novo. Assim ninguém a desvia para outro servidor.

## Chave de assinatura do aplicativo

Toda versão nova precisa ser assinada com a mesma chave. Sem ela, só dá para instalar a atualização desinstalando o aplicativo, o que apaga os dados.

- Guarde duas cópias fora do celular e do computador de trabalho, como um pen drive e um cofre de senhas.
- Nunca envie para o GitHub. O `.gitignore` já bloqueia `*.keystore`, `*.jks` e `key.properties`.

Para compilar já assinado, crie `app/android/key.properties`:

```
storeFile=/caminho/para/sonora.keystore
storePassword=...
keyAlias=sonora
keyPassword=...
```

Ou compile sem assinatura e assine depois, com as ferramentas do SDK do Android:

```bash
zipalign -P 16 4 app-release.apk alinhado.apk
apksigner sign --ks sonora.keystore --ks-key-alias sonora --out Sonora_AI_v1.0.0.apk alinhado.apk
```

## Publicar uma atualização

1. Aumente `version` em `app/pubspec.yaml`. Os dois números precisam subir, como `1.0.1+2`.
2. Anote as novidades no `CHANGELOG.md`, compile e assine com a mesma chave.
3. No GitHub, crie uma release com a tag `v1.0.1` e anexe o APK universal. Use só um arquivo `.apk` por release.

O botão **Verificar atualizações** lê essa release, mostra o texto dela, baixa o APK, confere o código SHA-256 informado pelo GitHub e pede a instalação ao Android. Só funciona com o repositório público.
