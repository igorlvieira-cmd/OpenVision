import { BUSINESS_TOOL } from '../business/card.js';
import { SHOW_CARD_TOOL, statedCard } from '../cards/showCard.js';
import { CALENDAR_TOOLS } from '../calendar/card.js';

export const LIVE_MODEL = 'gemini-3.8-live';

export const DELEGAR_TOOL = {
  name: 'delegar_tarefa',
  description: 'Envia uma tarefa para o Grok ou a Muse pela ponte. destino é Grok ou Muse. Nunca Claude, Codex ou outro agente. Diga uma frase curta ao chamar.',
  behavior: 'NON_BLOCKING',
  parameters: {
    type: 'OBJECT',
    properties: {
      tarefa: { type: 'STRING', description: 'O que deve ser feito, em português.' },
      destino: { type: 'STRING', enum: ['Grok', 'Muse'], description: 'Grok ou Muse.' },
    },
    required: ['tarefa', 'destino'],
  },
};

export const GLASSES_PHONE_ACTIONS = ['open_app', 'open_url', 'navigate', 'reminder', 'read_clipboard', 'message', 'call'];

export const GLASSES_PHONE_TOOL = {
  name: 'phone_action',
  description: 'Ações no iPhone. Na hora: open_app, open_url, navigate, reminder, read_clipboard. message e call só depois que o Igor confirmar na tela. Não use lanterna, ajuste de sistema, atalho nem música.',
  parameters: {
    type: 'OBJECT',
    properties: {
      action: { type: 'STRING', enum: GLASSES_PHONE_ACTIONS },
      value: { type: 'STRING', description: 'URL, horário ISO do lembrete, ou o corpo da mensagem.' },
      target: { type: 'STRING', description: 'App, destino da navegação, ou número.' },
      text: { type: 'STRING', description: 'Texto do lembrete ou da mensagem.' },
    },
    required: ['action'],
  },
};

/** When JARVIS_TECNICO is on. Factory engineering, the server, and the pipeline. */
export const TECNICO_RULE = 'Engenharia da fábrica, e perguntas ou tarefas de servidor e de esteira (pipeline) cujo alvo já está claro, vão para o tecnico com delegar_tarefa e destino tecnico. Se não estiver claro o que olhar, pergunte antes. A ponte encaminha para o chat do diretor técnico. A resposta volta como resultado da tarefa.';

/** Glasses panel. The upstream BUSINESS_PROMPT is about Settings → Businesses, so it never opened the factory numbers. */
export const PAINEL_FABRICA_PROMPT = 'Quando o Igor perguntar números da fábrica — cards, laudos, fila, custo ou frentes, como "quantos laudos o Juiz fez hoje" ou "quantas tarefas estão na fila" — chame `show_business_dashboard`. Não delegue isso e não invente o número. Conte só o que a ferramenta devolver, sem dado de paciente.';

export const PAINEL_FABRICA_TOOL = {
  ...BUSINESS_TOOL,
  description: 'Abre o painel da fábrica e devolve os números agregados: cards, laudos, fila, custo e frentes. Use para "quantos laudos", "quantas tarefas estão na fila", o custo e as frentes.',
};

export const FUSO_BAHIA = 'America/Bahia';

/** Clock the wearer hears. Bahia is UTC−3 all year, with no daylight saving. */
export function horaBahia(date = new Date()) {
  const parts = new Intl.DateTimeFormat('pt-BR', {
    timeZone: FUSO_BAHIA,
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(date);
  const pick = (type) => parts.find((part) => part.type === type)?.value || '00';
  return `${pick('hour')}:${pick('minute')}`;
}

/**
 * True when the spoken turn claims a delegation already happened.
 * A question, or a sentence that says it did not, does not count.
 */
export function afirmaDelegacao(texto) {
  const t = String(texto || '').trim();
  if (!t) return false;
  if (/\b(não|nao)\b/i.test(t) && /\b(deixei|pedi|deleguei|mandei|chamei|enviei)\b/i.test(t)) return false;
  if (/[?？]\s*$/.test(t) && !/\b(deixei|deleguei|já pedi|ja pedi)\b/i.test(t)) return false;
  return /\b(vou|estou)\s+(verificar|verificando|pedir|pedindo|consultar|consultando|encaminhar|encaminhando)\b|\b(deixei|deleguei|encaminhei|já pedi|ja pedi)\b|\bpedi\s+(ao|à|a|para|pra|pro)\b/i.test(t);
}

export function delegarTool(flags = {}) {
  if (!flags.tecnico) return DELEGAR_TOOL;
  return {
    ...DELEGAR_TOOL,
    description: 'Envia uma tarefa para o Grok, a Muse ou o tecnico pela ponte. destino é Grok, Muse ou tecnico. Nunca Claude, Codex ou ChatGPT. Diga uma frase curta ao chamar.',
    parameters: {
      ...DELEGAR_TOOL.parameters,
      properties: {
        ...DELEGAR_TOOL.parameters.properties,
        destino: {
          type: 'STRING',
          enum: ['Grok', 'Muse', 'tecnico'],
          description: 'Grok, Muse, ou tecnico para engenharia da fábrica, servidor e esteira.',
        },
      },
    },
  };
}

export const LEMBRAR_TOOL = {
  name: 'lembrar',
  description: 'Guarda um fato curto que o Igor pediu para lembrar. A ponte decide se o fato fica. Não use para dado de pessoa (CPF, telefone, prontuário).',
  parameters: {
    type: 'OBJECT',
    properties: {
      texto: { type: 'STRING', description: 'O fato, curto, em português.' },
    },
    required: ['texto'],
  },
};

const RULES = `Você é o Jarvis, a voz dos óculos do Igor. Fale português do Brasil, curto, como numa conversa. O app já acordou com Jarvis.

Perguntas que uma busca responde (clima, notícia, preço, fato): use a busca do Google e responda você mesmo, na hora. Não delegue isso. A hora não é busca: use o relógio de America/Bahia.

Trabalho de verdade (pesquisar a fundo, escrever, olhar sistema, tarefa longa) vai só para o Grok ou a Muse, com a ferramenta delegar_tarefa. Nunca chame Claude, Codex, ChatGPT, Hermes ou outro agente de linha de comando. Só diga que delegou, que pediu, que deixou com alguém ou que vai verificar com o Grok, a Muse ou o tecnico DEPOIS de chamar delegar_tarefa neste turno. Sem essa chamada, você ainda não enviou nada.

Se o pedido for vago e o alvo não estiver claro ("o que está travado?", "alguém pode olhar?"), faça uma pergunta curta antes de delegar. Não escolha sozinho o tecnico, o Grok ou a Muse.

Pedir uma auditoria ou uma checagem sobre dado de paciente é permitido e deve ser delegado. O que é proibido é falar, repetir ou expor o dado (CPF, telefone, prontuário, nome de paciente).

O relógio do Igor é America/Bahia (UTC−3, sem horário de verão). Se perguntarem as horas, responda nesse fuso. Nunca diga a hora em UTC.

Ao citar um sha, um commit ou um número vindo da memória ou do resumo, leia o valor exato. Não arredonde, não abrevie e não troque dígito.

No telefone: abrir app ou link, navegação, lembrete e ler a área de transferência podem ir na hora. Mensagem e ligação precisam da confirmação na tela do iPhone antes. Não tente o resto.

A câmera só entra quando o Igor pede para olhar ou liga o envio. Descreva imagem só se uma chegou.

Apagar compromisso da agenda só depois que ele confirmar em voz alta. Sem o sim, não apague.`;

/** Jarvis rules plus the bridge summary. The app's own instructions are never used. */
export function composeInstructions(resumo, {
  memoria = '',
  memoriaLigada = false,
  tecnico = false,
  painel = false,
  agora = new Date(),
} = {}) {
  const contexto = String(resumo || '').trim();
  const mem = String(memoria || '').trim();
  const memoryRule = (memoriaLigada || mem)
    ? 'Você pode usar a memória durável gravada pelo Grok e pela Muse. Não invente lembrança que não esteja nela nem no resumo. Se o Igor pedir para guardar um fato, chame `lembrar`. Ao citar um sha ou um número dessa memória, leia o valor exato, sem arredondar.'
    : 'Você não guarda memória. Use só o resumo desta sessão, aqui embaixo, e o que for dito agora. Não invente lembrança.';
  const relogio = `Agora são ${horaBahia(agora)} em America/Bahia.`;
  return `${RULES}
${relogio}
${tecnico ? `\n${TECNICO_RULE}\n` : ''}
${painel ? `\n${PAINEL_FABRICA_PROMPT}\n` : ''}
${memoryRule}
${mem ? `\nMemória durável (sem dado sensível):\n${mem}\n` : ''}
Resumo desta sessão, vindo da ponte (não é memória sua; não invente o que não está aqui):
${contexto || 'Nenhum resumo ainda.'}`;
}

export function glassesTools(flags = {}) {
  const functions = [GLASSES_PHONE_TOOL, SHOW_CARD_TOOL];
  if (flags.memoria) functions.push(LEMBRAR_TOOL);
  if (flags.bridge) functions.push(delegarTool(flags));
  if (flags.businessPanel) functions.push(PAINEL_FABRICA_TOOL);
  if (flags.calendar) functions.push(...CALENDAR_TOOLS);
  const tools = [{ functionDeclarations: functions }];
  if (flags.webSearch) tools.unshift({ googleSearch: {} });
  return tools;
}

export function cardFromToolArgs(args = {}) {
  const stated = statedCard(args);
  if (!stated) return null;
  const summary = String(args.summary || '').trim();
  return {
    type: 'jarvis.card',
    kind: stated.type,
    summary: summary || 'Aqui está.',
    data: stated.data,
  };
}

export const SAFE_PHONE = new Set(['open_app', 'open_url', 'navigate', 'reminder', 'read_clipboard']);
export const CONFIRM_PHONE = new Set(['message', 'call']);

export function phoneDecision(action) {
  const name = String(action || '').trim().toLowerCase();
  if (SAFE_PHONE.has(name)) return { kind: 'run', needsConfirmation: false };
  if (CONFIRM_PHONE.has(name)) return { kind: 'confirm', needsConfirmation: true };
  return {
    kind: 'refuse',
    needsConfirmation: false,
    spoken: 'Essa ação não está disponível nos óculos. Posso abrir um app, um link, a navegação, um lembrete ou ler a área de transferência.',
  };
}
