import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs';
import WebSocket from 'ws';
import { TranscriptBuffer } from '../conversation/transcript.js';
import { destinoCanonico, destinoPermitido } from './agentsGate.js';
import { createBackoff } from './backoff.js';
import { createBridgeClient } from './bridge.js';
import { createCostGuard } from './costGuard.js';
import { loadFlags } from './flags.js';
import { screenAggregates } from './personalData.js';
import {
  geminiToClientEvents,
  interpretClientEvent,
  sessionCreatedEvent,
} from './protocol.js';
import { formatMemory, MEMORY_CHAR_CAP, MEMORY_ITEM_CAP, selectMemory } from './memoria.js';
import { afirmaDelegacao, composeInstructions, glassesTools, horaBahia } from './rules.js';
import { createGlassesRealtimeSession, QUADRO_RECENTE_MS, runCalendarTool } from './session.js';
import { listen } from './server.js';

function fakeGemini() {
  const calls = [];
  const box = { config: null, callbacks: null };
  const live = {
    sendRealtimeInput: (msg) => calls.push(msg),
    sendToolResponse: (msg) => calls.push({ tool: msg }),
    sendClientContent: (msg) => calls.push({ text: msg }),
    close() { calls.push({ closed: true }); },
  };
  return {
    calls,
    box,
    createClient: () => ({
      live: {
        connect: async (opts) => {
          box.config = opts.config;
          box.callbacks = opts.callbacks;
          return live;
        },
      },
    }),
  };
}

function startBridge(handler) {
  const requests = [];
  const server = http.createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const raw = Buffer.concat(chunks).toString('utf8');
    let body = null;
    if (raw) body = JSON.parse(raw);
    requests.push({ method: req.method, url: req.url, body });
    const result = await handler({ method: req.method, url: req.url, body });
    res.writeHead(result.status || 200, { 'content-type': 'application/json' });
    res.end(JSON.stringify(result.json ?? {}));
  });
  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => {
      resolve({ server, requests, url: `http://127.0.0.1:${server.address().port}` });
    });
  });
}

function frameMessage(data, text) {
  const content = [];
  if (text) content.push({ type: 'input_text', text });
  content.push({ type: 'input_image', image_url: `data:image/jpeg;base64,${data}` });
  return { type: 'conversation.item.create', item: { type: 'message', role: 'user', content } };
}

function textMessage(text) {
  return {
    type: 'conversation.item.create',
    item: { type: 'message', role: 'user', content: [{ type: 'input_text', text }] },
  };
}

function contentCalls(calls) {
  return calls.filter((call) => call.text).map((call) => call.text);
}

async function openSession({ flags, bridge, cost, schedule, events, phoneReply, pollMs = 0, now }) {
  const gemini = fakeGemini();
  const sent = events || [];
  const session = createGlassesRealtimeSession({
    flags,
    bridge,
    cost,
    schedule,
    pollMs,
    now,
    phoneTimeoutMs: 2000,
    createClient: gemini.createClient,
    send: (event) => {
      sent.push(event);
      if (phoneReply && event.type === 'jarvis.phone_action') phoneReply(session, event);
    },
  });
  return { session, gemini, sent };
}

test('flags: every switch is off unless asked', () => {
  const flags = loadFlags({ env: {} });
  assert.deepEqual(flags, {
    openaiRealtime: false, bridge: false, businessPanel: false, calendar: false,
    webSearch: false, quotaBackoff: false, costGuard: false, memoria: false, tecnico: false,
  });
  const fromFile = loadFlags({
    env: { JARVIS_OPENAI_REALTIME: '0' },
    fileText: JSON.stringify({ openaiRealtime: true, bridge: true }),
  });
  assert.equal(fromFile.openaiRealtime, false);
  assert.equal(fromFile.bridge, true);
  assert.equal(loadFlags({ env: { JARVIS_COST_GUARD: 'sim' } }).costGuard, true);
});

test('protocol: session.created translates audio, image, cancel and Gemini output', async () => {
  assert.equal(sessionCreatedEvent().type, 'session.created');
  const audio = interpretClientEvent({
    type: 'input_audio_buffer.append',
    audio: Buffer.from('abc').toString('base64'),
  });
  assert.equal(audio.op, 'audio');
  assert.equal(audio.pcm.toString(), 'abc');
  const image = interpretClientEvent({
    type: 'conversation.item.create',
    item: { content: [{ type: 'input_text', text: 'olha isso' }, { type: 'input_image', image_url: 'data:image/jpeg;base64,AAAA' }] },
  });
  assert.equal(image.op, 'image');
  assert.equal(image.data, 'AAAA');
  assert.equal(image.text, 'olha isso');
  assert.equal(interpretClientEvent({ type: 'response.cancel' }).op, 'cancel');
  assert.equal(interpretClientEvent({ type: 'session.update', session: { instructions: 'You are a pirate' } }).op, 'session.update');

  const translated = geminiToClientEvents({
    serverContent: { interrupted: true },
  }, { user: new TranscriptBuffer(), jarvis: new TranscriptBuffer() });
  assert.ok(translated.events.some((e) => e.type === 'input_audio_buffer.speech_started'));
  assert.equal(translated.events.some((e) => e.type === 'response.output_audio.delta'), false);
  const spoken = geminiToClientEvents({
    serverContent: {
      modelTurn: { parts: [{ inlineData: { data: 'QQ==' } }] },
      outputTranscription: { text: 'olá' },
      turnComplete: true,
    },
  }, { user: new TranscriptBuffer(), jarvis: new TranscriptBuffer() });
  assert.ok(spoken.events.some((e) => e.type === 'response.output_audio.delta' && e.delta === 'QQ=='));
  assert.ok(spoken.events.some((e) => e.type === 'response.output_audio_transcript.delta' && e.delta === 'olá'));
  assert.ok(spoken.events.some((e) => e.type === 'response.done'));

  const { session, gemini, sent } = await openSession({ flags: { openaiRealtime: true } });
  await session.start();
  assert.equal(sent[0].type, 'session.created');
  await session.handleClient({ type: 'session.update', session: { instructions: 'You are a pirate' } });
  assert.ok(sent.some((e) => e.type === 'session.updated'));
  assert.equal(gemini.box.config.speechConfig.languageCode, 'pt-BR');
  assert.match(gemini.box.config.systemInstruction, /acordou com Jarvis/);
  assert.doesNotMatch(gemini.box.config.systemInstruction, /Hey Muse/);
  assert.doesNotMatch(gemini.box.config.systemInstruction, /pirate/);
  await session.handleClient({ type: 'input_audio_buffer.append', audio: Buffer.from('mic').toString('base64') });
  assert.equal(gemini.calls[0].audio.mimeType, 'audio/pcm;rate=24000');
  assert.equal(Buffer.from(gemini.calls[0].audio.data, 'base64').toString(), 'mic');
  await session.handleClient({ type: 'response.cancel' });
  assert.ok(gemini.calls.some((c) => c.activityStart));
  await session.end();
});

test('delegation: round trip posts and returns the result', async () => {
  assert.equal(destinoPermitido('Grok'), true);
  assert.equal(destinoPermitido('Muse'), true);
  assert.equal(destinoPermitido('Claude'), false);
  assert.equal(destinoPermitido('Codex'), false);
  const bridge = await startBridge(({ method, url }) => {
    if (method === 'GET' && url === '/v1/contexto') return { json: { resumo: '' } };
    if (method === 'POST' && url === '/v1/delegar') return { json: { id: 't1', status: 'aceita' } };
    if (method === 'GET' && url === '/v1/tarefas/t1') return { json: { id: 't1', status: 'concluida', resultado: 'Laudo revisado.' } };
    if (method === 'POST' && url === '/v1/feed') return { json: { ok: true } };
    return { status: 404, json: { erro: 'nao' } };
  });
  try {
    const client = createBridgeClient({ baseUrl: bridge.url, token: 'ponte-token', fetchImpl: fetch });
    const { session, gemini, sent } = await openSession({
      flags: { openaiRealtime: true, bridge: true },
      bridge: client,
    });
    await session.start();
    await gemini.box.callbacks.onmessage({
      toolCall: { functionCalls: [{ id: 'c1', name: 'delegar_tarefa', args: { tarefa: 'revisar o turno', destino: 'Grok' } }] },
    });
    const posted = bridge.requests.find((r) => r.url === '/v1/delegar');
    assert.equal(posted.body.destino, 'Grok');
    assert.equal(posted.body.tarefa, 'revisar o turno');
    assert.equal(destinoPermitido('claude'), false);
    await session.pollOnce();
    const task = sent.find((e) => e.type === 'jarvis.task' && e.status === 'concluida');
    assert.equal(task.resultado, 'Laudo revisado.');
    assert.ok(gemini.calls.some((c) => c.text && /Laudo revisado/.test(JSON.stringify(c.text))));
    assert.ok(bridge.requests.some((r) => r.url === '/v1/feed'));
    await gemini.box.callbacks.onmessage({
      toolCall: { functionCalls: [{ id: 'c2', name: 'delegar_tarefa', args: { tarefa: 'x', destino: 'Claude' } }] },
    });
    assert.equal(bridge.requests.filter((r) => r.url === '/v1/delegar').length, 1);
    await session.end();
  } finally {
    bridge.server.close();
  }
});

test('tecnico: flag off means no call', async () => {
  assert.equal(destinoPermitido('tecnico'), false);
  assert.equal(destinoPermitido('tecnico', { tecnico: false }), false);
  assert.equal(destinoPermitido('Codex', { tecnico: true }), false);
  assert.equal(destinoPermitido('ChatGPT', { tecnico: true }), false);
  assert.equal(loadFlags({ env: {} }).tecnico, false);
  const tool = glassesTools({ bridge: true }).flatMap((item) => item.functionDeclarations || [])
    .find((fn) => fn.name === 'delegar_tarefa');
  assert.deepEqual(tool.parameters.properties.destino.enum, ['Grok', 'Muse']);
  assert.doesNotMatch(composeInstructions('resumo'), /destino tecnico/);
  const bridge = await startBridge(() => ({ json: { id: 'nao', status: 'aceita' } }));
  try {
    const { session, gemini } = await openSession({
      flags: { openaiRealtime: true, bridge: true },
      bridge: createBridgeClient({ baseUrl: bridge.url, token: 't' }),
    });
    await session.start();
    assert.doesNotMatch(gemini.box.config.systemInstruction, /destino tecnico/);
    await gemini.box.callbacks.onmessage({
      toolCall: { functionCalls: [{ id: 'cT', name: 'delegar_tarefa', args: { tarefa: 'a esteira parou', destino: 'tecnico' } }] },
    });
    assert.equal(bridge.requests.filter((r) => r.url === '/v1/delegar').length, 0);
    await session.end();
  } finally {
    bridge.server.close();
  }
});

test('tecnico: flag on posts destino tecnico', async () => {
  assert.equal(destinoPermitido('tecnico', { tecnico: true }), true);
  assert.equal(destinoCanonico('Tecnico'), 'tecnico');
  const tool = glassesTools({ bridge: true, tecnico: true }).flatMap((item) => item.functionDeclarations || [])
    .find((fn) => fn.name === 'delegar_tarefa');
  assert.ok(tool.parameters.properties.destino.enum.includes('tecnico'));
  const bridge = await startBridge(({ method, url }) => {
    if (method === 'POST' && url === '/v1/delegar') return { json: { id: 't9', status: 'aceita' } };
    if (method === 'GET' && url === '/v1/tarefas/t9') return { json: { id: 't9', status: 'concluida', resultado: 'Sensor trocado.' } };
    return { json: { resumo: '', ok: true } };
  });
  try {
    const { session, gemini } = await openSession({
      flags: { openaiRealtime: true, bridge: true, tecnico: true },
      bridge: createBridgeClient({ baseUrl: bridge.url, token: 't' }),
    });
    await session.start();
    assert.match(gemini.box.config.systemInstruction, /esteira/);
    assert.match(gemini.box.config.systemInstruction, /diretor técnico/);
    await gemini.box.callbacks.onmessage({
      toolCall: { functionCalls: [{ id: 'cT', name: 'delegar_tarefa', args: { tarefa: 'a esteira parou', destino: 'tecnico' } }] },
    });
    const posted = bridge.requests.find((r) => r.url === '/v1/delegar');
    assert.equal(posted.body.destino, 'tecnico');
    assert.equal(posted.body.tarefa, 'a esteira parou');
    await gemini.box.callbacks.onmessage({
      toolCall: { functionCalls: [{ id: 'cX', name: 'delegar_tarefa', args: { tarefa: 'x', destino: 'ChatGPT' } }] },
    });
    assert.equal(bridge.requests.filter((r) => r.url === '/v1/delegar').length, 1);
    await session.end();
  } finally {
    bridge.server.close();
  }
});

test('context: summary is in the instructions', async () => {
  const bridge = await startBridge(({ url }) => {
    if (url === '/v1/contexto') return { json: { resumo: 'Igor opera na segunda.' } };
    return { json: { ok: true } };
  });
  try {
    const { session, gemini } = await openSession({
      flags: { bridge: true, openaiRealtime: true },
      bridge: createBridgeClient({ baseUrl: bridge.url, token: 't' }),
    });
    await session.start();
    assert.match(gemini.box.config.systemInstruction, /Igor opera na segunda/);
    assert.match(composeInstructions('Igor opera na segunda.'), /Igor opera na segunda/);
    assert.doesNotMatch(composeInstructions(''), /Igor opera/);
    await session.end();
  } finally {
    bridge.server.close();
  }
});

test('transcript: posted to the bridge at the end', async () => {
  const bridge = await startBridge(() => ({ json: { ok: true, resumo: '' } }));
  try {
    const { session, gemini } = await openSession({
      flags: { bridge: true, openaiRealtime: true },
      bridge: createBridgeClient({ baseUrl: bridge.url, token: 't' }),
    });
    await session.start();
    await gemini.box.callbacks.onmessage({
      serverContent: { inputTranscription: { text: 'bom dia', finished: true } },
    });
    await session.end();
    const posted = bridge.requests.find((r) => r.method === 'POST' && r.url === '/v1/transcricao');
    assert.ok(posted, 'a transcrição tem de ir para /v1/transcricao');
    assert.equal(posted.body.falas[0].papel, 'usuario');
    assert.match(posted.body.falas[0].texto, /bom dia/);
  } finally {
    bridge.server.close();
  }
});

test('backoff: 1011 stops reconnect', async () => {
  const planned = [];
  const { session, gemini } = await openSession({
    flags: { openaiRealtime: true, quotaBackoff: true },
    schedule: (fn, ms) => { planned.push({ fn, ms }); },
  });
  await session.start();
  assert.equal(session.connects, 1);
  gemini.box.callbacks.onclose({ code: 1011, reason: 'quota' });
  assert.equal(session.backoff.stopped, true);
  assert.equal(planned.length, 0);
  await session.handleClient({ type: 'input_audio_buffer.append', audio: Buffer.from('a').toString('base64') });
  assert.equal(session.connects, 1);
});

test('backoff: other closes wait and then double until the cap', () => {
  const backoff = createBackoff({ baseMs: 1000, capMs: 3000 });
  assert.equal(backoff.observe(1006, 'bye').delayMs, 1000);
  assert.equal(backoff.observe(1006, 'bye').delayMs, 2000);
  assert.equal(backoff.observe(1006, 'bye').delayMs, 3000);
  assert.equal(backoff.observe(1006, 'bye').delayMs, 3000);
  assert.equal(backoff.stopped, false);
});

test('cost: ceiling refuses a new session', async () => {
  const store = { ms: 0, day: new Date().toISOString().slice(0, 10) };
  const cost = createCostGuard({
    ceilingMinutes: 0,
    load: () => store,
    save: (data) => Object.assign(store, data),
  });
  let created = 0;
  const sent = [];
  const session = createGlassesRealtimeSession({
    flags: { costGuard: true, openaiRealtime: true },
    cost,
    send: (event) => sent.push(event),
    createClient: () => { created += 1; return { live: { connect: async () => { throw new Error('nao'); } } }; },
  });
  const result = await session.start();
  assert.equal(result.refused, true);
  assert.equal(created, 0);
  assert.match(sent.map((e) => e.error?.message || e.texto || '').join(' '), /limite diário/);
  const open = createCostGuard({
    ceilingMinutes: 30,
    load: () => ({ day: new Date().toISOString().slice(0, 10), ms: 0 }),
    save: () => {},
  });
  assert.equal(open.allow(), true);
  open.add(60_000);
});

test('panel: personal data is refused', async () => {
  const dirty = screenAggregates({ numeros: { pecas: 3 }, paciente: 'Ana Lima', cpf: '123.456.789-00' });
  assert.equal(dirty.ok, false);
  assert.doesNotMatch(dirty.spoken, /Ana|123\.456/);
  const clean = screenAggregates({ periodo: 'hoje', numeros: { pecas: 12, turnos: 2 } });
  assert.equal(clean.ok, true);
  assert.match(clean.spoken, /pecas 12/);

  const bridge = await startBridge(({ url }) => {
    if (url === '/v1/fabrica/agregados') return { json: { numeros: { pecas: 3 }, paciente: 'Ana Lima' } };
    return { json: { resumo: '' } };
  });
  try {
    const { session, gemini, sent } = await openSession({
      flags: { businessPanel: true, bridge: true, openaiRealtime: true },
      bridge: createBridgeClient({ baseUrl: bridge.url, token: 't' }),
    });
    await session.start();
    await gemini.box.callbacks.onmessage({
      toolCall: { functionCalls: [{ id: 'b1', name: 'show_business_dashboard', args: {} }] },
    });
    assert.equal(sent.some((e) => e.type === 'jarvis.card'), false);
    assert.doesNotMatch(JSON.stringify(sent), /Ana Lima/);
    await session.end();
  } finally {
    bridge.server.close();
  }
});

test('search stays off until the flag is on, and the calendar delete waits for a spoken yes', async () => {
  assert.equal(glassesTools({}).some((t) => t.googleSearch), false);
  assert.equal(glassesTools({ webSearch: true }).some((t) => t.googleSearch), true);
  const calls = [];
  const calendar = { runTool: async (name) => { calls.push(name); return 'apagado'; } };
  const blocked = await runCalendarTool(calendar, 'calendar_delete_event', { event: 'e3', confirmed: false });
  assert.match(blocked, /Não apaguei/);
  assert.deepEqual(calls, []);
  await runCalendarTool(calendar, 'calendar_delete_event', { event: 'e3', confirmed: true });
  assert.deepEqual(calls, ['calendar_delete_event']);
});

test('phone: a link runs, a call waits for the phone to confirm', async () => {
  const { session, gemini, sent } = await openSession({
    flags: { openaiRealtime: true },
    phoneReply: (current, event) => {
      current.handleClient({ type: 'jarvis.phone_action_result', id: event.id, result: 'Aberto.' });
    },
  });
  await session.start();
  await gemini.box.callbacks.onmessage({
    toolCall: { functionCalls: [{ id: 'p1', name: 'phone_action', args: { action: 'open_url', value: 'https://exemplo.com' } }] },
  });
  const opened = sent.find((e) => e.type === 'jarvis.phone_action' && e.action === 'open_url');
  assert.equal(opened.needs_confirmation, false);
  await gemini.box.callbacks.onmessage({
    toolCall: { functionCalls: [{ id: 'p2', name: 'phone_action', args: { action: 'call', target: 'Ana' } }] },
  });
  const call = sent.find((e) => e.type === 'jarvis.phone_action' && e.action === 'call');
  assert.equal(call.needs_confirmation, true);
  await gemini.box.callbacks.onmessage({
    toolCall: { functionCalls: [{ id: 'p3', name: 'phone_action', args: { action: 'flashlight', value: 'on' } }] },
  });
  assert.equal(sent.filter((e) => e.type === 'jarvis.phone_action').length, 2);
  await session.end();
});

test('the glasses server does not start CLI agents', () => {
  const src = fs.readFileSync(new URL('./server.js', import.meta.url), 'utf8');
  assert.doesNotMatch(src, /ClaudeWorker|Codex|runAgentCli|LFMRealtime|quickActions|avatar\//);
});

test('realtime socket: off, wrong token, then session.created', async () => {
  const off = await listen({
    port: 0,
    token: 'segredo',
    flags: { openaiRealtime: false },
    createClient: fakeGemini().createClient,
  });
  try {
    const refused = await new Promise((resolve, reject) => {
      const ws = new WebSocket(`ws://127.0.0.1:${off.port}/realtime?model=gemini-3.8-live`, {
        headers: { authorization: 'Bearer segredo' },
      });
      const timer = setTimeout(() => reject(new Error('timeout')), 2000);
      ws.on('error', (error) => { clearTimeout(timer); resolve(error); });
      ws.on('open', () => { clearTimeout(timer); reject(new Error('abriu desligado')); });
    });
    assert.match(String(refused.message), /403/);
  } finally {
    await new Promise((resolve) => off.server.close(resolve));
  }

  const on = await listen({
    port: 0,
    token: 'segredo',
    flags: { openaiRealtime: true },
    pollMs: 0,
    createClient: fakeGemini().createClient,
  });
  try {
    const denied = await new Promise((resolve, reject) => {
      const ws = new WebSocket(`ws://127.0.0.1:${on.port}/v1/realtime?model=gemini-3.8-live`, {
        headers: { authorization: 'Bearer errado' },
      });
      const timer = setTimeout(() => reject(new Error('timeout')), 2000);
      ws.on('error', (error) => { clearTimeout(timer); resolve(error); });
      ws.on('open', () => { clearTimeout(timer); reject(new Error('token errado entrou')); });
    });
    assert.match(String(denied.message), /401/);

    const created = await new Promise((resolve, reject) => {
      const ws = new WebSocket(`ws://127.0.0.1:${on.port}/realtime?model=gemini-3.8-live`, {
        headers: { authorization: 'Bearer segredo' },
      });
      const timer = setTimeout(() => reject(new Error('timeout')), 2000);
      ws.on('message', (data) => {
        clearTimeout(timer);
        resolve(JSON.parse(data.toString()));
        ws.close();
      });
      ws.on('error', (error) => { clearTimeout(timer); reject(error); });
    });
    assert.equal(created.type, 'session.created');
  } finally {
    await new Promise((resolve) => on.server.close(resolve));
  }
});

test('memoria: flag off means no call', async () => {
  const bridge = await startBridge(() => ({ json: { itens: [{ id: 'm1', texto: 'fato', fonte: 'grok', sensivel: false }] } }));
  try {
    const { session } = await openSession({
      flags: { openaiRealtime: true, bridge: true, memoria: false },
      bridge: createBridgeClient({ baseUrl: bridge.url, token: 't' }),
    });
    await session.start();
    assert.equal(bridge.requests.some((r) => r.url === '/v1/memoria'), false);
    await session.end();
  } finally {
    bridge.server.close();
  }
});

test('memoria: sensitive items are never injected and the cap holds', async () => {
  const secret = 'CPF 123.456.789-00 do paciente Ana';
  const picked = selectMemory({
    itens: [
      { id: 's', texto: 'a senha do cofre é azul', fonte: 'muse', sensivel: true, atualizado_em: '2026-12-17T00:00:00.000Z' },
      { id: 'h', texto: 'Igor opera na segunda.', fonte: 'grok', sensivel: false, atualizado_em: '2026-12-16T00:00:00.000Z' },
      { id: 'p', texto: secret, fonte: 'grok', sensivel: false, atualizado_em: '2026-12-16T12:00:00.000Z' },
    ],
  });
  assert.deepEqual(picked.map((item) => item.id), ['h']);
  assert.doesNotMatch(formatMemory(picked), /123\.456|cofre/);

  const many = Array.from({ length: MEMORY_ITEM_CAP + 10 }, (_, i) => ({
    id: `n${i}`,
    texto: `fato ${i}`,
    fonte: i % 2 ? 'muse' : 'grok',
    sensivel: false,
    atualizado_em: new Date(Date.UTC(2026, 0, 1) + i * 1000).toISOString(),
  }));
  const capped = selectMemory({ itens: many });
  assert.equal(capped.length, MEMORY_ITEM_CAP);
  assert.equal(capped[0].id, `n${MEMORY_ITEM_CAP + 9}`);

  const bulky = selectMemory({
    itens: [
      { id: 'a', texto: 'A'.repeat(MEMORY_CHAR_CAP - 3), fonte: 'grok', sensivel: false, atualizado_em: '2026-12-17T00:00:00.000Z' },
      { id: 'b', texto: 'curto', fonte: 'muse', sensivel: false, atualizado_em: '2026-12-16T00:00:00.000Z' },
    ],
  });
  assert.ok(bulky.reduce((n, item) => n + item.texto.length, 0) <= MEMORY_CHAR_CAP);
  assert.equal(bulky.at(-1)?.texto, 'cur');

  const prompt = composeInstructions('resumo', { memoria: formatMemory(picked) });
  assert.match(prompt, /Igor opera na segunda/);
  assert.match(prompt, /memória durável/i);
  assert.doesNotMatch(composeInstructions('resumo'), /memória durável/i);

  const bridge = await startBridge(({ method, url, body }) => {
    if (method === 'GET' && url === '/v1/memoria') {
      return { json: { itens: [{ id: 's', texto: secret, fonte: 'muse', sensivel: true }, { id: 'h', texto: 'Igor opera na segunda.', fonte: 'grok', sensivel: false }] } };
    }
    if (method === 'POST' && url === '/v1/memoria') {
      assert.equal(body.fonte, 'jarvis');
      return { json: { id: 'novo', guardado: true } };
    }
    return { json: { resumo: '' } };
  });
  try {
    const { session, gemini } = await openSession({
      flags: { openaiRealtime: true, memoria: true },
      bridge: createBridgeClient({ baseUrl: bridge.url, token: 't' }),
    });
    await session.start();
    assert.match(gemini.box.config.systemInstruction, /Igor opera na segunda/);
    assert.doesNotMatch(gemini.box.config.systemInstruction, /123\.456/);
    await gemini.box.callbacks.onmessage({
      toolCall: { functionCalls: [{ id: 'L1', name: 'lembrar', args: { texto: 'opera na segunda' } }] },
    });
    const posted = bridge.requests.find((r) => r.method === 'POST' && r.url === '/v1/memoria');
    assert.equal(posted.body.texto, 'opera na segunda');
    await session.end();
  } finally {
    bridge.server.close();
  }
});

test('panel: factory instruction enters only when the switch is on', () => {
  const off = composeInstructions('resumo');
  assert.doesNotMatch(off, /show_business_dashboard/);
  assert.doesNotMatch(off, /quantos laudos/);
  const on = composeInstructions('resumo', { painel: true });
  assert.match(on, /show_business_dashboard/);
  assert.match(on, /cards, laudos, fila, custo ou frentes/);
  assert.match(on, /quantas tarefas estão na fila/);
  const declared = glassesTools({ businessPanel: true, bridge: true })
    .flatMap((item) => item.functionDeclarations || [])
    .find((fn) => fn.name === 'show_business_dashboard');
  assert.match(declared.description, /cards, laudos, fila, custo e frentes/);
  assert.doesNotMatch(declared.description, /Settings → Businesses/);
  assert.equal(
    glassesTools({}).flatMap((item) => item.functionDeclarations || []).some((fn) => fn.name === 'show_business_dashboard'),
    false,
  );
});

test('delegation: a claim without delegar_tarefa is logged and corrected', async () => {
  assert.equal(afirmaDelegacao('vou verificar com o técnico'), true);
  assert.equal(afirmaDelegacao('deixei com o Grok'), true);
  assert.equal(afirmaDelegacao('posso deixar com o técnico?'), false);
  assert.equal(afirmaDelegacao('Não enviei isso. Ainda não chamei ninguém.'), false);
  const prompt = composeInstructions('resumo');
  assert.match(prompt, /DEPOIS de chamar delegar_tarefa/);

  const warnings = [];
  const original = console.warn;
  console.warn = (...args) => warnings.push(args.join(' '));
  const bridge = await startBridge(() => ({ json: { id: 't1', status: 'aceita', resumo: '' } }));
  try {
    const { session, gemini, sent } = await openSession({
      flags: { openaiRealtime: true, bridge: true },
      bridge: createBridgeClient({ baseUrl: bridge.url, token: 't' }),
    });
    await session.start();
    await gemini.box.callbacks.onmessage({
      serverContent: { outputTranscription: { text: 'Deixei com o Grok.' }, turnComplete: true },
    });
    assert.match(warnings.join('\n'), /delegacao sem ferramenta/);
    assert.match(sent.filter((e) => e.type === 'jarvis.falar').map((e) => e.texto).join(' '), /Não enviei isso/);
    assert.equal(bridge.requests.filter((r) => r.url === '/v1/delegar').length, 0);

    warnings.length = 0;
    await gemini.box.callbacks.onmessage({
      toolCall: { functionCalls: [{ id: 'c1', name: 'delegar_tarefa', args: { tarefa: 'ver a fila', destino: 'Grok' } }] },
    });
    await gemini.box.callbacks.onmessage({
      serverContent: { outputTranscription: { text: 'Deixei com o Grok.' }, turnComplete: true },
    });
    assert.equal(warnings.length, 0);
    assert.equal(bridge.requests.filter((r) => r.url === '/v1/delegar').length, 1);
    await session.end();
  } finally {
    console.warn = original;
    bridge.server.close();
  }
});

test('patient audit may be delegated, and the data itself stays unspoken', () => {
  const prompt = composeInstructions('resumo');
  assert.match(prompt, /auditoria ou uma checagem sobre dado de paciente é permitido e deve ser delegado/);
  assert.match(prompt, /proibido é falar, repetir ou expor o dado/);
});

test('a vague request asks before it picks someone', () => {
  const prompt = composeInstructions('resumo');
  assert.match(prompt, /alvo não estiver claro/);
  assert.match(prompt, /pergunta curta antes de delegar/);
  assert.match(prompt, /Não escolha sozinho o tecnico, o Grok ou a Muse/);
});

test('the clock is America/Bahia and a sha or number is read exactly', () => {
  assert.equal(horaBahia(new Date('2026-06-15T15:00:00.000Z')), '12:00');
  assert.equal(horaBahia(new Date('2026-12-17T02:45:00.000Z')), '23:45');
  const prompt = composeInstructions('resumo', { agora: new Date('2026-06-15T15:00:00.000Z') });
  assert.match(prompt, /America\/Bahia/);
  assert.match(prompt, /Agora são 12:00 em America\/Bahia/);
  assert.doesNotMatch(prompt, /Agora são 15:00/);
  assert.match(prompt, /Nunca diga a hora em UTC/);
  assert.match(prompt, /leia o valor exato/);
  assert.match(prompt, /Não arredonde/);
});

const DESCREVA = 'Descreva o que está na imagem, em português, bem curto.';

test('image: photo with text is one turn and not video plus a later text', async () => {
  const { session, gemini } = await openSession({ flags: { openaiRealtime: true } });
  await session.start();
  await session.handleClient(frameMessage('FOTO', 'o que é isso?'));
  await session.handleClient({ type: 'response.create' });
  assert.equal(gemini.calls.some((call) => call.video), false);
  assert.deepEqual(contentCalls(gemini.calls), [{
    turns: [{
      role: 'user',
      parts: [
        { inlineData: { mimeType: 'image/jpeg', data: 'FOTO' } },
        { text: 'o que é isso?' },
      ],
    }],
    turnComplete: true,
  }]);
  await session.end();
});

test('image: frame then response.create sends that frame with the description', async () => {
  let t = 1_000;
  const { session, gemini } = await openSession({ flags: { openaiRealtime: true }, now: () => t });
  await session.start();
  await session.handleClient(frameMessage('QUADRO'));
  t += QUADRO_RECENTE_MS;
  await session.handleClient({ type: 'response.create' });
  assert.deepEqual(gemini.calls.filter((call) => call.video), [
    { video: { mimeType: 'image/jpeg', data: 'QUADRO' } },
  ]);
  assert.deepEqual(contentCalls(gemini.calls), [{
    turns: [{
      role: 'user',
      parts: [
        { inlineData: { mimeType: 'image/jpeg', data: 'QUADRO' } },
        { text: DESCREVA },
      ],
    }],
    turnComplete: true,
  }]);
  await session.end();
});

test('image: a live frame without a question stays realtime video', async () => {
  const { session, gemini } = await openSession({ flags: { openaiRealtime: true } });
  await session.start();
  await session.handleClient(frameMessage('QUADRO'));
  assert.deepEqual(gemini.calls, [{ video: { mimeType: 'image/jpeg', data: 'QUADRO' } }]);
  await session.end();
});

test('image: a frame older than the window is not attached', async () => {
  let t = 8_000;
  const { session, gemini } = await openSession({ flags: { openaiRealtime: true }, now: () => t });
  await session.start();
  await session.handleClient(frameMessage('VELHO'));
  t += QUADRO_RECENTE_MS + 1;
  await session.handleClient({ type: 'response.create' });
  assert.deepEqual(gemini.calls, [{ video: { mimeType: 'image/jpeg', data: 'VELHO' } }]);
  await session.handleClient(textMessage('e agora?'));
  assert.deepEqual(contentCalls(gemini.calls), [{
    turns: [{ role: 'user', parts: [{ text: 'e agora?' }] }],
    turnComplete: true,
  }]);
  assert.equal(JSON.stringify(contentCalls(gemini.calls)).includes('VELHO'), false);
  await session.end();
});

test('image: a question just after a frame shares that frame', async () => {
  let t = 5_000;
  const { session, gemini } = await openSession({ flags: { openaiRealtime: true }, now: () => t });
  await session.start();
  await session.handleClient(frameMessage('QUADRO'));
  t += 1;
  await session.handleClient(textMessage('que planta é essa?'));
  assert.deepEqual(gemini.calls.filter((call) => call.video), [
    { video: { mimeType: 'image/jpeg', data: 'QUADRO' } },
  ]);
  assert.deepEqual(contentCalls(gemini.calls), [{
    turns: [{
      role: 'user',
      parts: [
        { inlineData: { mimeType: 'image/jpeg', data: 'QUADRO' } },
        { text: 'que planta é essa?' },
      ],
    }],
    turnComplete: true,
  }]);
  await session.end();
});
