///|
/// Borrow the byte identity from this already admitted closed raw envelope.
/// This is metadata only: the Source supplies original authority and retention;
/// the existing Store must persist and verify those exact bytes separately.
pub fn lookup_raw_response_content(
  original : PublicationContract,
) -> (String, Int64)? {
  guard original.name == "native_file_lookup_raw_response" &&
    contract_string(original, "content_cid") is Some(cid) &&
    contract_count(original, "size_bytes") is Some(count) else {
    return None
  }
  Some((cid, count))
}

///|
/// Original admitted raw metadata fields; no new observation or Store ACK.
pub fn lookup_raw_response_attempt(
  original : PublicationContract,
) -> (String, Int64, String)? {
  guard original.name == "native_file_lookup_raw_response" &&
    contract_string(original, "call_slot_cid") is Some(slot) &&
    contract_count(original, "network_attempt") is Some(attempt) &&
    contract_string(original, "captured_at") is Some(at) else {
    return None
  }
  Some((slot, attempt, at))
}

///|
/// The two existing Store purposes authenticate the same admitted attempt.
/// Neither a content digest alone nor an arbitrary publication selects them.
pub fn lookup_raw_response_evidence_aad(
  original : PublicationContract,
) -> (Bytes, Bytes)? {
  guard lookup_raw_response_content(original) is Some(_) else { return None }
  let cid = publication_contract_identity(original)
  guard private_evidence_role_aad("lookup_raw_descriptor", cid)
    is Some(descriptor) &&
    private_evidence_role_aad("lookup_raw_content", cid) is Some(content) else {
    return None
  }
  Some((descriptor, content))
}
