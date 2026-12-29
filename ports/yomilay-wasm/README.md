# Vaporetto browser port and paired predictor

This port uses upstream Vaporetto 0.7.0 (0363844f2a22b2c3e377c1191e2e03d0d85ebcf2) and the official BSD-licensed stock predictor. The fixed-block serialization and runtime form one pair. The reviewed first release uses the exact public-data-derived stock serialization preserved in `release-input/`; its bytes are not regenerated or mixed with another serialization under that tag.

`package-reviewed-release.sh OUTPUT` builds the pinned WASM from source, verifies the exact paired model, wasm and JS SHA-256, and executes the smoke tests. CI uploads the verified files from the build and the release job publishes those same files when the reviewed tag is pushed. `build.sh OFFICIAL_STOCK.zst OUTPUT` is the source producer for new candidate pairs; the random map ordering may produce different stock bytes, which require a separate version and validation. The runtime's derived overlay is built from the user's downloaded dictionary by the caller; no private text, learned selector, or overlay is included here.

Licenses: upstream MIT/Apache-2.0, official predictor BSD and bundled C Zstandard license texts are included.

The first public pair is v0.7.0-fixed-block-v1.1. The previously validated local-only v1 runtime contained build-machine Cargo source paths in panic diagnostics. The canonical /cargo path remapping changes only that provenance/diagnostic representation, not the official stock model, JS glue, format or port source. The original local v1 was not published or overwritten. The canonical build passed the same 66,423-row fixed-block parity and 37,437 public H/V and selector-route regression tests.

The fork's default-branch watcher reads the actual newest official stable release, rebuilds the fixed-block port and official model together, requires compatible JS and completed runtime smoke before any scheduled publication, and refuses equal or older upstream versions than the actual public release. Manual candidate tests never publish. These checks establish runtime/ABI compatibility only, not new-model full-corpus accuracy.
