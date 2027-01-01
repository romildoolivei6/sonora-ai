# API do servidor

A documentação interativa, com todos os campos, fica em `http://SEU-SERVIDOR:8080/docs`. O arquivo OpenAPI fica em `/openapi.json`.

- Mande `Authorization: Bearer <access_token>` em tudo que exige login. O token vale 1 hora e é renovado em `/auth/refresh`.
- Erros trazem o campo `detail`, com texto pronto para mostrar à pessoa.
- Estados da geração: `waiting`, `preparing`, `generating`, `processing`, `completed`, `cancelled` e `failed`. Não há porcentagem, porque os motores não informam o progresso real.

## Servidor

| Endpoint | O que faz |
|---|---|
| `GET /health` | Estado do servidor. Sem login |
| `GET /diagnostics` | Versão, disco, FFmpeg e contagens. Só administrador |

## Conta

| Endpoint | O que faz |
|---|---|
| `POST /auth/register` | Cria conta. A primeira exige o código de instalação |
| `POST /auth/login` | Entra e devolve os tokens |
| `POST /auth/refresh` | Troca o par de tokens |
| `POST /auth/logout` | Encerra a sessão |
| `GET /me` | Dados da conta |
| `POST /me/delete` | Apaga a conta, as músicas, as capas, os projetos e as tarefas da pessoa. |

## Provedores

| Endpoint | O que faz |
|---|---|
| `GET /providers` | Provedores e o que cada um aceita |
| `PUT /providers/{pid}` | Endereço, chave, modelo e opções. Só administrador |
| `POST /providers/{pid}/test` | Consulta o provedor de verdade. Não gera nada nem consome créditos. |

## Letras

| Endpoint | O que faz |
|---|---|
| `POST /assistant/chat` | Conversa com o produtor virtual |
| `POST /lyrics` | Criar, melhorar, trocar refrão, reescrever trecho e sugerir títulos |

## Projetos

| Endpoint | O que faz |
|---|---|
| `GET /projects` | Lista os projetos |
| `PUT /projects/{pid}` | Cria ou atualiza. Se o servidor já tiver uma versão mais nova, ela é mantida e devolvida. |

## Geração

| Endpoint | O que faz |
|---|---|
| `POST /generations/estimate` | Valida e estima o custo, sem gerar |
| `POST /generations` | Cria a tarefa. Repetir o mesmo `id` devolve a mesma tarefa |
| `GET /generations` | Tarefas recentes |
| `GET /generations/{tid}` | Uma tarefa e suas músicas |
| `POST /generations/{tid}/cancel` | Cancela, quando o motor permite |
| `GET /watch/{token}` | Estado de uma única tarefa, sem login. Usado pelo aviso em segundo plano do Android. |
| `GET /events` | Atualizações das tarefas em tempo real (Server-Sent Events). |

## Biblioteca

| Endpoint | O que faz |
|---|---|
| `GET /library` | Músicas da conta |
| `PATCH /songs/{sid}` | Renomeia |
| `DELETE /songs/{sid}` | Apaga música e capa |
| `GET /songs/{sid}/audio` | Arquivo original |
| `GET /songs/{sid}/export` | Converte com FFmpeg e grava título, letra e capa quando o formato permite. |

## Capas

| Endpoint | O que faz |
|---|---|
| `PUT /songs/{sid}/cover` | Envia a capa |
| `GET /songs/{sid}/cover` | Baixa a capa |
| `POST /covers` | Gera uma imagem por IA. Consome saldo do provedor. |
