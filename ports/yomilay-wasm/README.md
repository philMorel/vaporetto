# YomiLay Vaporetto WASM port

This branch starts at official Vaporetto v0.7.0 (0363844f2a22b2c3e377c1191e2e03d0d85ebcf2). The fork's default branch is unchanged. The port applies the tested inference-only stock predictor optimization in predictor.rs and exposes the dynamic V100 overlay as a WebAssembly interface. It does not read or ship JMdict. YomiLay supplies candidate pairs separately, computes independent membership when building its shared cache, and restores the approved overlay at runtime. The bundled licenses retain upstream attribution (code: MIT OR Apache-2.0; official stock model: the distributed BSD notice).

## CI and release boundaries

The YomiLay Vaporetto WASM workflow builds on branch pushes. It installs the matching Rust and WASM tools, verifies the official compressed model before extracting just the required files, and tests the WASM output against the decoded model in Node. It checks stock readings/spans, candidate abstention/overlay and rejection of a changed model. It produces a zipped CI artifact with the WASM, generated browser glue, required precompiled stock predictor, source/license and per-file identity metadata. Never substitute a model from another build: before Rust deserializes the predictor, it verifies the exact compiled size and SHA-256.

Outdated upstream information is reported without rebasing or accepting an ABI change automatically. To update the upstream source or model, review the upstream changes, build and compare full-product accuracy and actual desktop/mobile behavior before promotion. The workflow does not create a public release or sign YomiLay's update catalog. A promoted download release needs its own immutable version and hash for the WASM/predictor pair. Serialized output may vary across builds. The artifact records whether the generated JS glue is byte-identical to the reviewed YomiLay glue; if it is not, do not advertise the WASM as a drop-in update. When publishing, use a reviewed tag and the exact retained CI artifact rather than regenerating potentially different bytes.

## Local build

From this checkout, use Rust 1.101.0 with wasm32-unknown-unknown, wasm-bindgen 0.2.127, Node 24, Python 3 and standard Unix tools:

    ports/yomilay-wasm/build.sh /absolute/path/to/new-output-directory

Pass the official stock tar.xz as the optional second argument for an offline cached build of the same inputs. Cargo uses locked dependencies. Source attributions and exact checksums accompany the result.
