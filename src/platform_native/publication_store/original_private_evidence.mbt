///|
/// The Store selects the existing protocol role and extent. Signature only
/// lends its AES-GCM operation after this record admission.
fn seal_original_private_evidence(
  crypto : @signature.Library,
  key : Bytes,
  aad : Bytes,
  plaintext : Bytes,
  extent : @publication.PrivateEvidenceExtent,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard @publication.private_evidence_record_bytes(plaintext.length(), extent~)
    is Some(_) else {
    return Err(PrivateEvidence(InvalidInput))
  }
  crypto
  .original_private_evidence_cipher(key, aad, plaintext, extent.limit(), true)
  .map_err(issue => PrivateEvidence(issue))
  .bind(encrypted => {
    match @publication.encode_private_evidence_envelope(encrypted, extent~) {
      Some(envelope) => Ok(envelope)
      None => Err(PrivateEvidence(CipherRejected))
    }
  })
}

///|
fn open_original_private_evidence(
  crypto : @signature.Library,
  key : Bytes,
  aad : Bytes,
  envelope : Bytes,
  extent : @publication.PrivateEvidenceExtent,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard @publication.decode_private_evidence_envelope(envelope, extent~)
    is Some(encrypted) else {
    return Err(PrivateEvidence(InvalidInput))
  }
  crypto
  .original_private_evidence_cipher(key, aad, encrypted, extent.limit(), false)
  .map_err(issue => PrivateEvidence(issue))
}
