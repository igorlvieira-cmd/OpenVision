/** Tasks leave this server only for Grok and Muse, through the bridge. */
const PERMITIDOS = new Set(['grok', 'muse']);

export function destinoPermitido(destino) {
  const nome = String(destino || '').trim().toLowerCase();
  return nome === 'grok' || nome === 'muse';
}

export function destinoCanonico(destino) {
  return String(destino || '').trim().toLowerCase() === 'muse' ? 'Muse' : 'Grok';
}

export function agenteDeLinhaBloqueado(nome) {
  const n = String(nome || '').trim().toLowerCase();
  return !PERMITIDOS.has(n);
}
