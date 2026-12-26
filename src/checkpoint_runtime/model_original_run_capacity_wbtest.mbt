///|
test "Model admission funds the exact five original Run wires before encoding" {
  // Independent SHA-256 over the canonical definition body with run_id
  // changed to 日本語 followed by one backslash. It is escaped twice in
  // the outer envelope. Node measured 3619 UTF-8 bytes for that envelope.
  let original_cid = "sha256:c73f7bb651f7d489c0125dc8e6305beed9600a516a40e5437afdf6a85004b0a7"
  let changed_cid = "sha256:a4bd2a2f5e16e2213a03d517016f321b1c79893b4d6046517d40e3fd3e528175"
  let expected = model_fixture_wire("original_run")
    .replace(old=original_cid, new=changed_cid)
    .replace(old="run-model", new="日本語" + "\\".repeat(4))
  let (admission, definition) = read_model_original_run(expected)
  let scope = model_changed(
    model_evidence_of("model_invocation_scope"),
    "run_definition_cid",
    Some(Json::string(changed_cid)),
  ).unwrap()
  let bound = @publication.bind_model_invocation_scope(
    admission,
    definition,
    scope,
    model_evidence_of("model_provider_binding"),
    model_evidence_of("model_input_artifact"),
    [model_evidence_of("slot0"), model_evidence_of("slot1")],
    model_boundary_fixture(),
  ).unwrap()
  let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
    bound,
  )
  assert_eq(run_id, "日本語\\")
  assert_eq(definition_cid, changed_cid)
  let exact = 3619
  assert_eq(@utf8.encode(expected).length(), exact)
  let requests = []
  let write = (limit, available) => {
    @publication.bound_model_scope_original_wire(bound, limit, (bytes, _, _) => {
      requests.push(bytes)
      bytes <= available
    })
  }
  assert_eq(write(exact, exact).unwrap(), expected)
  assert_eq(requests, [673, 657, exact])
  requests.clear()
  assert_true(write(exact - 1, exact) is Err(RunEvidenceEncoding))
  assert_eq(requests, [673, 657])
  requests.clear()
  assert_true(write(exact, exact - 1) is Err(RunEvidenceEncoding))
  assert_eq(requests, [673, 657, exact])
  requests.clear()
  assert_eq(write(exact, exact).unwrap(), expected)
  assert_eq(requests, [673, 657, exact])
}
