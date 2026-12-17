const SENSITIVE_KEY = /cpf|rg|paciente|patient|prontuario|prontuário|nascimento|email|e-mail|telefone|celular|phone|endereco|endereço|nome_paciente|nome_completo|full_name|diagnostico|diagnóstico|prescricao|prescrição|cartao_sus|cartão_sus|\bcns\b|\bcid\b/i;
const CPF = /\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b/;
const EMAIL = /\b[\w.+-]+@[\w.-]+\.\w{2,}\b/;
const PHONE = /\b(?:\+?55\s*)?(?:\(?\d{2}\)?\s*)?\d{4,5}-?\d{4}\b/;

function normKey(key) {
  return String(key || '').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
}

/** Paths inside `value` that look like a person, not a factory total. */
export function personalDataHits(value, path = '$') {
  const hits = [];
  if (Array.isArray(value)) {
    value.forEach((item, i) => hits.push(...personalDataHits(item, `${path}[${i}]`)));
    return hits;
  }
  if (value && typeof value === 'object') {
    for (const [key, child] of Object.entries(value)) {
      const here = `${path}.${key}`;
      if (SENSITIVE_KEY.test(normKey(key))) hits.push(here);
      hits.push(...personalDataHits(child, here));
    }
    return hits;
  }
  if (typeof value === 'string' && (CPF.test(value) || EMAIL.test(value) || PHONE.test(value))) {
    hits.push(path);
  }
  return hits;
}

const REFUSAL = 'Recusei o painel da fábrica porque a resposta traz dados de pessoa. Só entram números agregados.';

/** Aggregate factory numbers, or a refusal that does not repeat the personal value. */
export function screenAggregates(body) {
  const hits = personalDataHits(body);
  if (hits.length) return { ok: false, spoken: REFUSAL };
  const numeros = body && typeof body === 'object' ? (body.numeros || body) : {};
  const summary = summarize(numeros);
  return {
    ok: true,
    spoken: summary,
    card: {
      type: 'jarvis.card',
      kind: 'fabrica',
      summary,
      data: { numeros },
    },
  };
}

function summarize(numeros) {
  if (!numeros || typeof numeros !== 'object') return 'O painel da fábrica não trouxe números.';
  const parts = [];
  for (const [key, value] of Object.entries(numeros)) {
    if (typeof value === 'number' && Number.isFinite(value)) parts.push(`${key} ${value}`);
  }
  if (!parts.length) return 'O painel da fábrica não trouxe números.';
  return `Números da fábrica: ${parts.join(', ')}.`;
}
