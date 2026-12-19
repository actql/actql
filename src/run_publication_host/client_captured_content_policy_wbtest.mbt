///|
test "installed captured Content uses the existing storage policy identities" {
  let (availability, issuer) = local_captured_content_storage_policy(
    "sha256:" + "1".repeat(64),
    "sha256:" + "2".repeat(64),
    "sha256:" + "3".repeat(64),
    "2026-12-19T12:00:00.000Z",
  )
  assert_eq(
    availability, "sha256:b844755eb8c6b4f36781e6de8f8e21ee9bdffde36300d5f842573b03ce18df16",
  )
  assert_eq(
    issuer, "sha256:5211a991e17acc2b845efae87529d8486a5973c61c09c85ed318ede0986a8f48",
  )
}

///|
test "typed installed Content retains the exact keyed read subject" {
  let (lookup, cleanup, _) = keyed_work_original_fixture(
    keyed_work_rows(1),
    1,
    1000000,
  )
  defer cleanup() |> ignore
  let request = keyed_work_request(lookup, 0)
  let keyed = client_keyed_lookup_acquisition(lookup)
  let original = lookup.left.composed.unwrap()
  let scope = "sha256:" + "1".repeat(64)
  let subject = "sha256:" + "2".repeat(64)
  let store = "sha256:" + "3".repeat(64)
  let binding = local_keyed_captured_content_binding(
    original.definition,
    keyed,
    "content-fixture",
    store,
    scope,
    subject,
  ).unwrap()
  let limits : @values.ReferenceLimits = {
    max_bytes: 65536,
    max_nodes: 4096,
    max_depth: 32,
    max_text_units: 65536,
  }
  let digest = "sha256:" + "4".repeat(64)
  assert_true(
    prepare_client_run_captured_content_with_binding(
      original.compiled,
      original.definition,
      keyed,
      request,
      binding,
      "text/plain",
      digest,
      9,
      limits,
    )
    is Err(InvalidBinding("source_request")),
  )
  observe_client_keyed_request_attempt(request, 5L, 0L).unwrap()
  let captured = prepare_client_run_captured_content_with_binding(
    original.compiled,
    original.definition,
    keyed,
    request,
    binding,
    "text/plain",
    digest,
    9,
    limits,
  ).unwrap()
  assert_eq(captured.capture_authority_cid, subject)
  assert_eq(
    client_captured_content_storage(captured),
    (store, scope, digest, 9),
  )
  let wrong_policy = { ..binding, effective_data_policy_cid: scope, }
  assert_true(
    prepare_client_run_captured_content_with_binding(
      original.compiled,
      original.definition,
      keyed,
      request,
      wrong_policy,
      "text/plain",
      digest,
      9,
      limits,
    )
    is Err(InvalidBinding("source_policy")),
  )
}
