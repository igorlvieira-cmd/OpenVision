/** Tasks leave this server only through the bridge: Grok, Muse, and, when the flag is on, tecnico. */
const PERMITIDOS = new Set(['grok', 'muse']);

export function destinoPermitido(destino, flags = {}) {
  const nome = String(destino || '').trim().toLowerCase();
  if (nome === 'tecnico') return flags.tecnico === true;
  return nome === 'grok' || nome === 'muse';
}

export function destinoCanonico(destino) {
  const nome = String(destino || '').trim().toLowerCase();
  if (nome === 'muse') return 'Muse';
  if (nome === 'tecnico') return 'tecnico';
  return 'Grok';
}

export function agenteDeLinhaBloqueado(nome) {
  const n = String(nome || '').trim().toLowerCase();
  return !PERMITIDOS.has(n);
}
