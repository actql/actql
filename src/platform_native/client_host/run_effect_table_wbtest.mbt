///|
/// These are signing inputs for the same Native Run as the original receipt
/// tests. The captured table is typed and empty, but has one whole operation.
fn table_receipt_operation() -> @effect.TableOperation {
  let (request, _, _, _) = journal_test_run(
    "checkpoint-request", "checkpoint-run",
  )
  let scope = @host.client_request_scope_cid(request)
  let digest = (digit : String) => "sha256:" + digit.repeat(64)
  let subject = digest("a")
  let catalog = digest("b")
  let artifact = digest("c")
  let schema = digest("d")
  let mapping = digest("e")
  let policy = digest("f")
  let carrier = digest("9")
  let before =
    $|{"action":"create","catalog_identity_cid":"\{catalog}","data_policy_cid":"\{policy}","effect_identity_cid":"\{subject}","expected_table":null,"input_artifact_cid":"\{artifact}","input_carrier":{"cid":"\{carrier}","kind":"relation"},"logical_request_scope_cid":"\{scope}","namespace":["original"]
  let after =
    $|,"schema_cid":"\{schema}","storage_mapping_cid":"\{mapping}","table_name":"orders","version":"actql-table-operation/0.1"}
  let cid = "sha256:" + @sha.hex(@utf8.encode(before + after))
  let wire = before + ",\"request_cid\":\"" + cid + "\"" + after
  @effect.admit_table_operation(wire, 8192, 256, 12).unwrap()
}

///|
fn table_receipt_member(
  request : @host.ClientRequestIdentity,
  operation : @effect.TableOperation,
) -> String {
  let authority = @host.client_request_authority_scope_cid(request)
  let a = "sha256:" + "a".repeat(64)
  let row = "sha256:" + "3".repeat(64)
  let key = "sha256:" + "4".repeat(64)
  let change =
    $|{"after":{"state":"not_applicable"},"before":{"state":"not_applicable"},"intended_changes":{"state":"present","value":\{operation.wire}},"row_idempotency_key":"\{key}","row_preview_cid":"\{row}","target_guard":{"state":"not_applicable"},"target_row_identity":"\{operation.cid}"}
  let footprint =
    $|{"kind":"collection","provider_boundary_cid":"\{operation.catalog_cid}","provider_namespace":"fixture","provider_object_identity_cids":[],"resource_identity_scheme_cid":"\{a}","resource_kind":"Table"}
  let member_wire =
    $|{"approval":"required","authority_scope_cid":"\{authority}","capability_evidence_cid":"\{a}","changes":[\{change}],"count":1,"effect_id":"WriteOne","effect_identity_cid":"\{operation.effect_cid}","effect_kind":"store","effect_member_preview_cid":"\{a}","executed":false,"mapping":"mapping:fixture","max_items":1,"on_item_failure":"halt","preview_strength":"full_diff","required_permissions":["scope:create"],"resolved_mapping_contract_cid":"\{a}","result_artifact_cid":"\{operation.input_artifact_cid}","row_order":["\{row}"],"source_binding_cid":"\{a}","source_table_input":"orders","target":"orders","write_footprint":\{footprint}}
  member_wire
}

///|
fn table_receipt_logical(
  operation : @effect.TableOperation,
  rows : Int32,
) -> String {
  let generation = "sha256:" + "8".repeat(64)
  let physical = "sha256:" + "7".repeat(64)
  let before =
    $|{"catalog_identity_cid":"\{operation.catalog_cid}","effect_identity_cid":"\{operation.effect_cid}","generation_cid":"\{generation}","physical_receipt_cid":"\{physical}"
  let after =
    $|,"request_cid":"\{operation.cid}","row_count":\{rows},"schema_cid":"\{operation.schema_cid}","storage_mapping_cid":"\{operation.mapping_cid}","table_uuid":"dcd92e65-a047-4534-b93e-51c94ab35f13","version":"actql-table-logical-receipt/0.1"}
  let cid = "sha256:" + @sha.hex(@utf8.encode(before + after))
  let receipt = before + ",\"receipt_cid\":\"" + cid + "\"" + after
  "{\"ok\":true,\"result\":" + receipt + "}"
}

///|
test "approved Table input binds one operation and its immutable empty row count" {
  let (request, _, _, _) = journal_test_run(
    "checkpoint-request", "checkpoint-run",
  )
  let op = table_receipt_operation()
  let (preview, _) = receipt_test_preview(table=op)
  let scope = @host.client_request_logical_scope(request)
  @effect.check_table_operation_preview(op, preview, 0, scope).unwrap()
  let logical = table_receipt_logical(op, 0)
  assert_true(
    @effect.project_table_commit_outcome(op, logical, 200, 0L, 8192, 256, 12)
    is Ok(_),
  )
  assert_true(
    @effect.project_table_commit_outcome(op, logical, 200, 1L, 8192, 256, 12)
    is Err(@effect.ForeignRowCount),
  )
}

///|
#cfg(target="native")
fn table_receipt_application(
  request : @host.ClientRequestIdentity,
  preview : @publication.EffectPreviewIdentity,
  operation : @effect.TableOperation,
) -> NativeClientTableApplication {
  @effect.check_table_operation_preview(
    operation,
    preview,
    0,
    @host.client_request_logical_scope(request),
  ).unwrap()
  // The captured relation has a schema and zero rows. The measurement is
  // fixed before any physical evidence is offered to the receipt owner.
  {
    preview,
    member_index: 0,
    operation,
    outcome: (wire, code, limits) => {
      @effect.project_table_commit_outcome(
        operation,
        wire,
        code,
        0L,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ).map_err(issue => @host.Commit(issue))
    },
  }
}

///|
#cfg(target="native")
fn table_receipt_physical() -> @journal.NativeEffectSavedResponse {
  { ..response_test_value(), status_code: 200, }
}

///|
#cfg(target="native")
fn table_receipt_projection(
  operation : @effect.TableOperation,
  response : @journal.NativeEffectSavedResponse,
) -> Result[String, NativeClientRunJournalIssue] {
  if response.body != table_receipt_physical().body {
    return Err(CustodyLost)
  }
  Ok(table_receipt_logical(operation, 0))
}

///|
#cfg(target="native")
async test "Native Table lookup requires current evidence authority before and after the original Catalog read" {
  let operation = table_receipt_operation()
  let (database, journal, dispatch, preview, locator, key, basis) = receipt_test_dispatch(
    "table-lookup-authority",
    table=operation,
  )
  defer database.close_checked().unwrap()
  let request = dispatch.request
  let table = table_receipt_application(request, preview, operation)
  let claims : FixedArray[FixedArray[@host.ClientEffectDispatchClaim]] = [
    [{ locator, key, basis, }],
  ]
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 8192,
    max_nodes: 256,
    max_depth: 12,
  }
  let allowed = Ref(false)
  let lookups = Ref(0)
  let decodes = Ref(0)
  let current = (op : @effect.TableOperation) => {
    allowed.val && op.cid == operation.cid
  }
  let project = (physical : @journal.NativeEffectSavedResponse) => {
    decodes.val += 1
    table_receipt_projection(operation, physical)
  }
  let scope = @host.client_request_scope_cid(request)
  let revision = database.read("client_runs", scope).unwrap().revision
  for
    mode in [
      "denied", "foreign", "unbound", "invalid-limits", "withdrawn", "absent", "wrong-count",
    ] {
    allowed.val = mode != "denied"
    let result = journal.reconcile_table_operation(
      request,
      table,
      if mode == "unbound" {
        []
      } else {
        claims
      },
      if mode == "foreign" {
        "sha256:" + "9".repeat(64)
      } else {
        operation.catalog_cid
      },
      if mode == "invalid-limits" {
        { ..limits, max_depth: 17, }
      } else {
        limits
      },
      current,
      original => {
        lookups.val += 1
        if original.wire != operation.wire {
          return Err(CustodyLost)
        }
        if mode == "withdrawn" {
          allowed.val = false
        }
        if mode == "absent" {
          Ok(None)
        } else {
          Ok(Some(table_receipt_physical()))
        }
      },
      physical => {
        if mode == "wrong-count" {
          Ok(table_receipt_logical(operation, 1))
        } else {
          project(physical)
        }
      },
    )
    match mode {
      "denied" | "withdrawn" => assert_true(result is Err(AuthorizationDenied))
      "invalid-limits" => assert_true(result is Err(CapacityExceeded))
      "absent" => assert_true(result is Ok(None))
      _ => assert_true(result is Err(Checkpoint(InvalidMaterial)))
    }
    if mode == "withdrawn" {
      assert_eq(lookups.val, 1)
    }
    assert_eq(decodes.val, 0)
    assert_eq(database.read("client_runs", scope).unwrap().revision, revision)
    assert_true(
      journal.effect_row_response(dispatch, () => true, 8192) is Ok(None),
    )
  }
  assert_eq(lookups.val, 3)
  assert_false(journal.claim_physical_start(request, true).unwrap())
}

///|
#cfg(target="native")
async test "Native Table lost reply settles one original without another attempt or cold Catalog read" {
  let name = "table-lookup-recovery"
  let operation = table_receipt_operation()
  let (database, journal, dispatch, preview, locator, key, basis) = receipt_test_dispatch(
    name,
    table=operation,
  )
  let unknown = journal.record_effect_row_unknown(dispatch).unwrap()
  assert_true(unknown.state is @effect.Unknown)
  let request = dispatch.request
  let table = table_receipt_application(request, preview, operation)
  let claims : FixedArray[FixedArray[@host.ClientEffectDispatchClaim]] = [
    [{ locator, key, basis, }],
  ]
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 8192,
    max_nodes: 256,
    max_depth: 12,
  }
  let lookup = Ref(0)
  let physical = table_receipt_physical()
  let (receipt, terminal) = journal
    .reconcile_table_operation(
      request,
      table,
      claims,
      operation.catalog_cid,
      limits,
      op => op.cid == operation.cid,
      op => {
        lookup.val += 1
        if op.wire != operation.wire {
          return Err(CustodyLost)
        }
        Ok(Some(physical))
      },
      response => table_receipt_projection(operation, response),
    )
    .unwrap()
    .unwrap()
  assert_eq(lookup.val, 1)
  assert_true(terminal.state is @effect.Applied)
  assert_eq(terminal.attempt_sequence, 1L)
  let identity = @publication.publication_contract_identity(receipt)
  assert_eq(terminal.outcome_receipt_cid, Some(identity))
  let response = journal
    .effect_row_response(dispatch, () => true, 8192)
    .unwrap()
    .unwrap()
  assert_eq(response.body, physical.body)
  assert_eq(response.credential_use_cid, physical.credential_use_cid)
  let scope = @host.client_request_scope_cid(request)
  let revision = database.read("client_runs", scope).unwrap().revision
  database.close_checked().unwrap()
  let reopened = epoch_test_database(name)
  defer reopened.close_checked().unwrap()
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  let (replay, same) = cold
    .reconcile_table_operation(
      request,
      table,
      claims,
      operation.catalog_cid,
      limits,
      _ => true,
      _ => {
        lookup.val += 1
        Err(CustodyLost)
      },
      saved => table_receipt_projection(operation, saved),
    )
    .unwrap()
    .unwrap()
  assert_eq(same.cid, terminal.cid)
  assert_eq(@publication.publication_contract_identity(replay), identity)
  assert_eq(lookup.val, 1)
  guard cold.lookup(request, true) is Ok(Retained(observed)) else {
    fail("the original approved Run disappeared")
  }
  assert_eq(observed.revision, revision)
  let checkpoint = observed.checkpoint.unwrap()
  assert_eq(checkpoint.resolution_cid, Some(dispatch.resolution_cid))
  let attempts = checkpoint.effect_ledger.filter(row => {
    row.state is @effect.Dispatching
  })
  assert_eq(attempts.length(), 1)
  assert_eq(attempts[0].cid, dispatch.dispatching.cid)
  assert_false(cold.claim_physical_start(request, true).unwrap())
}

///|
#cfg(target="native")
async test "Native Table saved malformed or corrupted response never falls back to another Catalog read" {
  let operation = table_receipt_operation()
  for damaged in [false, true] {
    let name = if damaged {
      "table-damaged-response"
    } else {
      "table-malformed-response"
    }
    let (database, journal, dispatch, preview, locator, key, basis) = receipt_test_dispatch(
      name,
      table=operation,
    )
    let request = dispatch.request
    let table = table_receipt_application(request, preview, operation)
    let physical = if damaged {
      table_receipt_physical()
    } else {
      { ..table_receipt_physical(), body: b"malformed", }
    }
    journal.record_effect_row_response(dispatch, physical, 8192).unwrap()
    let scope = @host.client_request_scope_cid(request)
    let body_key = scope + "/" + @sha.hex(physical.body)
    if damaged {
      database
      .compare_exchange(
        "client_effect_response_bytes", body_key, 0L, b"altered",
      )
      .unwrap()
      |> ignore
    }
    let original = database
      .read("client_effect_response_bytes", body_key)
      .unwrap()
    let revision = database.read("client_runs", scope).unwrap().revision
    database.close_checked().unwrap()
    let reopened = epoch_test_database(name)
    defer reopened.close_checked().unwrap()
    let cold = open_native_client_run_journal(reopened, 8).unwrap()
    let lookup = Ref(0)
    let decoded = Ref(0)
    let result = cold.reconcile_table_operation(
      request,
      table,
      [[{ locator, key, basis, }]],
      operation.catalog_cid,
      { max_wire_bytes: 8192, max_nodes: 256, max_depth: 12, },
      _ => true,
      _ => {
        lookup.val += 1
        Ok(Some(table_receipt_physical()))
      },
      response => {
        decoded.val += 1
        table_receipt_projection(operation, response)
      },
    )
    assert_true(result is Err(CustodyLost))
    assert_eq(lookup.val, 0)
    assert_eq(decoded.val, if damaged { 0 } else { 1 })
    let retained = reopened
      .read("client_effect_response_bytes", body_key)
      .unwrap()
    assert_eq(retained.revision, original.revision)
    assert_eq(retained.body, original.body)
    assert_eq(reopened.read("client_runs", scope).unwrap().revision, revision)
  }
}
