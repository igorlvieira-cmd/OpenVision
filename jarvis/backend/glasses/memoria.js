import { personalDataHits } from './personalData.js';

/** Most recent facts kept for the live prompt. */
export const MEMORY_ITEM_CAP = 40;
/** About two thousand tokens of Portuguese text. */
export const MEMORY_CHAR_CAP = 8000;

/**
 * Non-sensitive memory for the model. Drops `sensivel` items and any text that
 * looks like personal data. Newest first, then the item cap and the character cap.
 */
export function selectMemory(body) {
  const raw = Array.isArray(body) ? body : (body?.itens || body?.items || []);
  const ordered = raw
    .map((item, index) => ({ item, index }))
    .sort((a, b) => {
      const ta = Date.parse(a.item?.atualizado_em || '') || 0;
      const tb = Date.parse(b.item?.atualizado_em || '') || 0;
      return tb - ta || a.index - b.index;
    });
  const chosen = [];
  let chars = 0;
  for (const { item } of ordered) {
    if (chosen.length >= MEMORY_ITEM_CAP) break;
    if (!item || item.sensivel === true) continue;
    const texto = String(item.texto || '').trim();
    if (!texto) continue;
    if (personalDataHits({ texto }).length) continue;
    const room = MEMORY_CHAR_CAP - chars;
    if (room <= 0) break;
    const slice = texto.slice(0, room);
    chars += slice.length;
    chosen.push({
      id: String(item.id || ''),
      texto: slice,
      fonte: String(item.fonte || ''),
    });
  }
  return chosen;
}

export function formatMemory(items) {
  return items.map((item) => `- (${item.fonte || 'ponte'}) ${item.texto}`).join('\n');
}
