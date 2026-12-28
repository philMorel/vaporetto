import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
const dir = process.argv[2];
const load = name => readFileSync(join(dir, name));
const glue = load('vaporetto_dynamic_wasm.js').toString('base64');
const wasm = load('vaporetto_dynamic_wasm_bg.wasm'), model = load('vaporetto-stock-predictor.zst');
const input = '今日は日本語を読む。';
for (let open = 0; open < 2; open++) {
  const api = await import('data:text/javascript;base64,'+glue+'#'+open);
  api.initSync({module:wasm});
  const corrupted = Buffer.from(model);
  corrupted[corrupted.length-1] ^= 1;
  assert.throws(() => new api.DecodedPredictor(corrupted), /SHA-256\/size mismatch/);
  const engine = new api.DecodedPredictor(model).finish();
  try {
    const c = [['日本語','にほんご'], ['龘ヨミレイ試験','よみれい'], ['絶ヲポ試験','ぜつをぽ'], ['絶ヲポ試験','ちがう']];
    assert.deepEqual(JSON.parse(engine.compute_membership(JSON.stringify(c))), [1]);
    assert.deepEqual(JSON.parse(engine.restore_overlay(JSON.stringify([c[1]]))), {[c[1][0]]:c[1][1]});
    const words = JSON.parse(engine.analyze(input)).words;
    assert.equal(words.map(w => w.word).join(''), input);
    assert.ok(words.some(w => w.word==='日本語' && w.tags.includes('にほんご')));
    let last = 0;
    for (const {word,char_span:[start,end]} of words) {
      assert.equal(start,last);
      assert.equal(end-start,Array.from(word).length);
      last=end;
    }
  } finally {
    engine.free();
    api.disposeWasm();
  }
}
console.log('Stock reading, source spans, independent complement, conflict rejection, corrupt model, and two WASM open/close cycles passed.');
