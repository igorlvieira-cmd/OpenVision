# Contrato da ponte

A ponte é um serviço Python em outro repositório. O Jarvis deste repositório só fala com ela por HTTP. Nada de segredo no código: a base é `BRIDGE_URL` e o token é `BRIDGE_TOKEN` (`Authorization: Bearer`).

Todas as rotas abaixo ficam nessa base. Exemplo: `BRIDGE_URL=https://ponte.exemplo` chama `https://ponte.exemplo/v1/contexto`.

O corpo é JSON. Erro: status 4xx ou 5xx e `{ "erro": "mensagem curta" }`. A memória durável fica na ponte. O Jarvis só a lê quando `JARVIS_MEMORIA` está ligado, e nunca manda item sensível para o modelo.

## GET /v1/contexto

No começo de cada sessão de voz.

Resposta:

```json
{ "resumo": "Texto curto, em português, para o Jarvis usar só nesta sessão." }
```

`resumo` vazio é válido.

## POST /v1/transcricao

No fim da sessão, se alguém falou.

```json
{
  "sessao": "uuid",
  "iniciada_em": "2026-12-16T12:00:00.000Z",
  "encerrada_em": "2026-12-16T12:04:00.000Z",
  "falas": [
    { "papel": "usuario", "texto": "bom dia", "em": "2026-12-16T12:00:02.000Z" },
    { "papel": "jarvis", "texto": "Bom dia.", "em": "2026-12-16T12:00:04.000Z" }
  ]
}
```

`papel` é `usuario` ou `jarvis`. Resposta: `{ "ok": true }`.

## POST /v1/delegar

O mesmo Bearer `BRIDGE_TOKEN` e a mesma base `BRIDGE_URL`. `destino` é `Grok` ou `Muse`. Com `JARVIS_TECNICO=1` também pode ser `tecnico`, o id do diretor técnico da fábrica. Qualquer outro valor o Jarvis não envia. Codex e ChatGPT não são destinos.

```json
{ "tarefa": "revisar o turno da manhã", "destino": "Grok" }
```

```json
{ "tarefa": "a esteira 2 parou no sensor", "destino": "tecnico" }
```

Quando `destino` é `tecnico`, a ponte encaminha a tarefa para o chat do diretor técnico. Não abre outro agente. A resposta volta no mesmo contrato de tarefa, em `GET /v1/tarefas/:id`.

Resposta:

```json
{ "id": "t1", "status": "aceita" }
```

`status` começa em `aceita` ou `pendente`.

## GET /v1/tarefas/:id

O Jarvis consulta enquanto a tarefa não termina.

```json
{ "id": "t1", "status": "concluida", "resultado": "Texto curto do que o Grok, a Muse ou o tecnico fez." }
```

`status`: `aceita`, `pendente`, `concluida` ou `erro`. `concluida` e `erro` encerram a consulta. `resultado` é o texto que o Jarvis fala para o Igor.

## POST /v1/feed

Uma linha curta, para o feed da ponte. Não é a transcrição inteira.

```json
{ "texto": "Tarefa para Grok: revisar o turno" }
```

Resposta: `{ "ok": true }`.

## GET /v1/fabrica/agregados

Só números da fábrica. Sem paciente, CPF, telefone, e-mail, prontuário ou endereço.

```json
{
  "periodo": "hoje",
  "numeros": { "pecas": 120, "turnos": 2, "paradas": 1 }
}
```

Se vier campo ou valor de pessoa, o Jarvis recusa o painel e não repete o dado.

## GET /v1/memoria

Só quando `JARVIS_MEMORIA=1`. No começo da sessão. O mesmo Bearer `BRIDGE_TOKEN`.

Resposta: uma lista, ou `{ "itens": [ ... ] }`. Cada item:

```json
{
  "id": "m1",
  "texto": "Igor opera na segunda de manhã.",
  "fonte": "grok",
  "atualizado_em": "2026-12-16T12:00:00.000Z",
  "sensivel": false
}
```

`fonte` é `grok` ou `muse` (o que esses agentes gravaram). `sensivel: true` não entra no contexto do modelo. Texto que pareça CPF, e-mail ou telefone também não entra, mesmo com `sensivel: false`. O Jarvis usa no máximo os 40 itens mais recentes e cerca de 8000 caracteres (~2000 tokens).

## POST /v1/memoria

Quando o Igor pede para guardar um fato, a ferramenta `lembrar` manda:

```json
{ "texto": "opera na segunda de manhã", "fonte": "jarvis" }
```

A ponte decide se fica. Resposta sugerida: `{ "id": "m2", "guardado": true }`. `guardado: false` também é válido. O Jarvis não grava o fato no próprio disco.
