function trimBase(url) {
  return String(url || '').trim().replace(/\/+$/, '');
}

/**
 * HTTP client for the bridge in the other repo. Paths are the contract in
 * jarvis/docs/ponte-contrato.md. The token is never written into source.
 */
export function createBridgeClient({ baseUrl, token, fetchImpl = fetch } = {}) {
  const root = trimBase(baseUrl);
  async function call(method, path, body) {
    if (!root) throw new Error('BRIDGE_URL ausente');
    const res = await fetchImpl(`${root}${path}`, {
      method,
      headers: {
        authorization: `Bearer ${token || ''}`,
        accept: 'application/json',
        ...(body === undefined ? {} : { 'content-type': 'application/json' }),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    let json = null;
    if (text) {
      try { json = JSON.parse(text); } catch { json = { raw: text }; }
    }
    if (!res.ok) {
      const error = new Error(`Ponte respondeu ${res.status}`);
      error.status = res.status;
      error.body = json;
      throw error;
    }
    return json;
  }
  return {
    context: () => call('GET', '/v1/contexto'),
    transcript: (body) => call('POST', '/v1/transcricao', body),
    delegate: (body) => call('POST', '/v1/delegar', body),
    task: (id) => call('GET', `/v1/tarefas/${encodeURIComponent(id)}`),
    feed: (texto) => call('POST', '/v1/feed', { texto: String(texto || '').slice(0, 240) }),
    aggregates: () => call('GET', '/v1/fabrica/agregados'),
    memory: () => call('GET', '/v1/memoria'),
    remember: (body) => call('POST', '/v1/memoria', body),
  };
}
