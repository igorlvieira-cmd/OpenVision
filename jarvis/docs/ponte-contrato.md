# Contrato da ponte

A ponte é um serviço Python em outro repositório. O Jarvis deste repositório só fala com ela por HTTP. Nada de segredo no código: a base é `BRIDGE_URL` e o token é `BRIDGE_TOKEN` (`Authorization: Bearer`).

Todas as rotas abaixo ficam nessa base. Exemplo: `BRIDGE_URL=https://ponte.exemplo` chama `https://ponte.exemplo/v1/contexto`.

O corpo é JSON. Erro: status 4xx ou 5xx e `{ "erro": "mensagem curta" }`. O Jarvis não grava memória própria. Quem guarda o que foi dito é a ponte, quando receber a transcrição.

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

Só `Grok` ou `Muse`. Qualquer outro destino é 400 e o Jarvis não insiste.

```json
{ "tarefa": "revisar o turno da manhã", "destino": "Grok" }
```

Resposta:

```json
{ "id": "t1", "status": "aceita" }
```

`status` começa em `aceita` ou `pendente`.

## GET /v1/tarefas/:id

O Jarvis consulta enquanto a tarefa não termina.

```json
{ "id": "t1", "status": "concluida", "resultado": "Texto curto do que o Grok fez." }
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
