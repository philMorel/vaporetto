#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
stage="${1:?prepared source}"
out="${2:?output directory}"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$stage/target}"
export CC_wasm32_unknown_unknown="${CC_wasm32_unknown_unknown:-clang-19}"
export AR_wasm32_unknown_unknown="${AR_wasm32_unknown_unknown:-llvm-ar-19}"
CARGO_ROOT="$(cd "${CARGO_HOME:-$HOME/.cargo}" && pwd)"
export RUSTFLAGS="--remap-path-prefix=$CARGO_ROOT=/cargo"
cargo build --locked --release --target wasm32-unknown-unknown --manifest-path "$stage/Cargo.toml"
wasm-bindgen --target web --no-typescript --out-dir "$out" --out-name vaporetto_dynamic_wasm "$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/yomilay_vaporetto_wasm.wasm"
cat >>"$out/vaporetto_dynamic_wasm.js" <<'JS'

// Free isolated wasm-bindgen module only after engine.free().
export function disposeWasm() {
    cachedDataViewMemory0 = null;
    cachedUint8ArrayMemory0 = null;
    wasm = undefined;
    wasmModule = undefined;
    wasmInstance = undefined;
}
JS
python3 - "$out" <<'PY'
import hashlib,json,pathlib,sys,os
p=pathlib.Path(sys.argv[1])
names=['vaporetto-stock-predictor.zst','vaporetto_dynamic_wasm.js','vaporetto_dynamic_wasm_bg.wasm']
v={'format':'fixed-block-v1','runtimeAbi':'yomilay-hvj-data-v2-fixed-block','upstream':os.environ.get('VAPORETTO_UPSTREAM_COMMIT','0363844f2a22b2c3e377c1191e2e03d0d85ebcf2'),'stockSha256':os.environ.get('VAPORETTO_STOCK_SHA256','9bc4976ee9240c8d02159c2dc16e2de64467c5ebd9dc3d06af3c931a0410b249'),'rust':'1.101.0','wasmBindgen':'0.2.127','assets':{}}
for n in names:
    b=(p/n).read_bytes()
    v['assets'][n]={'sizeBytes':len(b),'sha256':hashlib.sha256(b).hexdigest()}
(p/'pair.json').write_text(json.dumps(v,indent=2)+'\n')
print(json.dumps(v))
PY
