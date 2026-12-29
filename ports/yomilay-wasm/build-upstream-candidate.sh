#!/usr/bin/env bash
# Build a candidate from the actual stable upstream release and matching crate.
# A format/patch/JS incompatibility is a failed candidate, not a released update.
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
[[ $# == 2 ]]; version="${1#v}"; [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ ! -e "$2" ]]; mkdir -p "$2"; out="$(realpath "$2")"
stage="$(mktemp -d)"; trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/port"; cp -a "$root"/{build.sh,compile-runtime.sh,Cargo.toml,Cargo.lock,src,tools} "$stage/port/"
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 "https://api.github.com/repos/daac-tools/vaporetto/releases/tags/v$version" -o "$stage/release.json"
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 "https://index.crates.io/va/po/vaporetto" -o "$stage/crate.json"
git ls-remote --tags https://github.com/daac-tools/vaporetto.git "refs/tags/v$version" "refs/tags/v$version^{}" > "$stage/ref.txt"
python3 - "$stage" "$version" <<'PY'
import hashlib,json,pathlib,re,sys
p=pathlib.Path(sys.argv[1]);v=sys.argv[2]
r=json.loads((p/'release.json').read_text()); c=next(x for x in map(json.loads,(p/'crate.json').read_text().splitlines()) if x['vers']==v and not x['yanked'])
assert r['tag_name']=='v'+v and not r['prerelease'] and not r['draft']
a=next(a for a in r['assets'] if a['name']=='bccwj+csj-suw+unidic_pron.tar.xz')
assert a['browser_download_url'].startswith('https://github.com/daac-tools/vaporetto/releases/download/v'+v+'/')
hashes=[a['digest'].removeprefix('sha256:'),c['cksum']]
assert all(re.fullmatch('[0-9a-f]{64}',x) for x in hashes) and c['vers']==v
refs=dict(x.split('\t')[::-1] for x in (p/'ref.txt').read_text().splitlines())
commit=refs.get('refs/tags/v'+v+'^{}',refs.get('refs/tags/v'+v))
assert re.fullmatch('[0-9a-f]{40}',commit)
(p/'download.txt').write_text(a['browser_download_url']+'\n'+'\n'.join(hashes)+'\n'+commit+'\n')
PY
mapfile -t m < "$stage/download.txt"
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 "${m[0]}" -o "$stage/model.tar.xz"
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 "https://static.crates.io/crates/vaporetto/vaporetto-$version.crate" -o "$stage/vaporetto.crate"
printf '%s  %s\n' "${m[1]}" "$stage/model.tar.xz" "${m[2]}" "$stage/vaporetto.crate" | sha256sum -c -
mkdir "$stage/port/upstream"
tar -xzf "$stage/vaporetto.crate" -C "$stage/port/upstream" --strip-components=1 --no-same-owner
python3 - "$stage" "${m[3]}" <<'PY'
import json,pathlib,sys,tarfile
p=pathlib.Path(sys.argv[1])
assert json.loads((p/'port/upstream/.cargo_vcs_info.json').read_text())['git']['sha1']==sys.argv[2]
with tarfile.open(p/'model.tar.xz') as t:
 for member,name in [('bccwj+csj-suw+unidic_pron/bccwj+csj-suw+unidic_pron.model.zst','stock.zst'),('bccwj+csj-suw+unidic_pron/BSD','Vaporetto-model-BSD.txt')]:
  f=t.getmember(member); assert f.isfile(); (p/name).write_bytes(t.extractfile(f).read())
PY
# Apply exactly the reviewed stock serialization change to the matching crate.
patch --batch --fuzz=0 -d "$stage/port/upstream" -p1 < "$root/fixed-block.patch"
sed -i "s/=0\.7\.0/=$version/g" "$stage/port/Cargo.toml" "$stage/port/tools/Cargo.toml"
# New upstream version must resolve its own reviewed dependency metadata.
if [[ "$version" != 0.7.0 ]]; then
 cargo update --manifest-path "$stage/port/Cargo.toml" -p vaporetto -p vaporetto_rules
 cargo update --manifest-path "$stage/port/tools/Cargo.toml" -p vaporetto
fi
export VAPORETTO_UPSTREAM_COMMIT="${m[3]}"
export VAPORETTO_STOCK_SHA256="$(sha256sum "$stage/stock.zst" | cut -d' ' -f1)"
"$stage/port/build.sh" "$stage/stock.zst" "$out"
printf '%s  %s\n' 717ce34fa36fc36b00bf0b1202553bf94809c9498992039624ae20aa3a843e1e "$out/vaporetto_dynamic_wasm.js" | sha256sum -c -
for license in LICENSE-MIT LICENSE-APACHE; do
 curl --proto '=https' --tlsv1.2 -fsSL --retry 3 "https://raw.githubusercontent.com/daac-tools/vaporetto/${m[3]}/$license" -o "$out/$license"
done
cp "$root"/licenses/zstd-* "$stage/Vaporetto-model-BSD.txt" "$out/"
cp "$stage/port/Cargo.lock" "$out/Cargo.lock"
python3 - "$out/pair.json" "$(git -C "$root" rev-parse HEAD)" "${m[1]}" "${m[2]}" <<'PYMETA'
import json,pathlib,sys
p=pathlib.Path(sys.argv[1]);m=json.loads(p.read_text());m.update(portCommit=sys.argv[2],stockArchiveSha256=sys.argv[3],upstreamCrateSha256=sys.argv[4]);p.write_text(json.dumps(m,indent=2)+"\n")
PYMETA
(cd "$out"; sha256sum vaporetto-stock-predictor.zst vaporetto_dynamic_wasm.js vaporetto_dynamic_wasm_bg.wasm pair.json LICENSE-* Vaporetto-model-BSD.txt zstd-* Cargo.lock > SHA256SUMS; sha256sum -c SHA256SUMS)
timeout --kill-after=5 45 node "$root/smoke.mjs" "$out"
