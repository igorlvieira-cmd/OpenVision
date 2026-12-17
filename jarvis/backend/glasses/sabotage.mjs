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
