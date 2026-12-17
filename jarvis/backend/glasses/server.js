import http from 'node:http';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import dotenv from 'dotenv';
import express from 'express';
import { GoogleGenAI } from '@google/genai';
import { createCalendarService } from '../calendar/service.js';
import { createBackoff } from './backoff.js';
import { createBridgeClient } from './bridge.js';
import { createCostGuard, fileCostStore } from './costGuard.js';
import { loadFlags } from './flags.js';
import { attachRealtime, createGlassesRealtimeSession } from './session.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
dotenv.config({ path: path.resolve(__dirname, '../../.env') });
dotenv.config({ path: path.resolve(__dirname, '../.env') });

export function createApp(flags) {
  const app = express();
  app.disable('x-powered-by');
  app.get('/saude', (_req, res) => {
    res.json({
      ok: true,
      servico: 'jarvis-oculos',
      realtime: flags.openaiRealtime,
      ponte: flags.bridge,
      painel: flags.businessPanel,
      agenda: flags.calendar,
      busca: flags.webSearch,
      cota: flags.quotaBackoff,
      limite: flags.costGuard,
      memoria: flags.memoria,
      tecnico: flags.tecnico,
    });
  });
  return app;
}

export async function listen(options = {}) {
  const env = options.env || process.env;
  const flags = options.flags || loadFlags({ env });
  const app = createApp(flags);
  const server = http.createServer(app);
  const token = options.token ?? env.JARVIS_TOKEN ?? env.API_KEY ?? '';
  const bridge = (flags.bridge || flags.memoria)
    ? (options.bridge || createBridgeClient({
      baseUrl: env.BRIDGE_URL,
      token: env.BRIDGE_TOKEN,
      fetchImpl: options.fetchImpl,
    }))
    : null;
  let calendar = options.calendar || null;
  if (flags.calendar && !calendar) {
    calendar = createCalendarService({
      dataDir: env.JARVIS_CALENDAR_DIR || path.resolve(__dirname, '../data/calendar'),
      log: () => {},
      env,
    });
  }
  const cost = flags.costGuard
    ? (options.cost || createCostGuard({
      ceilingMinutes: Number(env.JARVIS_COST_CEILING_MINUTES || 30),
      ...fileCostStore(env.JARVIS_COST_FILE || path.resolve(__dirname, '../data/voice-minutes.json')),
    }))
    : null;
  attachRealtime({
    server,
    flags,
    token,
    createSession: (send) => createGlassesRealtimeSession({
      send,
      flags,
      bridge,
      calendar,
      cost,
      createClient: options.createClient || (() => new GoogleGenAI({ apiKey: env.GEMINI_API_KEY || '' })),
      backoff: createBackoff({
        baseMs: Number(env.JARVIS_BACKOFF_BASE_MS || 1000),
        capMs: Number(env.JARVIS_BACKOFF_CAP_MS || 60_000),
      }),
      pollMs: options.pollMs ?? 1000,
      now: options.now,
      schedule: options.schedule,
    }),
  });
  const port = options.port ?? Number(env.PORT || 4000);
  await new Promise((resolve) => {
    server.listen(port, '0.0.0.0', resolve);
  });
  return { server, port: server.address().port, flags };
}

const isMain = process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href;
if (isMain) {
  listen().then(({ port, flags }) => {
    console.log(`[jarvis] óculos em http://0.0.0.0:${port}  realtime=${flags.openaiRealtime ? 'ligado' : 'desligado'}`);
  }).catch((error) => {
    console.error(`[jarvis] não subiu: ${error.message}`);
    process.exit(1);
  });
}
