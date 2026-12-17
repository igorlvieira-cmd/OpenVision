# Jarvis nos óculos do Igor

Voz em tempo real para os Meta glasses. O app abre um WebSocket no formato OpenAI Realtime. Este servidor traduz para o Gemini Live na nuvem (`gemini-3.8-live`, `pt-BR`).

Não há cliente de PC, avatar, modelo local nem agente de linha de comando. Tarefa sai para o Grok ou a Muse, pela ponte. Com `JARVIS_TECNICO=1`, engenharia da fábrica, servidor e esteira também vão para o `tecnico`, na mesma ponte.

Código de origem: [Jarvis Live](https://github.com/samukbg/Jarvis-Live), commit `9828e280eed918ba6e1d275fc98e9331581dc5ff`, licença MIT (`LICENSE`, `NOTICE`).

Cada função nova nasce desligada. Liga por variável de ambiente ou por um JSON em `JARVIS_FLAGS_FILE`.

## Subir no servidor Linux

Node 22, sem GPU. A porta 4000 fica livre para este processo. HTTPS fica na frente, num proxy. Instalar no servidor é decisão do Igor. Os passos, quando ele quiser:

1. Copiar a pasta `jarvis/` para o servidor.
2. Entrar em `jarvis/backend` e instalar: `npm ci`.
3. Copiar `jarvis/.env.example` para `jarvis/.env` e preencher `JARVIS_TOKEN`, `GEMINI_API_KEY` e, se for usar a ponte, `BRIDGE_URL` e `BRIDGE_TOKEN`.
4. Ligar o que for usar. Para a voz dos óculos:

```
JARVIS_OPENAI_REALTIME=1
JARVIS_BRIDGE=1
JARVIS_BUSINESS_PANEL=1
JARVIS_WEB_SEARCH=1
JARVIS_QUOTA_BACKOFF=1
JARVIS_COST_GUARD=1
JARVIS_CALENDAR=0
JARVIS_MEMORIA=0
JARVIS_TECNICO=0
```

A agenda continua em 0 até o Google estar conectado. Apagar um compromisso só acontece depois do sim falado.

5. Na pasta `jarvis/backend`: `node glasses/server.js`. O processo escuta em `0.0.0.0:4000`. `GET /saude` mostra o que está ligado.
6. HTTPS na frente, para o app usar `wss://`. Exemplo de Caddy, que faz TLS e repassa o WebSocket:

```
oculos.exemplo.com {
	reverse_proxy 127.0.0.1:4000
}
```

No app, a base do Jarvis é `https://oculos.exemplo.com` (sem `/v1` no fim) e o token é o `JARVIS_TOKEN`. O app chama `wss://oculos.exemplo.com/realtime?model=...`.

## Testes

Na pasta `jarvis/backend`, sem chamada paga:

```
npm test
npm run sabotage
```
