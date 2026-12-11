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
}
