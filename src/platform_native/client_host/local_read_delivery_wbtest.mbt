///|
#cfg(target="native")
test "Native read request gate binds original Run current selection and finite stdout ceiling before admission" {
  let (host, binding, original, facts, revision) = read_evidence_fixture(
    "read-request-gate",
  )
  assert_true(
    binding.authorize_read_request(
      original,
      facts.request,
      facts.observed_at,
      max_output_bytes=Some(65536),
    )
    is Ok(_),
  )
  assert_true(
    binding.authorize_read_request(
      original,
      facts.request,
      facts.observed_at,
      max_output_bytes=Some(65537),
    )
    is Err(SelectionMismatch),
  )
  assert_true(
    binding.authorize_read_request(
      original,
      { ..facts.request, run_definition_cid: "sha256:" + "a".repeat(64), },
      facts.observed_at,
    )
    is Err(Journal(ForeignRun)),
  )
  assert_true(
    binding.authorize_read_request(
      original,
      { ..facts.request, purpose: "unselected-destination", },
      facts.observed_at,
    )
    is Err(SelectionMismatch),
  )
  assert_true(
    binding.authorize_read_request(
      original,
      { ..facts.request, principal_id: "different-principal", },
      facts.observed_at,
    )
    is Err(AuthorizationDenied),
  )
  assert_true(
    binding.authorize_read_request(
      original,
      facts.request,
      "2026-10-12T00:00:00.000Z",
    )
    is Err(PolicyExpired),
  )
  assert_eq(
    host.database.read("client_local_read_custody", "issued").unwrap().body,
    b"0",
  )
  assert_eq(
    host.database.capacity_usage("client_local_read_evidence").unwrap().reserved_bytes,
    0L,
  )
  guard host.run_journal().unwrap().lookup(original, true)
    is Ok(Retained(record)) else {
    fail("original Run lost")
  }
  assert_eq(record.revision, revision)
  host.close().unwrap()
}
