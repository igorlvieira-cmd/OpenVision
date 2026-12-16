export const QUOTA_MESSAGE = 'A cota do Gemini acabou. Não vou ficar tentando de novo. Espere um pouco e comece outra conversa.';
export const BACKOFF_MESSAGE = 'A conexão com a voz caiu. Vou tentar de novo daqui a pouco.';

function isQuota(code, reason) {
  if (code === 1011) return true;
  return /quota|resource_exhausted|resource exhausted/i.test(String(reason || ''));
}

/** 1011 (or a quota close) stops the reconnect loop. Other closes wait, then double, up to a cap. */
export function createBackoff({ baseMs = 1000, capMs = 60_000 } = {}) {
  let attempt = 0;
  return {
    stopped: false,
    observe(code, reason) {
      if (isQuota(code, reason)) {
        this.stopped = true;
        return { reconnect: false, delayMs: 0, message: QUOTA_MESSAGE };
      }
      attempt += 1;
      const delayMs = Math.min(capMs, baseMs * 2 ** (attempt - 1));
      return { reconnect: true, delayMs, message: BACKOFF_MESSAGE };
    },
  };
}
