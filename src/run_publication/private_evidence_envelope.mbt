///|
let private_evidence_version = "actql-private-publication-evidence/0.1"

///|
fn private_evidence_envelope_text(
  nonce : String,
  tag : String,
  ciphertext : String,
) -> String {
  "{\"version\":\"" +
  private_evidence_version +
  "\",\"nonce\":\"" +
  nonce +
  "\",\"tag\":\"" +
  tag +
  "\",\"ciphertext\":\"" +
  ciphertext +
  "\"}"
}

///|
let private_evidence_empty_envelope : String = private_evidence_envelope_text(
  "", "", "",
)

///|
let private_evidence_envelope_fixed : Int32 = private_evidence_empty_envelope.length() +
  16 +
  24

///|
/// Exact plaintext ceiling for one existing physical Store record. The
/// ciphertext expands by whole Base64 groups and keeps the original nonce,
/// tag and framing. The caller still funds all simultaneously held buffers.
pub fn private_evidence_plaintext_limit(record_limit : Int32) -> Int32 {
  if record_limit <= private_evidence_envelope_fixed {
    return 0
  }
  ((record_limit - private_evidence_envelope_fixed) / 4 * 3).min(1048576)
}

///|
/// The byte quote of a supported plaintext in the existing envelope.
pub fn private_evidence_record_bytes(
  plaintext : Int32,
  extent~ : PrivateEvidenceExtent = EvidenceLeaf,
) -> Int32? {
  guard plaintext > 0 && plaintext <= extent.limit() else { return None }
  Some(private_evidence_envelope_fixed + 4 * ((plaintext + 2) / 3))
}

///|
/// Exact envelope bytes and the bytes of that envelope as a quoted JSON
/// string. The Base64 fields need no escaping, so only the existing fixed
/// frame contributes escapes. No ciphertext or placeholder payload is built.
pub fn private_evidence_embedded_record_bytes(
  plaintext : Int32,
  extent~ : PrivateEvidenceExtent = EvidenceLeaf,
) -> (Int32, Int64)? {
  guard private_evidence_record_bytes(plaintext, extent~) is Some(bytes) &&
    @encode.quoted_string_construction_extent(private_evidence_empty_envelope)
    is Some((quoted, _)) else {
    return None
  }
  Some(
    (
      bytes,
      quoted + (bytes - private_evidence_empty_envelope.length()).to_int64(),
    ),
  )
}

///|
pub(all) enum PrivateEvidenceExtent {
  EvidenceLeaf
  ModelInput
  OriginalModelState
  SourceCapture
  StoreRecord(Int32)
}

///|
pub fn PrivateEvidenceExtent::limit(self : Self) -> Int32 {
  match self {
    StoreRecord(configured) =>
      // The complete canonical envelope must fit one signed byte extent.
      configured
      .max(0)
      .min((2147483647 - private_evidence_envelope_fixed) / 4 * 3)
    EvidenceLeaf => 1048576
    ModelInput => 3 * 1048576
    OriginalModelState =>
      (4 * 1048576 - private_evidence_envelope_fixed) / 4 * 3
    // The existing Source continuation bounds the wire before encryption.
    SourceCapture => 2_000_000
  }
}

///|
/// This protocol preimage binds the role and identity. It issues no authority.
pub fn private_evidence_aad(name : String, cid : String) -> Bytes? {
  if ![
      "effect_preview", "effect_capture", "effect_catalog", "credential_raw_observation",
      "continuation_record", "checkpoint", "review_projection", "model_call_attempt",
      "model_attempt_accounting", "model_attempt_outcome", "model_dispatch_authority",
      "model_slot_capture", "model_invocation_evidence", "model_capture_bundle",
      "model_attachment_admission", "model_raw_response", "model_raw_response_descriptor",
      "captured_input", "source_evidence", "observation_set", "run_invocation",
    ].contains(name) {
    return None
  }
  private_evidence_role_aad(name, cid)
}

///|
/// The existing continuation Store role for original Model state.
pub fn original_model_state_evidence_aad(cid : String) -> Bytes? {
  private_evidence_role_aad("original_model_state", cid)
}

///|
/// The existing Source capture role in the continuation Store.
pub fn source_capture_evidence_aad(cid : String) -> Bytes? {
  private_evidence_role_aad("source_capture", cid)
}

///|
fn private_evidence_role_aad(name : String, cid : String) -> Bytes? {
  if cid.length() != 71 || !cid.has_prefix("sha256:") {
    return None
  }
  for ch in cid[7:] {
    if !((ch >= 'a' && ch <= 'f') || (ch >= '0' && ch <= '9')) {
      return None
    }
  }
  Some(
    @utf8.encode(private_evidence_version + "\u0000" + name + "\u0000" + cid),
  )
}

///|
/// Encode the checked extent of the physical nonce, ciphertext and tag.
pub fn encode_private_evidence_envelope(
  encrypted : Bytes,
  extent~ : PrivateEvidenceExtent = EvidenceLeaf,
) -> Bytes? {
  let size = encrypted.length()
  guard size > 28 && size <= extent.limit() + 28 else { return None }
  let nonce = @admitted.encode_canonical_base64(encrypted[0:12])
  let tag = @admitted.encode_canonical_base64(encrypted[size - 16:])
  let ciphertext = @admitted.encode_canonical_base64(encrypted[12:size - 16])
  Some(@utf8.encode(private_evidence_envelope_text(nonce, tag, ciphertext)))
}

///|
const PRIVATE_EVIDENCE_ENVELOPE_FIELDS : Int32 = 4

///|
fn private_evidence_envelope_structure(envelope : Bytes) -> Bool {
  let shape = @source.observe_json_wire_structure(envelope, 1)
  !shape.depth_exceeded &&
  shape.objects == 1 &&
  shape.arrays == 0 &&
  shape.atoms == 0 &&
  shape.fields == PRIVATE_EVIDENCE_ENVELOPE_FIELDS &&
  shape.quoted_tokens == 2 * PRIVATE_EVIDENCE_ENVELOPE_FIELDS &&
  shape.node_upper == 1 + PRIVATE_EVIDENCE_ENVELOPE_FIELDS
}

///|
/// The wire preflight admits one object with four scalar values before the
/// existing JSON parser can allocate a tree. Both the emitted envelope and
/// the original Store readback use this same constructor geometry.
pub fn private_evidence_envelope_json_construction() -> @shape.CollectionConstructionExtent {
  let fields = PRIVATE_EVIDENCE_ENVELOPE_FIELDS.to_int64()
  let values = fields + 1L
  @shape.collection_construction_extent({
    records: 4L * values + 2L * fields + 16L,
    record_references: 6L * values + 2L * fields + 32L,
    record_words: 4L * values + fields + 16L,
    reference_arrays: 0L,
    reference_items: 0L,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 1L,
    map_entries: fields,
  }).unwrap()
}

///|
/// Decode the existing private envelope as nonce, ciphertext, then tag.
/// The physical implementation must still authenticate it before any use.
pub fn decode_private_evidence_envelope(
  envelope : Bytes,
  extent~ : PrivateEvidenceExtent = EvidenceLeaf,
) -> Bytes? {
  let limit = extent.limit()
  let max_wire = private_evidence_envelope_fixed + 4 * ((limit + 2) / 3)
  guard envelope.length() <= max_wire &&
    private_evidence_envelope_structure(envelope) else {
    return None
  }
  let wire = @utf8.decode(envelope) catch { _ => return None }
  let value = @moonjson.parse(wire) catch { _ => return None }
  guard value is Object(fields) &&
    fields.length() == PRIVATE_EVIDENCE_ENVELOPE_FIELDS &&
    fields.get("version") is Some(String(version)) &&
    version == private_evidence_version &&
    fields.get("nonce") is Some(String(nonce)) &&
    fields.get("tag") is Some(String(tag)) &&
    fields.get("ciphertext") is Some(String(ciphertext)) else {
    return None
  }
  guard @admitted.decode_canonical_base64(nonce[:], 12) is Some(nonce_bytes) &&
    nonce_bytes.length() == 12 &&
    @admitted.decode_canonical_base64(tag[:], 16) is Some(tag_bytes) &&
    tag_bytes.length() == 16 &&
    @admitted.decode_canonical_base64(ciphertext[:], limit)
    is Some(cipher_bytes) &&
    cipher_bytes.length() > 0 else {
    return None
  }
  Some(nonce_bytes + cipher_bytes + tag_bytes)
}
