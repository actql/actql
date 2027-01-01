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
    envelope_bytes <= maximum.to_int64() else {
    return None
  }
  let wire = envelope_bytes.to_int()
  // A Base64 payload decodes to no more than its observed wire. The
  // individual record still has the original plaintext ceiling.
  Some(private_evidence_layout(wire.min(extent.limit()), wire))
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
  Some(private_evidence_layout(plaintext_bytes, envelope_bytes))
}

///|
fn private_evidence_layout(
  plaintext_bytes : Int32,
  envelope_bytes : Int32,
) -> PrivateEvidenceCustodyConstruction {
  let p = plaintext_bytes.to_int64()
  let e = envelope_bytes.to_int64()
  let json = @publication.private_evidence_envelope_json_construction()
  {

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
      // failed StringBuilder growth. The codec checks the envelope shape
      // before parsing; the full wire still bounds its string backing.
      owned_utf16_units: 12L * e + 512L,
      // Input UTF8, C AEAD scratch(p+64), status/result(p+29), managed
      // ciphertext(p+28), readback row, plaintext/status, concatenated
      // decrypt input and independent wire comparison overlap. The original
      // encrypted envelope in retained is not counted again as a new owner.
      owned_wire_bytes: 8L * p + 4L * e + 512L,
    },
    envelope_bytes,
  }
}
