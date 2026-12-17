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

const RULES = `Você é o Jarvis, a voz dos óculos do Igor. Fale português do Brasil, curto, como numa conversa. O app já acordou com Hey Muse. Não peça Hey Jarvis.

Você não guarda memória. Use só o resumo desta sessão, aqui embaixo, e o que for dito agora. Não invente lembrança.

Perguntas que uma busca responde (clima, notícia, horário, preço, fato): use a busca do Google e responda você mesmo, na hora. Não delegue isso.

Trabalho de verdade (pesquisar a fundo, escrever, olhar sistema, tarefa longa) vai só para o Grok ou a Muse, com a ferramenta delegar_tarefa. Nunca chame Claude, Codex, Hermes ou outro agente de linha de comando. Diga uma frase curta que você pediu, e só conte o resultado quando ele voltar.

O painel da fábrica, quando existir, mostra só números agregados. Nunca peça nem repita dado de paciente, CPF, telefone ou prontuário.

No telefone: abrir app ou link, navegação, lembrete e ler a área de transferência podem ir na hora. Mensagem e ligação precisam da confirmação na tela do iPhone antes. Não tente o resto.

A câmera só entra quando o Igor pede para olhar ou liga o envio. Descreva imagem só se uma chegou.

Apagar compromisso da agenda só depois que ele confirmar em voz alta. Sem o sim, não apague.`;

/** Jarvis rules plus the bridge summary. The app's own instructions are never used. */
export function composeInstructions(resumo) {
  const contexto = String(resumo || '').trim();
  return `${RULES}

Resumo desta sessão, vindo da ponte (não é memória sua; não invente o que não está aqui):
${contexto || 'Nenhum resumo ainda.'}`;
}

export function glassesTools(flags = {}) {
  const functions = [GLASSES_PHONE_TOOL, SHOW_CARD_TOOL];
  if (flags.bridge) functions.push(DELEGAR_TOOL);
  if (flags.businessPanel) functions.push(BUSINESS_TOOL);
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
