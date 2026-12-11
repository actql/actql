///|
test "combined control history observes only the authorized Saved Run" {
  let cid = (digit : String) => "sha256:" + digit.repeat(64)
  let definition = @publication.seal_publication_contract(
    "run_definition",
    "{\"version\":\"actql-run-definition/0.1\",\"scope_id\":\"scope\",\"run_id\":\"original\"," +
    "\"compiled_plan_cid\":\"" +
    cid("2") +
    "\",\"invocation_template_cid\":\"" +
    cid("1") +
    "\",\"authorization_context_cid\":\"" +
    cid("3") +
    "\",\"input_artifact_set_cid\":\"" +
    cid("5") +
    "\",\"created_at\":\"2026-10-11T00:00:00.000Z\",\"valid_until\":\"2026-10-12T00:00:00.000Z\"}",
    4096,
    64,
    8,
  ).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  let scope = cid("a")
  let ref_wire = "{\"accepted_from_revision\":7,\"command_cid\":\"" +
    cid("8") +
    "\",\"operation_id\":\"entry\",\"run_ref\":{\"authorityScopeCid\":\"" +
    scope +
    "\",\"namespaceId\":\"scope\",\"runDefinitionCid\":\"" +
    definition_cid +
    "\"}}"
  let account = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"control-read","entries":[{"entry_id":"run-read","outcome":"allow","principal":{"any_of":["owner"]},"connection":{"any_of":["local"]},"resource":{"any_of":["run"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    ),
  ).unwrap()
  let principal = Ref("owner")
  let online = Ref(true)
  let reads : Array[(String, String, Int64)] = []
  let stored : Ref[ClientJournalPhysicalRow?] = Ref(None)
  fn lookup(operation) {
    read_client_combined_control_history(
      cid("d"),
      definition,
      scope,
      operation,
      () => {
        online.val &&
        @authorization.evaluate_account(account, {
          principal: principal.val,
          connection: "local",
          resource: "run",
          operation: "read",
        })
        is @authorization.Allow(_)
      },
      (namespace_name, key, limit) => {
        reads.push((namespace_name, key, limit))
        Ok(stored.val)
      },
      (bytes, nodes, depth) => bytes <= 4096 && nodes == 64 && depth == 8,
      65536,
      1000,
      32,
    )
  }
  principal.val = "different"
  assert_true(lookup(ref_wire) is Err(@publication.ControlHistoryReadDenied))
  principal.val = "owner"
  assert_true(
    lookup(ref_wire).unwrap().contains("control_operation_unobserved"),
  )
  for
    (original, foreign) in [
      ("scope", "different"),
      (scope, cid("f")),
      (definition_cid, cid("7")),
    ] {
    assert_true(
      lookup(ref_wire.replace(old=original, new=foreign))
      is Err(@publication.ControlHistoryOriginalIssue(ForeignControlHistoryRun)),
    )
  }
  online.val = false
  assert_true(lookup(ref_wire) is Err(@publication.ControlHistoryReadDenied))
  assert_eq(reads, [("client_run_control_receipts", cid("d") + "/7", 4096L)])
  online.val = true
  let run_ref = "{\"authorityScopeCid\":\"" +
    scope +
    "\",\"namespaceId\":\"scope\",\"runDefinitionCid\":\"" +
    definition_cid +
    "\"}"
  let (bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
  let operation_id = "境".repeat(256)
  let command = @publication.seal_run_evidence_value(
    "control_command",
    "{\"version\":\"actql-control-command/0.1\",\"operation\":\"resume\",\"operation_id\":\"" +
    operation_id +
    "\",\"run_ref\":" +
    run_ref +
    ",\"expected_control_revision\":7,\"interval\":{\"until\":\"terminal\",\"guards\":null}}",
    bytes,
    nodes,
    depth,
  ).unwrap()
  let park : ClientDebugPark = {
    paused_at: "2026-10-11T00:01:00.000Z",
    expires_at: "2026-10-11T00:02:00.000Z",
    step_id: Some(cid("b")),
    logical_map_cid: Some(cid("c")),
    task: None,
  }
  let receipt = @publication.issue_local_debug_resume_receipt(
    definition,
    command,
    park
    .receipt_boundary("scope", scope, definition_cid, 7L, bytes, nodes, depth)
    .unwrap(),
    8,
    "2026-10-11T00:01:30.000Z",
    bytes,
    nodes,
    depth,
  ).unwrap()
  let mutation = client_combined_control_receipt_mutation(
    cid("d"),
    definition,
    scope,
    7,
    receipt,
  ).unwrap()
  let receipt_wire = @publication.run_evidence_value_json(receipt)
  assert_eq(mutation.body, @utf8.encode(receipt_wire))
  assert_true(mutation.expected_revision is None)
  assert_eq(mutation.target.key, cid("d") + "/7")
  stored.val = Some({
    key: mutation.target.key,
    revision: 0L,
    body: mutation.body,
  })
  let operation = ref_wire
    .replace(
      old=cid("8"),
      new=@publication.run_evidence_value_identity(command),
    )
    .replace(
      old="\"operation_id\":\"entry\"",
      new="\"operation_id\":\"" + operation_id + "\"",
    )
  assert_true(
    lookup(operation).unwrap().contains("\"receipt\":" + receipt_wire),
  )
  assert_true(
    lookup(ref_wire).unwrap().contains("control_operation_unobserved"),
  )
  stored.val = stored.val.map(row => { ..row, revision: 1L, })
  assert_true(
    lookup(operation)
    is Err(
      @publication.ControlHistoryOriginalIssue(
        CombinedControlHistoryReceiptCorrupt,
      ),
    ),
  )
}
