///|
test "private ciphertext construction follows exact AEAD envelope geometry without funding a quota" {
  // Independent fixed ASCII envelope (version, nonce16, tag24, empty cipher)
  // is128 bytes. RFC4648 groups three plaintext bytes into four cipher chars.
  for
    (plain, expected) in [
      (1, 132),
      (2, 132),
      (3, 132),
      (4, 136),
      (1048576, 1398232),
    ] {
    let quote = private_evidence_custody_construction(
      plain,
      @publication.EvidenceLeaf,
    ).unwrap()
    assert_eq(quote.envelope_bytes, expected)
    assert_true(quote.retained.owned_wire_bytes >= expected.to_int64() + 32L)
    assert_true(quote.workspace.owned_wire_bytes >= plain.to_int64())
  }
  assert_true(
    private_evidence_custody_construction(0, @publication.EvidenceLeaf) is None,
  )
  assert_true(
    private_evidence_custody_construction(-1, @publication.EvidenceLeaf) is None,
  )
  assert_true(
    private_evidence_custody_construction(1048577, @publication.EvidenceLeaf)
    is None,
  )
  assert_eq(
    private_evidence_custody_wire_construction("日", @publication.EvidenceLeaf).unwrap().envelope_bytes,
    132,
  )
  assert_eq(
    private_evidence_custody_wire_construction(
      "日日",
      @publication.EvidenceLeaf,
    ).unwrap().envelope_bytes,
    136,
  )
}

///|
test "observed ciphertext above the plaintext limit uses the existing envelope law" {
  // Independent existing AES-GCM/Base64 boundary: 128 + 4*ceil(1MiB/3).
  let largest = private_evidence_envelope_construction(
    1398232L,
    @publication.EvidenceLeaf,
  ).unwrap()
  assert_eq(largest.envelope_bytes, 1398232)
  assert_true(largest.workspace.owned_wire_bytes >= 1398232L)
  assert_true(
    private_evidence_envelope_construction(1048577L, @publication.EvidenceLeaf)
    is Some(_),
  )
  assert_true(
    private_evidence_envelope_construction(1398233L, @publication.EvidenceLeaf)
    is None,
  )
  assert_true(
    private_evidence_envelope_construction(0L, @publication.EvidenceLeaf)
    is None,
  )
  assert_true(
    private_evidence_envelope_construction(-1L, @publication.EvidenceLeaf)
    is None,
  )
  // This read quote does not change the original plaintext admission limit.
  assert_true(
    private_evidence_custody_construction(1048577, @publication.EvidenceLeaf)
    is None,
  )
}

///|
#cfg(any(target="native", target="js"))
test "private capture funding counts fixed JSON nodes and actual large envelope bytes" {
  let plain = 3_397_032
  let extent = @publication.StoreRecord(16_777_216)
  let authored = private_evidence_custody_construction(plain, extent).unwrap()
  assert_eq(authored.envelope_bytes, 4_529_504)
  let fragments = effect_capture_parts_construction(
    authored,
    authored.envelope_bytes,
  )
  let workspace = @execution.preparation_representation_cost(
    fragments.workspace,
  ).unwrap()
  assert_eq(workspace, 167_596_672L)
  assert_true(workspace > fragments.envelope_bytes.to_int64())
  let observed = private_evidence_envelope_construction(
    authored.envelope_bytes.to_int64(),
    extent,
  ).unwrap()
  assert_eq(observed.envelope_bytes, authored.envelope_bytes)
  assert_eq(
    observed.retained.owned_wire_bytes,
    authored.retained.owned_wire_bytes,
  )
  assert_eq(
    observed.workspace.owned_wire_bytes - authored.workspace.owned_wire_bytes,
    8L * (authored.envelope_bytes - plain).to_int64(),
  )
  assert_eq(
    observed.workspace.record_headers,
    authored.workspace.record_headers,
  )
  assert_eq(
    observed.workspace.reference_slots,
    authored.workspace.reference_slots,
  )
  assert_eq(observed.workspace.scalar_words, authored.workspace.scalar_words)
}
