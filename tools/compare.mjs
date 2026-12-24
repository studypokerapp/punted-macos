// Compares the Swift port against the web app on the same export.
//   node tools/compare.mjs <web-repo> <export.zip|txt>
import { execFileSync, spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import path from 'node:path';

const [web, input] = process.argv.slice(2);
const require = createRequire(path.resolve(web, 'package.json'));
const { parseText } = require('./lib/ggParser');
const { analyzeHand } = require('./lib/handAnalyzer');

const files = /\.zip$/i.test(input)
  ? new (require('adm-zip'))(input).getEntries().filter((e) => /\.txt$/i.test(e.entryName)).map((e) => e.getData().toString('utf8'))
  : [readFileSync(input, 'utf8')];
const js = new Map();
for (const text of files) {
  for (const { raw, ...hand } of parseText(text).hands) {
    const derived = analyzeHand(hand);
    // The web app's sizing entries are a subset of ours; keep the same fields.
    js.set(hand.handId, { hand, derived });
  }
}

const bin = execFileSync('swift', ['build', '-c', 'release', '--show-bin-path']).toString().trim();
const run = spawnSync(path.join(bin, 'punted-dump'), [input], { maxBuffer: 1 << 30 });
const swift = run.stdout.toString().split('\n').filter(Boolean).map((l) => JSON.parse(l));

// Deliberate differences: EV cashout lines are new.
const clean = (v) => {
  if (Array.isArray(v)) return v.filter((x) => !String(x?.type).startsWith('cashout_')).map(clean);
  if (v && typeof v === 'object') {
    return Object.fromEntries(Object.keys(v).sort()
      .filter((k) => v[k] !== null && v[k] !== undefined && !(k === 'allin' && v[k] === false))
      .map((k) => [k, clean(v[k])]));
  }
  return v;
};

const diffs = {};
let checked = 0;
let onlySwift = 0;
for (const line of swift) {
  const other = js.get(line.hand.handId);
  if (!other) { onlySwift++; continue; }
  checked++;
  for (const part of ['hand', 'derived']) {
    const a = clean(line[part]);
    const b = clean(other[part]);
    for (const key of new Set([...Object.keys(a), ...Object.keys(b)])) {
      if (JSON.stringify(a[key]) === JSON.stringify(b[key])) continue;
      const name = `${part}.${key}`;
      (diffs[name] ||= { count: 0, id: line.hand.handId, swift: a[key], web: b[key] }).count++;
    }
  }
}
console.log({ checked, webOnly: js.size - checked, swiftOnly: onlySwift, differingFields: Object.keys(diffs).length });
for (const [name, d] of Object.entries(diffs)) console.log(name, JSON.stringify(d).slice(0, 600));
process.exit(Object.keys(diffs).length || js.size !== checked ? 1 : 0);
