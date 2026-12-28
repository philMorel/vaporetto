// Stock-only offline preparation. No JMdict data is read by this tool.
use std::{collections::{BTreeMap, HashMap, HashSet}, fs::File, io::{BufWriter, Write}};
use vaporetto::{Model, Predictor};
fn mixed(s: &str) -> bool {
    let han = s.chars().any(|c| ('\u{3400}'..='\u{9fff}').contains(&c)
        || ('\u{20000}'..='\u{3134f}').contains(&c) || matches!(c,'々'|'〆'|'〇'));
    let kata = s.chars().any(|c| ('\u{30a1}'..='\u{30fa}').contains(&c));
    han && kata
}
fn median(mut v: Vec<i32>) -> i32 {v.sort_unstable(); v[(v.len()-1)/2]}
fn stock_metadata(model: &Model, out: File) {
    let tags: HashSet<&str> = model.tag_models().iter().map(|t| t.token()).collect();
    let mut boundary_only: Vec<_> = model.dictionary().iter()
        .map(|d| d.get_word()).filter(|w| !tags.contains(w)
            && w.chars().any(|c| ('\u{30a1}'..='\u{30fa}').contains(&c))).collect();
    boundary_only.sort_unstable(); boundary_only.dedup();
    let mut buckets: HashMap<(usize,usize),Vec<i32>> = HashMap::new();
    let mut pooled: [Vec<i32>;3] = Default::default();
    for d in model.dictionary() {
        if !mixed(d.get_word()) { continue; }
        let n = d.get_word().chars().count();
        for (i,&weight) in d.get_weights().iter().enumerate() {
            let typ = if i==0 {0} else if i==n {2} else {1};
            buckets.entry((n,typ)).or_default().push(weight);
            pooled[typ].push(weight);
        }
    }
    let q50: BTreeMap<_,_> = buckets.into_iter().filter(|(_,v)|v.len()>=20)
        .map(|(k,v)|(k,median(v))).collect();
    let mut out = BufWriter::new(out);
    writeln!(out, "// Generated solely from the original stock Vaporetto model.").unwrap();
    writeln!(out, "pub const BOUNDARY_ONLY: &[&str] = &[").unwrap();
    for w in boundary_only { writeln!(out,"    {:?},",w).unwrap(); }
    writeln!(out, "];\npub const Q50: &[(usize,usize,i32)] = &[").unwrap();
    for ((n,t),v) in q50 { writeln!(out, "    ({n},{t},{v}),").unwrap(); }
    writeln!(out, "];\npub const GLOBAL: [i32;3] = {:?};",pooled.map(median)).unwrap();
}
fn main() {
    let mut args = std::env::args_os().skip(1);
    let input = args.next().expect("original stock zstd model");
    let output = args.next().expect("serialized zstd predictor");
    let metadata = args.next().expect("stock metadata source output");
    assert!(args.next().is_none());
    let model = Model::read(zstd::Decoder::new(File::open(input).unwrap()).unwrap()).unwrap();
    stock_metadata(&model, File::create(metadata).unwrap());
    let predictor = Predictor::new(model, true).unwrap();
    let data = predictor.serialize_to_vec().unwrap();
    eprintln!("serialized predictor bytes={}", data.len());
    let mut encoder = zstd::Encoder::new(File::create(output).unwrap(), 19).unwrap();
    encoder.write_all(&data).unwrap(); encoder.finish().unwrap();
}
