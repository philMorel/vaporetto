#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
[[ $# == 1 ]]
[[ "$(rustc --version)" == rustc\ 1.101.0* ]]
[[ "$(wasm-bindgen --version)" == "wasm-bindgen 0.2.127" ]]
[[ ! -e "$1" ]]; mkdir -p "$1"; out="$(realpath "$1")"
# This is the exact already-validated fixed-block v1 model, not a new
# serialization with a different map iteration order and same version tag.
stage="$(mktemp -d)"
trap 'rm -rf -- "$stage"' EXIT
cp -a "$root/Cargo.toml" "$root/Cargo.lock" "$root/src" "$root/upstream" "$stage/"
cp "$root/release-input/vaporetto-stock-predictor.zst" "$out/"
"$root/compile-runtime.sh" "$stage" "$out"
cp "$root"/../../LICENSE-{MIT,APACHE} "$root"/licenses/* "$out/"
(cd "$out"; sha256sum -c <<'SUM'
85095f844587cdf5aa46a18c354f3dfe0ce2495be34c4c28bbff30f56fde9840  vaporetto-stock-predictor.zst
717ce34fa36fc36b00bf0b1202553bf94809c9498992039624ae20aa3a843e1e  vaporetto_dynamic_wasm.js
32c5a3320d5d8c4182a5a64b69d0c11da5d750241a0b4390f0338de088182d2e  vaporetto_dynamic_wasm_bg.wasm
SUM
sha256sum vaporetto-stock-predictor.zst vaporetto_dynamic_wasm.js vaporetto_dynamic_wasm_bg.wasm pair.json LICENSE-* Vaporetto-model-BSD.txt zstd-* > SHA256SUMS)
timeout --kill-after=5 45 node "$root/smoke.mjs" "$out"
