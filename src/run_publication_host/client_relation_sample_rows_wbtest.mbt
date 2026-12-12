///|
test "Combined Relation Sample rows retain the legacy geometry and receipt on retirement" {
  let cid = "sha256:" + "a".repeat(64)
  let start : ClientRelationSampleStart = {
    run_definition_cid: cid,
    authority_scope_cid: cid,
    submitted_intent_cid: cid,
    control_admission_cid: cid,
    resolved_profile_cid: cid,
    namespace_id: "local",
    start_revision: 5,
  }
  let body = encode_client_relation_sample_start(start).unwrap()
  assert_eq(body.length(), 368)
  assert_true(decode_client_relation_sample_start(body) == Some(start))
  assert_true(decode_client_relation_sample_start(body[:367]) is None)
  let candidate : ClientRelationSampleAdoption = {
    run_definition_cid: cid,
    sample_ref_cid: cid,
    source_generation_cid: cid,
    original_capture_cid: cid,
    emission_provenance_cid: cid,
    output_port_id: cid,
    expires_at: 1797040065000L,
    journal_receipt_ordinal: 258L,
    run_receipt_ordinal: 1L,
  }
  let receipt = Bytes::make(520, b'R')
  let payload : ClientRelationSamplePayload = {
    source_generation: Bytes::make(800, b'G'),
    capture: Bytes::make(700, b'C'),
    emission: Bytes::make(790, b'E'),
    reference: Bytes::make(600, b'F'),
    relation: Bytes::make(592, b'D'),
  }
  let adopted = encode_client_relation_sample_adoption(
    candidate,
    receipt,
    Some(payload),
  ).unwrap()
  assert_eq(adopted.length(), 4480)
  let prefix = CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES
  let header = decode_client_relation_sample_adoption_header(
    adopted[:prefix],
    adopted.length().to_int64(),
  ).unwrap()
  assert_true(header.adoption == candidate)
  assert_eq(header.receipt_bytes, 520)
  assert_eq(header.payload_bytes, [800, 700, 790, 600, 592])
  assert_true(
    decode_client_relation_sample_adoption_header(adopted[:prefix], 4479L)
    is None,
  )
  let retained = retire_client_relation_sample_adoption(
    adopted[:prefix + 520],
    adopted.length().to_int64(),
  ).unwrap()
  assert_eq(retained.length(), 998)
  assert_eq(retained[prefix:].to_owned(), receipt)
  let archived = decode_client_relation_sample_adoption_header(
    retained[:prefix],
    retained.length().to_int64(),
  ).unwrap()
  assert_true(archived.adoption == candidate)
  assert_eq(archived.payload_bytes, [0, 0, 0, 0, 0])
  assert_true(retire_client_relation_sample_adoption(retained, 998L) is None)
}
