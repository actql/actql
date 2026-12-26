///|
fn publication_test_bytes(
  value : @run_publication.PublicationContract,
) -> Int32 {
  @utf8.encode(@run_publication.publication_contract_json(value)).length()
}

///|
test "occurrence ceilings cover the issued evidence, binding and input CID list" {
  let originals = commit_read_fixture().originals
  let schema = "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"
  let bytes = @utf8.encode(schema).length()
  let bounds = @run_publication.result_publication_contract_byte_bounds(
    [],
    bytes,
    65536,
    4096,
    32,
  )
  assert_eq(bounds.length(), 4)
  for i, position in [9, 10, 11, 13] {
    assert_true(bounds[i] >= publication_test_bytes(originals[position]))
    assert_true(bounds[i] < 65536)
  }
  let cid = ordering_test_cid("0")
  let two = @run_publication.result_publication_contract_byte_bounds(
    [cid, cid],
    bytes,
    65536,
    4096,
    32,
  )
  // Two quoted 71-byte identities and the separating comma.
  assert_eq(two[1] - bounds[1], 147)
  assert_eq(
    @run_publication.result_publication_contract_byte_bounds([], 0, 1, 4096, 32),
    [1, 1, 1, 1],
  )
}

///|
test "ordinary publication funds the full manifest, receipt and both competing terminals" {
  let originals = commit_read_fixture().originals
  let request = originals[5]
  let bounds = @run_publication.ordinary_publication_frontier_byte_bounds(
    request, 1, 65536, 4096, 32,
  )
  assert_eq(bounds.length(), 6)
  assert_eq(bounds[0], publication_test_bytes(originals[7]))
  let manifest = @run_publication.ordinary_publication_manifest_byte_bound(
    request, 65536, 4096, 32,
  )
  // Only actual_row_count grows from one digit to ten.
  assert_eq(manifest - publication_test_bytes(originals[2]), 9)
  let program = ordering_test_cid("8")
  let template = receipt_test_template(program)
  let receipt = @run_publication.ordinary_publication_receipt_byte_bound(
    receipt_test_admission(template, program),
    request,
    originals[1],
    receipt_test_observation(template),
    receipt_test_journal(),
    [],
    [],
    [],
    [],
    [],
    65536,
    4096,
    32,
  )
  assert_true(receipt >= publication_test_bytes(originals[3]))
  assert_true(receipt < 65536)
  let observed = "2026-09-18T00:00:03.000Z"
  let loser = @run_publication.issue_publication_attempt(
    request,
    originals[0],
    "other",
    ordering_test_cid("7"),
    None,
    observed,
    65536,
    4096,
    32,
  ).unwrap()
  let mut total = 0
  for pair in [(loser, false), (originals[6], true)] {
    let (attempt, winner) = pair
    let mut prior = None
    for i, state in ["preparing", "committing", "publication_unknown"] {
      if winner && i == 2 {
        break
      }
      let record = @run_publication.issue_publication_record(
        attempt,
        prior,
        state,
        observed,
        None,
        None,
        [],
        false,
        65536,
        4096,
        32,
      ).unwrap()
      if !winner {
        let size = publication_test_bytes(record)
        assert_true(size <= bounds[i + 1])
        total += size
      }
      prior = Some(record)
    }
    let terminal = @run_publication.issue_publication_record(
      attempt,
      prior,
      if winner {
        "succeeded"
      } else {
        "cancelled"
      },
      observed,
      if winner {
        Some(originals[7])
      } else {
        None
      },
      None,
      [],
      !winner,
      65536,
      4096,
      32,
    ).unwrap()
    let size = publication_test_bytes(terminal)
    assert_true(size <= bounds[if winner { 5 } else { 4 }])
    total += size
  }
  assert_eq(bounds[4], bounds[5])
  assert_true(
    total <= bounds[1] + bounds[2] + bounds[3] + bounds[4] + bounds[5],
  )
}

///|
test "a different inventory has no projection and exhausted measurement keeps the wire ceiling" {
  let originals = commit_read_fixture().originals
  let request = originals[5]
  for count in [0, 2] {
    assert_eq(
      @run_publication.ordinary_publication_frontier_byte_bounds(
        request, count, 65536, 4096, 32,
      ),
      [],
    )
  }
  assert_eq(
    @run_publication.ordinary_publication_frontier_byte_bounds(
      originals[6],
      1,
      65536,
      4096,
      32,
    ),
    [],
  )
  assert_eq(
    @run_publication.ordinary_publication_frontier_byte_bounds(
      request, 1, 1, 4096, 32,
    ),
    [1, 1, 1, 1, 1, 1],
  )
  assert_eq(
    @run_publication.ordinary_publication_manifest_byte_bound(
      request, 1, 4096, 32,
    ),
    1,
  )
}
