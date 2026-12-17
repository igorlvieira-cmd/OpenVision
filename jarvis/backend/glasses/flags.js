import fs from 'node:fs';

/** Every new glasses behavior. Absent means off. */
export const FLAG_KEYS = [
  'openaiRealtime',
  'bridge',
  'businessPanel',
  'calendar',
  'webSearch',
  'quotaBackoff',
  'costGuard',
  'memoria',
  'tecnico',
];

const ENV_NAMES = {
  openaiRealtime: 'JARVIS_OPENAI_REALTIME',
  bridge: 'JARVIS_BRIDGE',
  businessPanel: 'JARVIS_BUSINESS_PANEL',
  calendar: 'JARVIS_CALENDAR',
  webSearch: 'JARVIS_WEB_SEARCH',
  quotaBackoff: 'JARVIS_QUOTA_BACKOFF',
  costGuard: 'JARVIS_COST_GUARD',
  memoria: 'JARVIS_MEMORIA',
  tecnico: 'JARVIS_TECNICO',
};

export function truthy(value) {
  return ['1', 'true', 'on', 'yes', 'sim'].includes(String(value ?? '').trim().toLowerCase());
}

export function normalizeFlags(input = {}) {
  const flags = {};
  for (const key of FLAG_KEYS) flags[key] = input[key] === true;
  return flags;
}

function readFlagFile(file, readFile) {
  const read = readFile || ((p) => {
    try { return fs.readFileSync(p, 'utf8'); } catch { return null; }
  });
  return read(file);
}

/**
 * Flags from a JSON file (JARVIS_FLAGS_FILE) overlaid by env.
 * An empty env does not turn a file flag off. An explicit 0 does.
 */
export function loadFlags({ env = process.env, fileText, readFile } = {}) {
  let parsed = {};
  const text = fileText !== undefined
    ? fileText
    : (env.JARVIS_FLAGS_FILE ? readFlagFile(env.JARVIS_FLAGS_FILE, readFile) : null);
  if (text) {
    try { parsed = JSON.parse(text); } catch { parsed = {}; }
  }
  const flags = normalizeFlags(parsed && typeof parsed === 'object' ? parsed : {});
  for (const key of FLAG_KEYS) {
    const name = ENV_NAMES[key];
    if (env[name] !== undefined && String(env[name]).trim() !== '') flags[key] = truthy(env[name]);
  }
  return flags;
}
