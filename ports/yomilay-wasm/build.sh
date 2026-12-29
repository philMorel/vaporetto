#!/usr/bin/env bash
# Rebuild one paired fixed-block predictor and browser executable from official stock.
# Output only local artifacts; no signing, uploading, or publishing.
set -euo pipefail
if [[ $# != 2 ]]; then echo "Usage: $0 OFFICIAL_STOCK.zst OUTPUT_DIRECTORY" >&2; exit 2; fi
root="$(cd "$(dirname "$0")" && pwd)"
model="$(realpath "$1")"
mkdir -p "$2"; out="$(realpath "$2")"
printf '9bc4976ee9240c8d02159c2dc16e2de64467c5ebd9dc3d06af3c931a0410b249  %s\n' "$model" | sha256sum --check -
[[ "$(stat -c %s "$model")" == 5328851 ]]
[[ "$(rustc --version)" == rustc\ 1.101.0* ]]
[[ "$(wasm-bindgen --version)" == "wasm-bindgen 0.2.127" ]]
export CC_wasm32_unknown_unknown="${CC_wasm32_unknown_unknown:-clang-19}"
export AR_wasm32_unknown_unknown="${AR_wasm32_unknown_unknown:-llvm-ar-19}"
stage="$(mktemp -d)"
trap 'rm -rf -- "$stage"' EXIT
cp -a "$root/Cargo.toml" "$root/Cargo.lock" "$root/src" "$root/upstream" "$root/tools" "$stage/"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$stage/target}"
cargo run --locked --release --manifest-path "$stage/tools/Cargo.toml" -- "$model" "$out/vaporetto-stock-predictor.zst" "$stage/src/stock_metadata.rs"
n="$(stat -c %s "$out/vaporetto-stock-predictor.zst")"
sha="$(sha256sum "$out/vaporetto-stock-predictor.zst" | cut -d' ' -f1)"
printf 'pub const COMPRESSED_BYTES:usize=%s;\npub const SHA256_HEX:&str="%s";\n' "$n" "$sha" > "$stage/src/model_identity.rs"
cp "$stage/src/stock_metadata.rs" "$stage/src/model_identity.rs" "$out/"
"$root/compile-runtime.sh" "$stage" "$out"
