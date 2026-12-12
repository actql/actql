///|
test "direct Effect custody and Checkpoint custody use distinct 71 byte headers" {
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  let anchor = client_direct_effect_owner(
    cid("1"),
    cid("2"),
    cid("3"),
    cid("4"),
  ).unwrap()
  let digest = "2af21b1e6af3bd0499c42c87dbf06ce81383ded31162bac7375e6593fb6749e8"
  assert_eq(anchor.companion_cid(), "sha256:" + digest)
  let header = anchor.witness_header()
  assert_eq(header, "direct:" + digest)
  assert_eq(@utf8.encode(header).length(), 71)
  let approval = CheckpointLedgerOwner(anchor.companion_cid())
  assert_eq(@utf8.encode(approval.witness_header()).length(), 71)
  assert_true(
    read_client_effect_ledger_owner(@utf8.encode(header + "\n"))
    is Some(DirectEffectLedgerOwner(_)),
  )
  assert_true(
    read_client_effect_ledger_owner(
      @utf8.encode(approval.witness_header() + "\n"),
    )
    is Some(CheckpointLedgerOwner(_)),
  )
  for
    malformed in [
      header,
      header + "x\n",
      "direct:" + "A".repeat(64) + "\n",
      "direct:" + "0".repeat(63) + "\n",
    ] {
    assert_true(
      read_client_effect_ledger_owner(@utf8.encode(malformed)) is None,
    )
  }
}

///|
test "direct Effect anchor binds the original Run scope Preview and continuation" {
  let originals = ["1", "2", "3", "4"].map(digit => "sha256:" + digit.repeat(64))
  let anchor = client_direct_effect_owner(
    originals[0],
    originals[1],
    originals[2],
    originals[3],
  ).unwrap()
  for index in 0..<originals.length() {
    let other = originals.copy()
    other[index] = "sha256:" + "f".repeat(64)
    let different = client_direct_effect_owner(
      other[0],
      other[1],
      other[2],
      other[3],
    ).unwrap()
    assert_true(different.witness_header() != anchor.witness_header())
    let a = @publication.private_evidence_aad(
      "continuation_record",
      anchor.companion_cid(),
    ).unwrap()
    let b = @publication.private_evidence_aad(
      "continuation_record",
      different.companion_cid(),
    ).unwrap()
    assert_true(a != b)
  }
}
