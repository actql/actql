///|
/// The measured private continuation remains borrowed from the same Store.
/// It carries no Journal commit or physical permission.
struct NativeDirectEffectContinuation {
  _retained_store : Store
  _retained_plain : Bytes
  cid : String
}

///|
pub fn NativeDirectEffectContinuation::cid(self : Self) -> String {
  self.cid
}

///|
pub fn Store::prepare_direct_effect_continuation(
  self : Self,
  wire : String,
  fund : (PrivateEvidenceCustodyConstruction) -> Result[
    Unit,
    NativePublicationStoreIssue,
  ],
) -> Result[NativeDirectEffectContinuation, NativePublicationStoreIssue] {
  guard self.private_evidence_custody_construction(wire) is Some(layout) else {
    return Err(InvalidConfiguration)
  }
  fund(layout).map(_ => {
    let plain = @utf8.encode(wire)
    {
      _retained_store: self,
      _retained_plain: plain,
      cid: "sha256:" + @sha.hex(plain),
    }
  })
}

///|
/// Construction DATA for the existing encrypted custody, not a reservation,
/// disk quota, cryptographic key, physical acknowledgement or execution grant.
/// Original wire/Run/Store/Library owners remain borrowed and separately backed.
pub(all) struct PrivateEvidenceCustodyConstruction {
  retained : @execution.PreparationRepresentationUnits
  workspace : @execution.PreparationRepresentationUnits
  envelope_bytes : Int32
}

///|
// Scalar admission scans the original String without constructing UTF8 first.
#warnings("-unused_value")
fn private_evidence_custody_wire_construction(
  wire : String,
  extent : @publication.PrivateEvidenceExtent,
) -> Result[PrivateEvidenceCustodyConstruction, NativePublicationStoreIssue] {
  let bytes = match @scalar.admit_utf8_length(wire, extent.limit()) {
    Ok(bytes) => bytes
    Err(LimitExceeded) => return Err(Database(@sqlite.CapacityExceeded))
    Err(_) => return Err(InvalidConfiguration)
  }
  guard private_evidence_custody_construction(bytes, extent) is Some(layout) else {
    return Err(InvalidConfiguration)
  }
  Ok(layout)
}

///|
// An observed envelope can exceed the plaintext extent. The locator or row
// bound still applies before a reader is acquired. Quote readback against
// the same admitted plaintext extent used on the save path.
#warnings("-unused_value")
fn private_evidence_envelope_construction(
  envelope_bytes : Int64,
  extent : @publication.PrivateEvidenceExtent,
) -> PrivateEvidenceCustodyConstruction? {
  guard envelope_bytes >= 1L &&
    @publication.private_evidence_record_bytes(extent.limit(), extent~)
    is Some(maximum) &&
    envelope_bytes <= maximum.to_int64() &&
    private_evidence_custody_construction(
      envelope_bytes.to_int().min(extent.limit()),
      extent,
    )
    is Some(layout) else {
    return None
  }
  Some({ ..layout, envelope_bytes: envelope_bytes.to_int(), })
}

///|
// The existing parser still admits/refuses the SAME JSON and Base64 envelope.
// Charge a single dominating mixed-container family instead of simultaneously
// assuming one growing Array AND one growing Map AND one entry per input byte.
// With V values, K fields, N Array items, A Arrays, M Maps and P nonempty
// containers, V=1+K+N and syntax needs >=2V+A+M+3K-P-1 bytes.
// Since P<=A+K, S=bytes+1 >=2V+M+2K. The shared collection expansion is
// H=4V+6K+3A+7M, R=6V+13K+13A+3N+18M, W=4V+14K+2A+21M.
// A+M<=V therefore gives H<=11S/3, R<=11S, W<=25S/3, without
// treating every two bytes as another independent Map. The pinned parser
// leaves at most1024 open containers; their missing closing bytes and six
// final token/key frontier bytes dominate malformed prefixes too. Fixed
// controls remain separate. Expand the SAME Map/collection recipe below;
// this changes neither the tariff nor syntax/Store/read admission limits.
fn private_evidence_json_construction_extent(
  bytes : Int64,
) -> @shape.CollectionConstructionExtent? {
  if bytes < 1L || bytes > 2147483647L {
    return None
  }
  let units = (bytes + Int64::min(bytes, 1024L) + 8L) / 3L
  @shape.collection_construction_extent({
    records: 4L * units + 16L,
    record_references: 15L * units + 32L,
    record_words: 4L * units + 16L,
    reference_arrays: 0L,
    reference_items: 0L,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: units,
    map_entries: 0L,
  })
}

///|
#warnings("-unused_value")
fn private_evidence_custody_construction(
  plaintext_bytes : Int32,
  extent : @publication.PrivateEvidenceExtent,
) -> PrivateEvidenceCustodyConstruction? {
  guard @publication.private_evidence_record_bytes(plaintext_bytes, extent~)
    is Some(envelope_bytes) else {
    return None
  }
  let p = plaintext_bytes.to_int64()
  let e = envelope_bytes.to_int64()
  guard private_evidence_json_construction_extent(e) is Some(json) else {
    return None
  }
  Some({
    retained: {
      // PrivateEffectEvidenceCustody(16 fields), its two-reference typed
      // wrapper, Result/Some and returned child-vector slot. The terminal
      // record and capacity key are ASCII and bounded by their closed spellings
      // plus the original 71-character holding/evidence identities.
      record_headers: 8L,
      reference_slots: 22L,
      scalar_words: 8L,
      owned_utf16_units: 512L,
      owned_wire_bytes: e + 32L + 256L,
    },
    workspace: {
      record_headers: json.record_headers + 32L,
      reference_slots: json.reference_slots + 48L,
      scalar_words: json.scalar_words + 32L,
      // Native Base64 is a UTF16 buffer reinterpreted as a String. Its
      // three outputs overlap the concatenation frontiers. Readback adds
      // decoded envelope/JSON Strings, Base64 canonical comparisons and
      // failed parser/StringBuilder growth. Whole encoded text bounds all
      // disjoint leaf spellings, including malformed readback.
      owned_utf16_units: 12L * e + 512L,
      // Input UTF8, C AEAD scratch(p+64), status/result(p+29), managed
      // ciphertext(p+28), readback row, plaintext/status, concatenated
      // decrypt input and independent wire comparison overlap. The original
      // encrypted envelope in retained is not counted again as a new owner.
      owned_wire_bytes: 8L * p + 4L * e + 512L,
    },
    envelope_bytes,
  })
}
