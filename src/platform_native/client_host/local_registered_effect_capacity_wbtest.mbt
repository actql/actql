///|
#cfg(target="native")
test "registered Effect ledger preflight refuses the full plan without entering its original Write" {
  let database = epoch_test_database("registered-effect-ledger-preflight")
  defer database.close_checked().unwrap()
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let run = journal.retained(request).unwrap().unwrap()
  let cid = @publication.publication_contract_identity(run.definition)
  let invocation = @publication.seal_publication_contract(
    "run_invocation",
    "{\"invocation_template_cid\":\"" +
    cid +
    "\",\"observation_set_cid\":\"" +
    cid +
    "\",\"version\":\"actql-run-invocation/0.1\"}",
    4096,
    64,
    8,
  ).unwrap()
  let manifest = @publication.seal_publication_contract(
    "result_manifest",
    "{\"invocation_cid\":\"" +
    @publication.publication_contract_identity(invocation) +
    "\",\"run_definition_cid\":\"" +
    cid +
    "\",\"results\":{},\"version\":\"actql-result-manifest/0.1\"}",
    4096,
    64,
    8,
  ).unwrap()
  let rows = Array::makei(201, index => {
    let (_, key, basis) = effect_row_test_binding(
      request,
      row=index.to_string(),
    )
    @host.ClientRegisteredEffectLedgerRow::{
      original_membership_cid: basis.original_membership_cid,
      dispatch_key_cid: key.cid,
      canonical_request_cid: basis.canonical_request_cid,
    }
  })
  let key = @host.client_request_scope_cid(request)
  let run_before = database.read("client_runs", key).unwrap()
  let ledger_before = database.read("client_effect_custody", key).unwrap()
  let operations = standalone_journal_access(database)
  let quotes : Array[Int64] = []
  let check = (count : Int32) => {
    database.transaction_step(@sqlite.BeginDeferred).unwrap()
    defer database.transaction_step(@sqlite.Rollback).unwrap()
    journal.check_registered_effect_ledger_extent(
      claim,
      1001L,
      manifest,
      ["WriteOne"],
      rows[:count].iter(),
      operations,
      (_, execution, _) => {
        quotes.push(execution)
        Ok(())
      },
    )
  }
  assert_true(check(201) is Err(CapacityExceeded))
  assert_eq(quotes.length(), 0)
  assert_true(check(1) is Ok(_))
  assert_true(!quotes.is_empty())
  let successor = database.read("client_runs", key).unwrap()
  assert_eq(successor.body, run_before.body)
  assert_eq(successor.revision, run_before.revision)
  let witness = database.read("client_effect_custody", key).unwrap()
  assert_eq(witness.body, ledger_before.body)
  assert_eq(witness.revision, ledger_before.revision)
}
