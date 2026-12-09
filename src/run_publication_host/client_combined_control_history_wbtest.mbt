///|
test "combined control history authorizes and reads only the original receipt slot" {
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
  let run_ref = "{\"namespaceId\":\"scope\",\"authorityScopeCid\":\"" +
    scope +
    "\",\"runDefinitionCid\":\"" +
    definition_cid +
    "\"}"
  let command = @publication.seal_run_evidence_value(
    "control_command",
    "{\"version\":\"actql-control-command/0.1\",\"operation\":\"resume\",\"operation_id\":\"entry\"," +
    "\"run_ref\":" +
    run_ref +
    ",\"expected_control_revision\":7,\"interval\":{\"until\":\"terminal\",\"guards\":null}}",
    4096,
    64,
    8,
  ).unwrap()
  let park = "{\"run_ref\":" +
    run_ref +
    ",\"kind\":\"entry\",\"revision\":7,\"logical_map_cid\":\"" +
    cid("8") +
    "\",\"paused_at\":\"2026-10-11T00:05:00.000Z\",\"expires_at\":\"2026-10-11T00:10:00.000Z\"," +
    "\"ttl_policy\":\"original_debug_entry_deadline\"}"
  let receipt = @publication.issue_local_debug_resume_receipt(
    definition, command, park, 8, "2026-10-11T00:06:00.000Z", 4096, 64, 8,
  ).unwrap()
  let ref_value = @canonical.object_field(
    @publication.run_evidence_value_data(receipt),
    "operation_ref",
  ).unwrap()
  let ref_wire = @canonical.stringify_value(ref_value, 4096, 64, 8)
  let out = @encode.writer(combined_control_receipt_limit(), 64, 8)
  @encode.begin_ordered_object(out)
  @encode.ordered_key(out, "command")
  @encode.string_value(out, @publication.run_evidence_value_json(command))
  @encode.ordered_key(out, "receipt")
  @encode.string_value(out, @publication.run_evidence_value_json(receipt))
  @encode.end_object(out)
  let body = @utf8.encode(@encode.finish(out))
  let row : ClientJournalPhysicalRow = {
    key: definition_cid + "/7",
    revision: 0L,
    body,
  }
  let retained = Ref(Some(row))
  let account = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"control-read","entries":[{"entry_id":"run-read","outcome":"allow","principal":{"any_of":["owner"]},"connection":{"any_of":["local"]},"resource":{"any_of":["run"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    ),
  ).unwrap()
  let principal = Ref("owner")
  let online = Ref(true)
  let revoke_during_read = Ref(false)
  let reads = Ref(0)
  let funding = Ref(0)
  fn read(target : ClientJournalPhysicalBodyTarget) {
    reads.val += 1
    if revoke_during_read.val {
      online.val = false
    }
    if target.key.namespace_name == "client_debug_control_receipts" &&
      target.key.key == row.key &&
      target.max_body_bytes >= body.length().to_int64() {
      Ok(retained.val)
    } else if target.key.namespace_name == "client_debug_control_receipts" &&
      target.key.key == definition_cid + "/6" {
      Ok(None)
    } else {
      Err("foreign point")
    }
  }
  fn lookup(operation) {
    read_client_combined_control_history(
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
      read,
      bytes => {
        funding.val += bytes
        Ok(())
      },
      65536,
      1000,
      32,
    )
  }
  principal.val = "different"
  assert_true(lookup(ref_wire) is Err(@publication.ControlHistoryReadDenied))
  assert_eq(reads.val, 0)
  assert_eq(funding.val, 0)
  principal.val = "owner"
  let expected = @publication.project_control_operation_lookup(
    ref_value,
    @publication.ControlOperationReceiptRetained(receipt),
    65536,
    1000,
    32,
  ).unwrap()
  assert_eq(lookup(ref_wire).unwrap(), expected)
  assert_eq(reads.val, 1)
  assert_eq(funding.val, body.length())
  assert_true(
    lookup(ref_wire.replace(old=scope, new=cid("f")))
    is Err(@publication.ControlHistoryOriginalIssue(ForeignControlHistoryRun)),
  )
  assert_eq(reads.val, 1)
  assert_true(
    lookup(ref_wire.replace(old="\"entry\"", new="\"different\""))
    .unwrap()
    .contains("control_operation_unobserved"),
  )
  assert_eq(reads.val, 2)
  retained.val = Some({ ..row, revision: 1L, })
  assert_true(
    lookup(ref_wire)
    is Err(
      @publication.ControlHistoryOriginalIssue(CorruptCombinedControlHistory),
    ),
  )
  retained.val = None
  assert_true(
    lookup(ref_wire).unwrap().contains("control_operation_unobserved"),
  )
  assert_eq(reads.val, 4)
  online.val = false
  assert_true(lookup(ref_wire) is Err(@publication.ControlHistoryReadDenied))
  assert_eq(reads.val, 4)
  online.val = true
  retained.val = Some(row)
  revoke_during_read.val = true
  assert_true(lookup(ref_wire) is Err(@publication.ControlHistoryReadDenied))
  assert_eq(reads.val, 5)
  revoke_during_read.val = false
  online.val = true
  let stale = ref_wire.replace(
    old="\"accepted_from_revision\":7",
    new="\"accepted_from_revision\":6",
  )
  let before_stale = funding.val
  assert_true(lookup(stale).unwrap().contains("control_operation_unobserved"))
  assert_eq(reads.val, 6)
  assert_eq(funding.val, before_stale)
  assert_eq(lookup(ref_wire).unwrap(), expected)
}
