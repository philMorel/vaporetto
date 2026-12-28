#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
out="$(realpath -m "${1:?Usage: build.sh OUT [stock-model.tar.xz]}")"
archive="${2:-}"
release=v0.7.0
upstream=0363844f2a22b2c3e377c1191e2e03d0d85ebcf2
name='bccwj+csj-suw+unidic_pron'
archive_sha=b12a2c308b30f7340d6fd9532136553e237182f0540a7a1a8d693e7b67ffce98
model_sha=9bc4976ee9240c8d02159c2dc16e2de64467c5ebd9dc3d06af3c931a0410b249
glue_expected=c84fb6b62bc6e5bd59b4ff238ab08435d7cb34bb0c4cc6204fd821c0dbb0473e
test "$(wasm-bindgen -V)" = 'wasm-bindgen 0.2.127'
test "$(rustc -V | cut -d' ' -f2)" = '1.101.0'
git -C "$root" merge-base --is-ancestor "$upstream" HEAD
mkdir "$out"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
if [[ -z "$archive" ]]; then
  archive="$work/stock.tar.xz"
  curl --proto '=https' --tlsv1.2 -fLSs --retry 3 "https://github.com/daac-tools/vaporetto/releases/download/$release/bccwj%2Bcsj-suw%2Bunidic_pron.tar.xz" -o "$archive"
fi
printf '%s  %s\n' "$archive_sha" "$archive" | sha256sum -c -
model="$work/$name.model.zst"
tar -xOf "$archive" "$name/$name.model.zst" > "$model"
tar -xOf "$archive" "$name/BSD" > "$out/Vaporetto-model-BSD.txt"
printf '%s  %s\n' "$model_sha" "$model" | sha256sum -c -
cp "$root/../../LICENSE-MIT" "$root/../../LICENSE-APACHE" "$out/"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$work/target}"
cargo build --manifest-path "$root/tools/Cargo.toml" --locked --release
stock="$out/vaporetto-stock-predictor.zst"
"$CARGO_TARGET_DIR/release/yomilay-vaporetto-serialize" "$model" "$stock" "$root/src/stock_metadata.rs"
python3 - "$stock" "$root/src/model_identity.rs" <<'PYTHON'
import hashlib, pathlib, sys
data, output = map(pathlib.Path, sys.argv[1:])
digest = hashlib.sha256(data.read_bytes()).digest()
output.write_text(f"pub const COMPRESSED_BYTES:usize={data.stat().st_size};\npub const SHA256:[u8;32]=[{','.join(map(str, digest))}];\n")
PYTHON
cargo build --manifest-path "$root/Cargo.toml" --locked --release --target wasm32-unknown-unknown
wasm-bindgen --target web --no-typescript --out-dir "$out" --out-name vaporetto_dynamic_wasm \
  "$CARGO_TARGET_DIR/wasm32-unknown-unknown/release/yomilay_vaporetto_wasm.wasm"
cat >> "$out/vaporetto_dynamic_wasm.js" <<'GLUE'

// Free isolated wasm-bindgen module only after engine.free().
export function disposeWasm() {
    cachedDataViewMemory0 = null;
    cachedUint8ArrayMemory0 = null;
    wasm = undefined;
    wasmModule = undefined;
    wasmInstance = undefined;
}
GLUE
node "$root/smoke.mjs" "$out"
glue_sha="$(sha256sum "$out/vaporetto_dynamic_wasm.js" | cut -d' ' -f1)"
if [[ "$glue_sha" != "$glue_expected" ]]; then
  echo "::warning::WASM is not a drop-in for the reviewed YomiLay JS glue; this pair needs review"
fi
rev="$(git -C "$root" rev-parse HEAD)"
python3 - "$out" "$release" "$upstream" "$rev" "$archive_sha" "$model_sha" "$glue_expected" <<'PYTHON'
import hashlib, json, pathlib, sys
out, release, upstream, commit, archive, model, baseline = sys.argv[1:]
out = pathlib.Path(out)
artifacts = {}
for name in ('vaporetto_dynamic_wasm.js', 'vaporetto_dynamic_wasm_bg.wasm', 'vaporetto-stock-predictor.zst'):
    artifact = out / name
    artifacts[name] = {'sizeBytes': artifact.stat().st_size, 'sha256':hashlib.sha256(artifact.read_bytes()).hexdigest()}
glue = artifacts['vaporetto_dynamic_wasm.js']['sha256']
metadata = {'upstream': {'release': release, 'commit': upstream, 'modelArchiveSha256': archive, 'stockModelSha256': model},
            'forkCommit':commit, 'rust':'1.101.0', 'wasmBindgen':'0.2.127',
            'executableAbi':'vaporetto-v100:'+glue, 'matchesReviewedGlue':glue==baseline,
            'activation':'WASM and this exact stock predictor together; no JMdict in these artifacts.',
            'artifacts':artifacts}
(out / 'compatibility.json').write_text(json.dumps(metadata, indent=2)+'\n')
PYTHON
(cd "$out" && sha256sum LICENSE-* Vaporetto-model-BSD.txt vaporetto_dynamic_wasm.js vaporetto_dynamic_wasm_bg.wasm vaporetto-stock-predictor.zst compatibility.json > SHA256SUMS && cat SHA256SUMS)
