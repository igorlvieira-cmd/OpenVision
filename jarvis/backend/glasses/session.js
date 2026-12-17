import http from 'node:http';
import { randomUUID } from 'node:crypto';
import { WebSocketServer } from 'ws';
import { TranscriptBuffer } from '../conversation/transcript.js';
import { destinoCanonico, destinoPermitido } from './agentsGate.js';
import { createBackoff } from './backoff.js';
import { normalizeFlags } from './flags.js';
import { formatMemory, selectMemory } from './memoria.js';
import { screenAggregates } from './personalData.js';
import {
  errorEvent,
  geminiToClientEvents,
  interpretClientEvent,
  sessionCreatedEvent,
  sessionUpdatedEvent,
} from './protocol.js';
import {
  afirmaDelegacao,
  cardFromToolArgs,
  composeInstructions,
  glassesTools,
  LIVE_MODEL,
  phoneDecision,
} from './rules.js';

const TERMINAL = new Set(['concluida', 'erro']);

/** Janela em que um quadro ao vivo ainda entra no mesmo turno da pergunta. */
export const QUADRO_RECENTE_MS = 10_000;

const TEXTO_QUADRO = 'Descreva o que está na imagem, em português, bem curto.';

export async function runCalendarTool(calendar, name, args = {}) {
  if (name === 'calendar_delete_event' && args.confirmed !== true) {
    return 'Não apaguei nada. Confirme em voz alta que posso apagar esse compromisso e eu só apago depois disso.';
  }
  if (!calendar?.runTool) return 'A agenda ainda não está ligada. Conecte o Google no servidor quando quiser usá-la.';
  return calendar.runTool(name, args);
}

export function createGlassesRealtimeSession(options) {
  const flags = normalizeFlags(options.flags || {});
  const send = options.send || (() => {});
  const now = options.now || (() => Date.now());
  const schedule = options.schedule || ((fn, ms) => setTimeout(fn, ms));
  const sessionId = randomUUID();
  const state = {
    flags,
    send,
    now,
    schedule,
    bridge: options.bridge || null,
    cost: options.cost || null,
    calendar: options.calendar || null,
    createClient: options.createClient,
    model: options.model || process.env.GEMINI_LIVE_MODEL || LIVE_MODEL,
    backoff: options.backoff || createBackoff({
      baseMs: options.baseMs ?? 1000,
      capMs: options.capMs ?? 60_000,
    }),
    pollMs: options.pollMs ?? 1000,
    phoneTimeoutMs: options.phoneTimeoutMs ?? 20_000,
    resumo: '',
    memoriaTexto: '',
    delegouDesdeFala: false,
    gemini: null,
    connects: 0,
    connecting: false,
    closingGemini: false,
    closed: false,
    accepted: false,
    startedAt: 0,
    falas: [],
    tasks: new Map(),
    phoneWait: new Map(),
    promptedImage: false,
    ultimoQuadro: null,
    userSpeech: new TranscriptBuffer(),
    jarvisSpeech: new TranscriptBuffer(),
    timer: null,
  };

  function emit(event) {
    try { send(event); } catch { /* the socket may already be gone */ }
  }

  function note(papel, texto) {
    const clean = String(texto || '').trim();
    if (!clean) return;
    state.falas.push({ papel, texto: clean, em: new Date(now()).toISOString() });
  }

  async function connectGemini() {
    if (state.closed || state.connecting) return;
    if (flags.quotaBackoff && state.backoff.stopped) return;
    state.connecting = true;
    try {
      const client = await state.createClient();
      const session = await client.live.connect({
        model: state.model,
        config: {
          responseModalities: ['AUDIO'],
          speechConfig: {
            languageCode: 'pt-BR',
            voiceConfig: { prebuiltVoiceConfig: { voiceName: 'Kore' } },
          },
          systemInstruction: composeInstructions(state.resumo, {
            memoria: state.memoriaTexto,
            memoriaLigada: flags.memoria,
            tecnico: flags.tecnico === true && flags.bridge === true,
            painel: flags.businessPanel === true,
            agora: new Date(now()),
          }),
          outputAudioTranscription: {},
          inputAudioTranscription: {},
          tools: glassesTools(flags),
        },
        callbacks: {
          onopen: () => {},
          onmessage: (message) => onGemini(message),
          onerror: (error) => emit(errorEvent(error?.message || 'Erro na voz.')),
          onclose: (event) => onGeminiClose(event || {}),
        },
      });
      if (session && !state.closed) {
        state.gemini = session;
        state.connects += 1;
      } else {
        try { session?.close?.(); } catch { /* already gone */ }
      }
    } catch (error) {
      emit(errorEvent(error?.message || 'Não conectei na voz.'));
    } finally {
      state.connecting = false;
    }
  }

  function onGeminiClose(event) {
    state.gemini = null;
    if (state.closed || state.closingGemini) return;
    if (!flags.quotaBackoff) {
      const texto = 'A sessão de voz caiu.';
      emit(errorEvent(texto));
      emit({ type: 'jarvis.falar', texto });
      return;
    }
    const decision = state.backoff.observe(event.code, event.reason);
    emit(errorEvent(decision.message));
    emit({ type: 'jarvis.falar', texto: decision.message });
    if (decision.reconnect) state.schedule(() => { connectGemini(); }, decision.delayMs);
  }

  const AVISO_SEM_DELEGAR = 'Não enviei isso. Ainda não chamei ninguém.';

  function registrarDelegacaoFalsa(texto) {
    console.warn(`[jarvis] delegacao sem ferramenta: ${texto}`);
    note('jarvis', AVISO_SEM_DELEGAR);
    emit({ type: 'jarvis.falar', texto: AVISO_SEM_DELEGAR });
  }

  async function onGemini(message) {
    const calls = message?.toolCall?.functionCalls || [];
    if (calls.some((call) => call?.name === 'delegar_tarefa')) state.delegouDesdeFala = true;
    const { events, speech } = geminiToClientEvents(message, {
      user: state.userSpeech,
      jarvis: state.jarvisSpeech,
    });
    for (const event of events) emit(event);
    if (speech.user) note('usuario', speech.user);
    if (speech.jarvis) {
      note('jarvis', speech.jarvis);
      if (afirmaDelegacao(speech.jarvis)) {
        if (!state.delegouDesdeFala) registrarDelegacaoFalsa(speech.jarvis);
        state.delegouDesdeFala = false;
      }
    }
    for (const call of calls) {
      await handleTool(call);
    }
  }

  function toolReply(call, result) {
    const text = String(result || '').slice(0, 3500);
    try {
      state.gemini?.sendToolResponse?.({
        functionResponses: [{ id: call.id, name: call.name, response: { result: text } }],
      });
    } catch { /* the live session already closed */ }
  }

  async function handleTool(call) {
    const args = call?.args || {};
    if (call?.name === 'delegar_tarefa') return delegate(call, args);
    if (call?.name === 'lembrar') return remember(call, args);
    if (call?.name === 'show_business_dashboard') return business(call);
    if (call?.name === 'show_card') return showCard(call, args);
    if (call?.name === 'phone_action') return phone(call, args);
    if (String(call?.name || '').startsWith('calendar_')) {
      const result = flags.calendar
        ? await runCalendarTool(state.calendar, call.name, args)
        : 'A agenda está desligada neste servidor.';
      toolReply(call, result);
      return;
    }
    toolReply(call, 'Não sei fazer isso daqui.');
  }

  async function remember(call, args) {
    if (!flags.memoria || !state.bridge) {
      toolReply(call, 'A memória está desligada.');
      return;
    }
    const texto = String(args.texto || '').trim();
    if (!texto) {
      toolReply(call, 'Não havia um fato para guardar.');
      return;
    }
    try {
      await state.bridge.remember({ texto, fonte: 'jarvis' });
      toolReply(call, 'Pedi à ponte para guardar isso. Ela decide se fica.');
    } catch (error) {
      toolReply(call, `Não consegui guardar (${error.message}).`);
    }
  }

  async function delegate(call, args) {
    if (!flags.bridge || !state.bridge) {
      toolReply(call, 'A ponte está desligada. Não enviei a tarefa.');
      return;
    }
    if (!destinoPermitido(args.destino, flags)) {
      toolReply(call, flags.tecnico
        ? 'Só posso delegar para o Grok, a Muse ou o tecnico.'
        : 'Só posso delegar para o Grok ou a Muse.');
      return;
    }
    const destino = destinoCanonico(args.destino);
    const tarefa = String(args.tarefa || '').trim();
    let created;
    try {
      created = await state.bridge.delegate({ tarefa, destino });
    } catch (error) {
      toolReply(call, `Não consegui falar com a ponte (${error.message}).`);
      return;
    }
    const id = String(created?.id || randomUUID());
    const task = { id, tarefa, destino, status: created?.status || 'aceita', resultado: '' };
    state.tasks.set(id, task);
    emit({ type: 'jarvis.task', ...task });
    try { await state.bridge.feed(`Tarefa para ${destino}: ${tarefa.slice(0, 80)}`); } catch { /* feed is best-effort */ }
    toolReply(call, `Pedi ao ${destino}. O resultado chega depois. Diga isso em uma frase.`);
  }

  async function business(call) {
    if (!flags.businessPanel || !state.bridge) {
      toolReply(call, 'O painel da fábrica está desligado.');
      return;
    }
    let body;
    try {
      body = await state.bridge.aggregates();
    } catch (error) {
      toolReply(call, `Não consegui ler o painel (${error.message}).`);
      return;
    }
    const screened = screenAggregates(body);
    if (!screened.ok) {
      toolReply(call, screened.spoken);
      return;
    }
    emit(screened.card);
    toolReply(call, screened.spoken);
  }

  async function showCard(call, args) {
    const card = cardFromToolArgs(args);
    if (!card) {
      toolReply(call, 'Não montei um cartão. Responda em voz.');
      return;
    }
    emit(card);
    toolReply(call, `O cartão ${card.kind} está na tela. Conte o resumo em uma frase: ${card.summary}`);
  }

  function phone(call, args) {
    const decision = phoneDecision(args.action);
    if (decision.kind === 'refuse') {
      toolReply(call, decision.spoken);
      return Promise.resolve();
    }
    const id = `tel_${randomUUID()}`;
    return new Promise((resolve) => {
      const timer = setTimeout(() => {
        state.phoneWait.delete(id);
        toolReply(call, 'O telefone não respondeu.');
        resolve();
      }, state.phoneTimeoutMs);
      state.phoneWait.set(id, (result) => {
        clearTimeout(timer);
        state.phoneWait.delete(id);
        toolReply(call, result || 'Feito.');
        resolve();
      });
      emit({
        type: 'jarvis.phone_action',
        id,
        action: String(args.action || ''),
        value: String(args.value || ''),
        target: String(args.target || ''),
        text: String(args.text || ''),
        needs_confirmation: decision.needsConfirmation,
      });
    });
  }

  async function pollOnce() {
    if (!flags.bridge || !state.bridge) return;
    for (const task of state.tasks.values()) {
      if (TERMINAL.has(task.status)) continue;
      let body;
      try { body = await state.bridge.task(task.id); } catch { continue; }
      const status = String(body?.status || task.status);
      if (!TERMINAL.has(status)) {
        task.status = status;
        emit({ type: 'jarvis.task', ...task });
        continue;
      }
      task.status = status;
      task.resultado = String(body?.resultado || '');
      emit({ type: 'jarvis.task', ...task });
      try { await state.bridge.feed(`Resultado do ${task.destino}: ${task.resultado.slice(0, 80)}`); } catch { /* best-effort */ }
      const prompt = status === 'erro'
        ? `A tarefa para ${task.destino} falhou. Diga isso em uma frase: ${task.resultado}`
        : `A tarefa para ${task.destino} terminou. Diga o resultado em português, em uma ou duas frases:\n${task.resultado}`;
      try {
        state.gemini?.sendClientContent?.({
          turns: [{ role: 'user', parts: [{ text: prompt }] }],
          turnComplete: true,
        });
      } catch { /* said on screen even if the voice session is gone */ }
    }
  }

  function quadroRecente() {
    const quadro = state.ultimoQuadro;
    if (!quadro) return null;
    if (now() - quadro.em > QUADRO_RECENTE_MS) return null;
    return quadro;
  }

  function turnoUsuario(parts) {
    return { turns: [{ role: 'user', parts }], turnComplete: true };
  }

  function enviarTurno(parts) {
    state.gemini.sendClientContent?.(turnoUsuario(parts));
  }

  function partesComQuadro(data, texto) {
    return [
      { inlineData: { mimeType: 'image/jpeg', data } },
      { text: texto },
    ];
  }

  return {
    get connects() { return state.connects; },
    get resumo() { return state.resumo; },
    get falas() { return state.falas; },
    get backoff() { return state.backoff; },
    async start() {
      if (flags.costGuard && state.cost && !state.cost.allow()) {
        emit(errorEvent(state.cost.message));
        emit({ type: 'jarvis.falar', texto: state.cost.message });
        return { refused: true };
      }
      state.accepted = true;
      state.startedAt = now();
      emit(sessionCreatedEvent());
      if (flags.bridge && state.bridge) {
        try {
          const body = await state.bridge.context();
          state.resumo = String(body?.resumo || '');
        } catch { state.resumo = ''; }
      }
      if (flags.memoria && state.bridge) {
        try {
          const body = await state.bridge.memory();
          state.memoriaTexto = formatMemory(selectMemory(body));
        } catch { state.memoriaTexto = ''; }
      }
      if (state.createClient) await connectGemini();
      if (flags.bridge && state.pollMs > 0) state.timer = setInterval(() => { pollOnce(); }, state.pollMs);
      return { refused: false };
    },
    async handleClient(msg) {
      const op = interpretClientEvent(msg);
      if (op.op === 'session.update') {
        emit(sessionUpdatedEvent());
        return;
      }
      if (op.op === 'audio' && state.gemini && op.pcm?.length) {
        state.gemini.sendRealtimeInput?.({
          audio: { data: op.pcm.toString('base64'), mimeType: 'audio/pcm;rate=24000' },
        });
        return;
      }
      if (op.op === 'image' && state.gemini) {
        if (op.text) {
          state.promptedImage = true;
          enviarTurno(partesComQuadro(op.data, op.text));
          return;
        }
        state.gemini.sendRealtimeInput?.({ video: { mimeType: op.mime || 'image/jpeg', data: op.data } });
        state.promptedImage = false;
        state.ultimoQuadro = { data: op.data, em: now() };
        return;
      }
      if (op.op === 'text' && state.gemini && op.text) {
        state.promptedImage = true;
        const quadro = quadroRecente();
        const parts = quadro ? partesComQuadro(quadro.data, op.text) : [{ text: op.text }];
        enviarTurno(parts);
        return;
      }
      if (op.op === 'respond' && state.gemini && !state.promptedImage) {
        const quadro = quadroRecente();
        if (!quadro) return;
        state.promptedImage = true;
        enviarTurno(partesComQuadro(quadro.data, TEXTO_QUADRO));
        return;
      }
      if (op.op === 'cancel') {
        state.gemini?.sendRealtimeInput?.({ activityStart: {} });
        return;
      }
      if (op.op === 'phone_result') {
        state.phoneWait.get(op.id)?.(op.result);
      }
    },
    pollOnce,
    async end() {
      if (state.closed) return;
      state.closed = true;
      if (state.timer) clearInterval(state.timer);
      state.closingGemini = true;
      try { state.gemini?.close?.(); } catch { /* already closed */ }
      state.gemini = null;
      if (state.accepted && flags.costGuard && state.cost) state.cost.add(Math.max(0, now() - state.startedAt));
      if (flags.bridge && state.bridge && state.falas.length) {
        try {
          await state.bridge.transcript({
            sessao: sessionId,
            iniciada_em: new Date(state.startedAt).toISOString(),
            encerrada_em: new Date(now()).toISOString(),
            falas: state.falas,
          });
        } catch { /* the bridge records what it can; the glasses already hung up */ }
      }
    },
  };
}

function rejectUpgrade(socket, status, message) {
  const reason = status === 401 ? 'Unauthorized' : 'Forbidden';
  socket.write(`HTTP/1.1 ${status} ${reason}\r\ncontent-type: text/plain; charset=utf-8\r\nconnection: close\r\n\r\n${message}`);
  socket.destroy();
}

/** OpenAI-Realtime-compatible socket. Does nothing useful until openaiRealtime is on. */
export function attachRealtime({ server, flags, token, createSession }) {
  const on = normalizeFlags(flags).openaiRealtime;
  if (!on) {
    server.on('upgrade', (req, socket) => {
      const url = new URL(req.url || '/', 'http://127.0.0.1');
      if (url.pathname !== '/realtime' && url.pathname !== '/v1/realtime') {
        socket.destroy();
        return;
      }
      rejectUpgrade(socket, 403, 'A voz Jarvis para os óculos está desligada.');
    });
    return { attached: false };
  }
  const wss = new WebSocketServer({ noServer: true });
  server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url || '/', 'http://127.0.0.1');
    if (url.pathname !== '/realtime' && url.pathname !== '/v1/realtime') {
      socket.destroy();
      return;
    }
    const header = String(req.headers.authorization || '');
    const presented = header.startsWith('Bearer ') ? header.slice('Bearer '.length) : '';
    if (!token || presented !== token) {
      rejectUpgrade(socket, 401, 'Token recusado.');
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      const session = createSession((event) => {
        if (ws.readyState === 1) ws.send(JSON.stringify(event));
      });
      session.start().then((result) => {
        if (result.refused) ws.close(1008, 'limite');
      }).catch((error) => {
        try { ws.send(JSON.stringify(errorEvent(error.message))); } catch { /* socket gone */ }
      });
      ws.on('message', (data) => {
        let msg;
        try { msg = JSON.parse(data.toString()); } catch { return; }
        session.handleClient(msg);
      });
      ws.on('close', () => { session.end(); });
    });
  });
  return { attached: true };
}

export function createHttpServer() {
  return http.createServer();
}
