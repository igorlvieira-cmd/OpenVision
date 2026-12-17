import fs from 'node:fs';
import path from 'node:path';

export const COST_REFUSAL = 'O tempo de voz de hoje acabou. O limite diário foi atingido. A gente continua amanhã.';

export function createCostGuard({ ceilingMinutes, now = () => Date.now(), load, save }) {
  const dayKey = () => new Date(now()).toISOString().slice(0, 10);
  function read() {
    const stored = (load && load()) || null;
    if (!stored || stored.day !== dayKey()) return { day: dayKey(), ms: 0 };
    return { day: stored.day, ms: Number(stored.ms) || 0 };
  }
  return {
    ceilingMinutes,
    message: COST_REFUSAL,
    usedMs() { return read().ms; },
    allow() {
      return read().ms < ceilingMinutes * 60_000;
    },
    add(ms) {
      const data = read();
      data.ms += Math.max(0, Number(ms) || 0);
      save(data);
    },
  };
}

export function fileCostStore(file) {
  return {
    load() {
      try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return null; }
    },
    save(data) {
      fs.mkdirSync(path.dirname(path.resolve(file)), { recursive: true });
      fs.writeFileSync(file, JSON.stringify(data));
    },
  };
}
