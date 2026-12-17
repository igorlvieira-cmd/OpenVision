import { spawnSync } from 'node:child_process';
import fs from 'node:fs';

// Each case breaks one behavior and expects its test to go red, then puts the file back.
const cases = [
  {
    name: 'protocol',
    file: 'glasses/protocol.js',
    from: "type: 'session.created'",
    to: "type: 'session.quebrada'",
    pattern: 'protocol: session.created',
  },
  {
    name: 'delegation',
    file: 'glasses/agentsGate.js',
    from: "return nome === 'grok' || nome === 'muse';",
    to: 'return false;',
    pattern: 'delegation: round trip',
  },
  {
    name: 'context',
    file: 'glasses/rules.js',
    from: 'const contexto = String(resumo || \'\').trim();',
    to: "const contexto = '';",
    pattern: 'context: summary',
  },
  {
    name: 'transcript',
    file: 'glasses/bridge.js',
    from: "transcript: (body) => call('POST', '/v1/transcricao', body),",
    to: "transcript: (body) => call('POST', '/v1/transcricao-off', body),",
    pattern: 'transcript: posted',
  },
  {
    name: 'backoff',
    file: 'glasses/backoff.js',
    from: 'this.stopped = true;',
    to: 'this.stopped = false;',
    pattern: 'backoff: 1011',
  },
  {
    name: 'cost',
    file: 'glasses/costGuard.js',
    from: 'return read().ms < ceilingMinutes * 60_000;',
    to: 'return true;',
    pattern: 'cost: ceiling',
  },
  {
    name: 'panel',
    file: 'glasses/personalData.js',
    from: 'const hits = personalDataHits(body);',
    to: 'const hits = [];',
    pattern: 'panel: personal data',
  },
  {
    name: 'memoria-flag',
    file: 'glasses/session.js',
    from: 'if (flags.memoria && state.bridge) {',
    to: 'if (state.bridge) {',
    pattern: 'memoria: flag off',
  },
  {
    name: 'memoria-sensitive',
    file: 'glasses/memoria.js',
    from: 'if (!item || item.sensivel === true) continue;',
    to: 'if (!item) continue;',
    pattern: 'sensitive items are never injected',
  },
  {
    name: 'tecnico-flag',
    file: 'glasses/agentsGate.js',
    from: "if (nome === 'tecnico') return flags.tecnico === true;",
    to: "if (nome === 'tecnico') return true;",
    pattern: 'tecnico: flag off',
  },
  {
    name: 'memoria-cap',
    file: 'glasses/memoria.js',
    from: 'if (chosen.length >= MEMORY_ITEM_CAP) break;',
    to: 'if (chosen.length >= 100000) break;',
    pattern: 'the cap holds',
  },
  {
    name: 'image-photo',
    file: 'glasses/session.js',
    from: 'enviarTurno(partesComQuadro(op.data, op.text));',
    to: 'state.gemini.sendRealtimeInput?.({ video: { mimeType: op.mime || \'image/jpeg\', data: op.data } });\n'
      + '          enviarTurno([{ text: op.text }]);',
    pattern: 'image: photo with text',
  },
  {
    name: 'image-respond',
    file: 'glasses/session.js',
    from: 'enviarTurno(partesComQuadro(quadro.data, TEXTO_QUADRO));',
    to: 'enviarTurno([{ text: TEXTO_QUADRO }]);',
    pattern: 'image: frame then response.create',
  },
  {
    name: 'image-video',
    file: 'glasses/session.js',
    from: 'state.gemini.sendRealtimeInput?.({ video: { mimeType: op.mime || \'image/jpeg\', data: op.data } });',
    to: 'enviarTurno([{ text: \'sem video\' }]);',
    pattern: 'image: a live frame without a question',
  },
  {
    name: 'image-stale',
    file: 'glasses/session.js',
    from: 'if (now() - quadro.em > QUADRO_RECENTE_MS) return null;',
    to: 'if (false) return null;',
    pattern: 'image: a frame older than the window',
  },
  {
    name: 'image-question',
    file: 'glasses/session.js',
    from: 'quadro ? partesComQuadro(quadro.data, op.text) : [{ text: op.text }]',
    to: '[{ text: op.text }]',
    pattern: 'image: a question just after a frame',
  },
];

let failed = 0;
for (const item of cases) {
  const original = fs.readFileSync(item.file, 'utf8');
  if (!original.includes(item.from)) {
    console.error(`marcador ausente: ${item.name}`);
    failed += 1;
    continue;
  }
  fs.writeFileSync(item.file, original.replace(item.from, item.to));
  const run = spawnSync(process.execPath, ['--test', '--test-force-exit', '--test-name-pattern', item.pattern, 'glasses/glasses.test.js'], {
    encoding: 'utf8',
  });
  fs.writeFileSync(item.file, original);
  const out = `${run.stdout || ''}\n${run.stderr || ''}`;
  const red = run.status !== 0 && /# fail [1-9]/.test(out);
  if (!red) {
    console.error(`sabotagem não ficou vermelha: ${item.name}\n${out.slice(-800)}`);
    failed += 1;
  } else {
    console.log(`vermelho como esperado: ${item.name}`);
  }
}
if (failed) process.exit(1);
console.log(`sabotagem: ${cases.length} peças ficaram vermelhas`);
