//! Browser-compatible binding for Vaporetto's actual 0.7.0 native inference.
//! The KyTea full-width filter and tag prediction are identical to the
//! benchmark. Only tokenization is normalized; surfaces are original Unicode
//! scalar slices, and span indices are Unicode code-point indices.
use zstd::stream::read::Decoder as StreamingDecoder;
use serde::Serialize;
use vaporetto::{Predictor, Sentence, CharacterBoundary};
use std::collections::{HashMap,HashSet,BTreeMap};
mod stock_metadata;
mod model_identity;
use vaporetto_rules::{string_filters::KyteaFullwidthFilter, StringFilter};
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
pub struct VaporettoEngine {
    predictor: Predictor,
    overlay: HashMap<String,String>,
    prefixes: HashSet<String>,
}

#[derive(Serialize)]
struct Word<'a> {
    word: &'a str,
    char_span: [usize; 2],
    tags: Vec<Option<&'a str>>,
}

#[derive(Serialize)]
struct Analysis<'a> {
    words: Vec<Word<'a>>,
}

fn js_error(stage: &str, err: impl std::fmt::Display) -> JsValue {
    JsValue::from_str(&format!("{stage}: {err}"))
}

/// Compiled stock identity; the caller compares this with the signed catalog.
#[wasm_bindgen]
pub fn predictor_identity()->String{
    format!("{}:{}",model_identity::COMPRESSED_BYTES,model_identity::SHA256_HEX)
}

/// Authenticated streaming fixed-block loader. The private host verifies the
/// exact input using WebCrypto against the signed model spec before calling.
#[wasm_bindgen]
pub struct DecodedPredictor {
    predictor: Predictor,
}
#[wasm_bindgen]
impl DecodedPredictor {
    #[wasm_bindgen(constructor)]
    pub fn new(data: &[u8]) -> Result<Self, JsValue> {
        if data.len() != model_identity::COMPRESSED_BYTES
        {
            return Err(JsValue::from_str("Vaporetto predictor paired size mismatch"));
        }

        let reader = StreamingDecoder::new(data)
            .map_err(|err| js_error("Vaporetto zstd predictor", err))?;
        let reader = std::io::BufReader::with_capacity(65536, reader);
        // SAFETY: private host compares the signed spec with predictor_identity and
        // authenticates the exact bytes once before this unchecked decoding.
        let predictor = unsafe { Predictor::deserialize_from_reader_unchecked(reader) }
            .map_err(|err| js_error("Vaporetto predictor stream", err))?;
        Ok(Self { predictor })
    }

    pub fn finish(self) -> Result<VaporettoEngine, JsValue> {
        Ok(VaporettoEngine { predictor:self.predictor,overlay:HashMap::new(),prefixes:HashSet::new() })

    }
}

#[wasm_bindgen]
impl VaporettoEngine {

    /// Cache construction only: derive original-candidate indices from actual stock
    /// tag and boundary membership. A conflicting normalized spelling is excluded
    /// even if one spelling's reading occurs more than once.
    pub fn compute_membership(&self, data:&str)->Result<String,JsValue>{
        let candidates:Vec<(String,String)>=serde_json::from_str(data).map_err(|e|js_error("membership JSON",e))?;
        let filter=KyteaFullwidthFilter;
        let mut absent:BTreeMap<String,(String,Vec<usize>)>=BTreeMap::new();
        let mut conflicts=HashSet::new();
        for (i,(surface,rd)) in candidates.into_iter().enumerate() {
            let surface=filter.filter(&surface).to_string();
            if self.predictor.has_tag_token(&surface)||stock_metadata::BOUNDARY_ONLY.binary_search(&surface.as_str()).is_ok(){continue}
            if let Some((old,indices))=absent.get_mut(&surface) {
                if *old!=rd {conflicts.insert(surface.clone());}
                indices.push(i);
            } else {
                absent.insert(surface,(rd,vec![i]));
            }
        }
        let mut indices:Vec<usize>=absent.into_iter().filter(|(key,_)|!conflicts.contains(key)).flat_map(|(_,(_,indices))|indices).collect();
        indices.sort_unstable();
        serde_json::to_string(&indices).map_err(|e|js_error("membership indices",e))
    }

    /// Normal startup only: materialize the already validated complement.
    /// No stock tag/model membership lookup occurs in this method.
    pub fn restore_overlay(&mut self, data:&str)->Result<String,JsValue>{
        let candidates:Vec<(String,String)>=serde_json::from_str(data).map_err(|e|js_error("overlay JSON",e))?;
        let filter=KyteaFullwidthFilter;
        let mut absent:BTreeMap<String,String>=BTreeMap::new();
        for (surface,rd) in candidates {
            let surface=filter.filter(&surface).to_string();
            if let Some(old)=absent.insert(surface,rd.clone()) {
                if old!=rd {return Err(JsValue::from_str("Conflicting normalized cached overlay readings"));}
            }
        }
        self.prefixes=absent.keys().flat_map(|w|w.char_indices().skip(1).map(move |(i,_)|w[..i].to_owned())).collect();
        self.overlay=absent.iter().map(|(k,v)|(k.clone(),v.clone())).collect();
        serde_json::to_string(&absent).map_err(|e|js_error("overlay provenance",e))
    }
    pub fn analyze(&self, source: &str) -> Result<String, JsValue> {
        if source.is_empty() {
            return Ok("{\"words\":[]}".to_owned());
        }
        let normalized = KyteaFullwidthFilter.filter(source);
        let offsets: Vec<usize> = source
            .char_indices()
            .map(|(offset, _)| offset)
            .chain(std::iter::once(source.len()))
            .collect();
        if normalized.chars().count() + 1 != offsets.len() {
            return Err(JsValue::from_str("Vaporetto normalization changed character count"));
        }
        let mut sentence = Sentence::default();
        sentence.update_raw(normalized.clone())
            .map_err(|err| js_error("Vaporetto input", err))?;
        self.predictor.predict(&mut sentence);
        let mut scores=sentence.boundary_scores().to_vec();
        let norm_offsets:Vec<usize>=normalized.char_indices().map(|(i,_)|i).chain(std::iter::once(normalized.len())).collect();
        let n=norm_offsets.len()-1;
        for a in 0..n {
            for b in a+1..=n{
                let w=&normalized[norm_offsets[a]..norm_offsets[b]];
                if self.overlay.contains_key(w) {
                    let len=b-a;
                    for i in 0..=len {let pos=a+i;if pos>0&&pos<n{
                        let typ=if i==0{0}else if i==len{2}else{1};
                        let weight=stock_metadata::Q50.iter().find(|&&(l,t,_)|l==len&&t==typ).map(|x|x.2).unwrap_or(stock_metadata::GLOBAL[typ]);
                        scores[pos-1]=scores[pos-1].wrapping_add(weight);
                    }}
                }
                if !self.prefixes.contains(w){break}
            }
        }
        for (boundary,&score) in sentence.boundaries_mut().iter_mut().zip(&scores) {
            *boundary=if score>0 {CharacterBoundary::WordBoundary}else{CharacterBoundary::NotWordBoundary};
        }
        sentence.fill_tags();
        let words = sentence
            .iter_tokens()
            .map(|token| Word {
                word: &source[offsets[token.start()]..offsets[token.end()]],
                char_span: [token.start(), token.end()],
                tags: if let Some(rd)=self.overlay.get(&normalized[norm_offsets[token.start()]..norm_offsets[token.end()]]) {
                    vec![Some(rd.as_str())]
                } else {token.tags().iter().map(|tag| tag.as_deref()).collect()},
            })
            .collect();
        serde_json::to_string(&Analysis { words })
            .map_err(|err| js_error("Vaporetto output", err))
    }
}

/// Expose linear-memory usage for portable diagnostics without host-specific APIs.
#[wasm_bindgen]
pub fn wasm_memory_bytes() -> usize {
    core::arch::wasm32::memory_size(0) * 65536
}
