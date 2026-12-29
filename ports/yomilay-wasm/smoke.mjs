import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {join} from 'node:path';
const dir=process.argv[2], load=n=>readFileSync(join(dir,n));
const js=load('vaporetto_dynamic_wasm.js').toString('base64'), wasm=load('vaporetto_dynamic_wasm_bg.wasm'), model=load('vaporetto-stock-predictor.zst');
const input='まぁ社長は火星猫だ';
for(let i=0;i<2;i++){
 const api=await import('data:text/javascript;base64,'+js+'#'+i);
 api.initSync({module:wasm});
 assert.equal(api.predictor_identity(),model.length+':'+createHash('sha256').update(model).digest('hex'));
 const engine=new api.DecodedPredictor(model).finish();
 try{
  const words=JSON.parse(engine.analyze(input)).words;
  assert.equal(words.map(w=>w.word).join(''),input);
  // Published upstream README's fixed example, not selected from the test corpus.
  assert.ok(words.some(w=>w.word==='社長'&&w.tags.includes('シャチョー')));
  let end=0;for(const w of words){assert.equal(w.char_span[0],end);end=w.char_span[1];assert.equal(end-w.char_span[0],Array.from(w.word).length);}
  const c=[['龘ヨミレイ試験','よみれい'],['絶ヲポ試験','ぜつをぽ'],['絶ヲポ試験','ちがう']];
  assert.deepEqual(JSON.parse(engine.compute_membership(JSON.stringify(c))),[0]);
  assert.deepEqual(JSON.parse(engine.restore_overlay(JSON.stringify([c[0]]))),{[c[0][0]]:c[0][1]});
 }finally{engine.free();api.disposeWasm();}
}
console.log('Exact paired identity, official README reading, spans, complement, and two open/close cycles passed.');
