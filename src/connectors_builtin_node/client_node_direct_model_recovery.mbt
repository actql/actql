///|
/// Discovery uses the existing encrypted Model-input index. It never reopens
/// a legacy Store or grants permission to repeat an entered call.
pub struct ClientNodeDirectModelRecoveryPage {
  definitions : FixedArray[String]
  next : String?
}

///|
extern "js" fn join_direct_model_recoveries(
  operations : FixedArray[@js_async.Promise[Unit]],
) -> @js_async.Promise[Unit] = "(operations) => Promise.all(operations)"

///|
#export_name("clientDriveNodeDirectModelRecovery")
pub fn client_drive_node_direct_model_recovery(
  clock : ClientNodeCheckpointClock,
  limit : Int32,
  read_page : (String, Int32) -> ClientNodeDirectModelRecoveryPage,
  launch : (String) -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] {
  finish_node_lifecycle(() => {
    for remaining = limit, after = ""; remaining > 0 && !clock.is_stopped(); {
      let page_size = remaining.min(16)
      let operations = match
        @node_journal.attempt(() => {
          let page = read_page(after, page_size)
          let operations = page.definitions.map(launch)
          (operations, page.next)
        }) {
        Ok(operations) => operations
        Err(cause) => return Err(cause)
      }
      let (operations, next) = operations
      if @node_journal.await_action(
          () => join_direct_model_recoveries(operations),
          cause => cause,
          node_publication_coded_error("ClientModelRecoveryOriginalUnavailable"),
        )
        is Err(cause) {
        return Err(cause)
      }
      guard next is Some(next) else { break }
      continue remaining - page_size, next
    }
    Ok(())
  })
}

///|
#export_name("clientListNodeDirectModelRecovery")
pub fn client_list_node_direct_model_recovery(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  after : String,
  limit : Int32,
) -> Result[ClientNodeDirectModelRecoveryPage, @node_journal.HostError] {
  journal
  .read((rows, _) => {
    let reader = rows.record_reader()
    let (keys, next) = read_node_model_scope_index_page(reader, after, limit)
    let definitions = []
    for key in keys {
      guard @publication.publication_index_scope_storage_key(
          namespace_id, authority_scope_cid, key, 262144, 65536, 64,
        )
        is Ok(storage_key) else {
        return Err(
          node_publication_coded_error("ClientModelRecoveryOriginalUnavailable"),
        )
      }
      if reader.matches(
          @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
          storage_key,
          None,
        ) &&
        reader.matches("metadata_deletion_fences", storage_key, None) {
        definitions.push(key)
      }
    }
    Ok({ definitions: FixedArray::from_array(definitions), next, })
  })
  .bind(result => result)
}

///|
pub struct ClientNodeDirectModelRecovery {
  request : @publication_host.ClientRequestIdentity
  definition : @publication.PublicationContract
  prepared_wire : String
  authorization_wire : String
  materials_wire : String
  policy_wire : String
  policy_cid : String
  run_id : String
  source_backed : Bool
  locations : FixedArray[@model.ModelScopeIndexLocation]
}

///|
#external
pub type ClientNodeDirectModelInputReceipt

///|
#external
pub type ClientNodeDirectModelInputHandle

///|
extern "js" fn node_direct_model_input_receipt(
  owner_id : String,
  cid : String,
  run_id : String,
  definition_cid : String,
) -> ClientNodeDirectModelInputReceipt = "(ownerId, cid, runId, runDefinitionCid) => ({ownerId, cid, runId, runDefinitionCid})"

///|
extern "js" fn erase_node_direct_model_input(body : Bytes) -> Unit = "body => { body.fill(0); }"

///|
extern "js" fn no_node_direct_model_recovery_failure() -> @node_journal.HostError = "() => undefined"

///|
pub(all) struct ClientNodeDirectModelRecoveryWork {
  run_id : String
  locations : FixedArray[@model.ModelScopeIndexLocation]
  read_input : (ClientNodeDirectModelInputReceipt) -> @js_async.Promise[Bytes]
  retain_input : (String, ClientNodeDirectModelInputReceipt, Bytes) -> ClientNodeDirectModelInputHandle
  release_input : (ClientNodeDirectModelInputHandle) -> Unit
  report_input_failure : (@node_journal.HostError) -> Unit
  run : (FixedArray[ClientNodeDirectModelInputHandle]) -> @js_async.Promise[
    Unit,
  ]
}

///|
pub(all) struct ClientNodeDirectModelRecoveryPorts {
  begin : () -> Unit
  prepare : () -> ClientNodeDirectModelRecoveryWork?
  close : (@node_journal.HostError) -> Unit
}

///|
async fn retain_node_direct_model_inputs(
  work : ClientNodeDirectModelRecoveryWork,
  definition_cid : String,
  held : Array[ClientNodeDirectModelInputHandle],
  unavailable : @node_journal.HostError,
) -> Result[Unit, @node_journal.HostError] {
  let owner_id = "model-" + work.run_id
  for location in work.locations {
    let receipt = node_direct_model_input_receipt(
      owner_id,
      location.input_cid,
      work.run_id,
      definition_cid,
    )
    match
      @node_journal.await_value(
        () => (work.read_input)(receipt),
        cause => cause,
        unavailable,
      ) {
      Err(cause) => return Err(cause)
      Ok(body) => {
        let retained = @node_journal.attempt(() => {
          (work.retain_input)(location.scope_cid, receipt, body)
        })
        if retained is Ok(input) {
          held.push(input)
        }
        if @node_journal.attempt(() => erase_node_direct_model_input(body))
          is Err(cause) {
          return Err(cause)
        }
        if retained is Err(cause) {
          return Err(cause)
        }
      }
    }
  }
  Ok(())
}

///|
async fn run_node_direct_model_recovery_work(
  work : ClientNodeDirectModelRecoveryWork,
  definition_cid : String,
  held : Array[ClientNodeDirectModelInputHandle],
  closed_with : Ref[@node_journal.HostError],
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "ClientModelRecoveryOriginalUnavailable",
  )
  // A refused original read leaves the saved Run observable. Physical
  // dispatch cannot open until every indexed input has been authenticated.
  let result = match
    retain_node_direct_model_inputs(work, definition_cid, held, unavailable) {
    Err(cause) => {
      closed_with.val = cause
      @node_journal.attempt(() => (work.report_input_failure)(cause))
    }
    Ok(_) =>
      @node_journal.await_action(
        () => (work.run)(FixedArray::from_array(held)),
        cause => cause,
        unavailable,
      )
  }
  if result is Err(cause) {
    closed_with.val = cause
  }
  result
}

///|
#export_name("clientRunNodeDirectModelRecovery")
pub fn client_run_node_direct_model_recovery(
  definition_cid : String,
  ports : ClientNodeDirectModelRecoveryPorts,
) -> @js_async.Promise[Unit] {
  let opened = @node_journal.attempt(ports.begin)
  finish_node_lifecycle(() => {
    if opened is Err(cause) {
      return Err(cause)
    }
    let closed_with = Ref(no_node_direct_model_recovery_failure())
    let mut work = None
    let held = []
    let result = match @node_journal.attempt(ports.prepare) {
      Err(cause) => {
        closed_with.val = cause
        Err(cause)
      }
      Ok(None) => Ok(())
      Ok(Some(prepared)) => {
        work = Some(prepared)
        run_node_direct_model_recovery_work(
          prepared, definition_cid, held, closed_with,
        )
      }
    }
    if work is Some(work) {
      for input in held {
        if @node_journal.attempt(() => (work.release_input)(input))
          is Err(cause) {
          return Err(cause)
        }
      }
    }
    if @node_journal.attempt(() => (ports.close)(closed_with.val)) is Err(cause) {
      return Err(cause)
    }
    result
  })
}

///|
#export_name("clientReadNodeDirectModelRecovery")
pub fn client_read_node_direct_model_recovery(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  read : ClientNodePublicationRead,
  fund : (Int64) -> Bool,
  fund_source : (Int32, Int32, Int32) -> Bool,
) -> Result[ClientNodeDirectModelRecovery?, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "ClientModelRecoveryOriginalUnavailable",
  )
  let (_, run) = saved.run()
  let (snapshot, _, observation) = saved.originals()
  match saved.can_recover_direct_model() {
    Ok(true) => ()
    Ok(false) => return Ok(None)
    Err(_) => return Err(unavailable)
  }
  let source_backed = match
    @publication_host.inspect_client_saved_source_physical_start(
      saved,
      (namespace_name, key, limit) => {
        read.point(namespace_name, key, limit).map_err(_ => unavailable)
      },
      fund_source,
      unavailable,
    ) {
    Ok(source_backed) => source_backed
    Err(issue) => return Err(issue)
  }
  guard @publication_host.client_saved_submission_task_materials_original(
      snapshot,
    )
    is Some(materials_wire) &&
    run.publication_policy_originals is Some(policy_wire) else {
    return Err(unavailable)
  }
  let definition = run.definition
  let definition_cid = @publication.publication_contract_identity(definition)
  guard @publication.run_definition_run_id(definition) is Ok(run_id) &&
    @publication_host.read_client_run_policy_originals(
      policy_wire,
      fund=Some(stage => {
        guard @publication_host.client_task_policy_construction_capacity(stage)
          is Some((retained, working)) else {
          return false
        }
        fund(retained + working)
      }),
    )
    is Ok(policies) &&
    policies.get(0) is Some(result_policy) &&
    @publication.captured_effect_dependency_body_kind(result_policy) ==
    "data_policy" &&
    node_model_scope_index_point(read.loan, definition_cid, read.fund)
    is Ok(Some(index)) &&
    @model.read_model_scope_index(index.revision, index.body) is Some(locations) else {
    return Err(unavailable)
  }
  Ok(
    Some({
      request: run.request,
      definition,
      materials_wire,
      policy_wire: @publication.captured_effect_dependency_body_json(
        result_policy,
      ),
      policy_cid: @publication.captured_effect_dependency_body_cid(
        result_policy,
      ),
      run_id,
      source_backed,
      prepared_wire: @publication.run_evidence_value_json(
        observation.prepared(),
      ),
      authorization_wire: @publication.run_evidence_value_json(
        observation.authorization(),
      ),
      locations: FixedArray::from_array(locations),
    }),
  )
}

///|
#export_name("clientSelectNodeDirectModelPublication")
pub fn client_select_node_direct_model_publication(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  installed : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  compiled : @publication_host.ClientCompiledRun,
  binding : @publication_host.ClientLocalNodeValuesPublicationBinding,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[
  (
    @publication_host.ClientLocalNodeModelJournalOriginal,
    ClientNodeValuesPublication,
    @publication.PublicationContract,
    String,
    @publication.PublicationContract?,
  ),
  @node_journal.HostError,
] {
  guard saved.direct_model_publication(installed, compiled, binding, fund)
    is Some((journal, accepted, retention, policy_cid, waiting_definition)) else {
    return Err(
      node_publication_coded_error("ClientModelRecoveryOriginalUnavailable"),
    )
  }
  Ok(
    (
      journal,
      { accepted, prepare_terminal: (_, _) => Ok(None), },
      retention,
      policy_cid,
      waiting_definition,
    ),
  )
}

///|
/// A durable ordinal is never eligible for a new physical send. The live
/// continuation still authenticates its Entry and any stored settlement.
#export_name("clientReadNodeDirectModelSendMask")
pub fn client_read_node_direct_model_send_mask(
  journal : @node_journal.Journal,
  scope_cid : String,
  count : Int32,
) -> Result[FixedArray[Bool], @node_journal.HostError] {
  guard @publication.valid_contract_cid(scope_cid) && count >= 0 else {
    return Err(
      node_publication_coded_error("ClientModelRecoveryOriginalUnavailable"),
    )
  }
  journal.read((rows, _) => {
    let reader = rows.record_reader()
    FixedArray::makei(count, slot => {
      let key = @model.model_call_entry_journal_scope_ordinal_key(
        scope_cid, slot,
      )
      reader.matches(key.namespace_name, key.key, None)
    })
  })
}

///|
pub(all) struct ClientNodeRecoveredModelScope {
  scope_cid : String
  slots : Int32
}

///|
fn recovered_node_model_has_unresolved_original(
  reader : @node_sqlite.SqliteRecordLoan,
  definition_cid : String,
  scopes : FixedArray[ClientNodeRecoveredModelScope],
  fund : (Int64) -> Bool,
) -> Bool? {
  guard node_model_scope_index_point(reader, definition_cid, fund)
    is Ok(Some(index)) &&
    @model.read_model_scope_index(index.revision, index.body) is Some(locations) &&
    scopes.length() == locations.length() else {
    return None
  }
  let mut unresolved = false
  for index, scope in scopes {
    guard scope.scope_cid == locations[index].scope_cid && scope.slots >= 0 else {
      return None
    }
    for slot in 0..<scope.slots {
      match
        observe_node_model_scope_call_records(
          reader,
          scope.scope_cid,
          slot,
          fund,
        ) {
        Ok(None | Some(true)) => ()
        Ok(Some(false)) => unresolved = true
        Err(_) => return None
      }
    }
  }
  Some(unresolved)
}

///|
/// Confirm the recovered owner's stop using its original settlement or an
/// entered call with no response. Neither observation permits another send.
#export_name("clientCommitRecoveredNodeDirectModelStop")
pub fn client_commit_recovered_node_direct_model_stop(
  journal : @node_journal.Journal,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  stopped : ClientNodeStoppedModelSettlement?,
  recovery : @publication_host.ClientLocalNodeModelJournalOriginal,
  scopes : FixedArray[ClientNodeRecoveredModelScope],
  at : String,
  fund_body : (Int64) -> Bool,
  assert_current : () -> Unit,
  prior_stopped : (String, String) -> Bool,
  fund_state : (Int64, Int64) -> Bool,
) -> Result[Bool, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "ClientModelRecoveryOriginalUnavailable",
  )
  let (_, run) = saved.run()
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  if stopped is Some(failure) {
    guard @publication_host.client_request_identity_relation(
        run.request,
        failure.request,
      ) ==
      @publication_host.SameRequest &&
      definition_cid ==
      @publication.publication_contract_identity(failure.definition) else {
      return Err(unavailable)
    }
  }
  guard definition_cid ==
    @publication.publication_contract_identity(recovery.definition) &&
    @publication_host.client_request_identity_relation(
      run.request,
      recovery.request,
    ) ==
    @publication_host.SameRequest &&
    @publication.run_definition_namespace(run.definition) is Some(namespace_id) &&
    @publication.publication_index_scope_storage_key(
      namespace_id,
      @publication_host.client_request_authority_scope_cid(run.request),
      definition_cid,
      262144,
      65536,
      64,
    )
    is Ok(storage_key) else {
    return Err(unavailable)
  }
  let (owner_key, owner_extent) = @publication_host.client_local_node_values_execution_owner_point(
    run.request,
  )
  let mut unchanged = false
  let result = journal.commit_run_write(
    rows => {
      let records = rows.record_reader()
      let read = client_bind_node_publication_read(records, fund_body, None)
      let unresolved = stopped is None
      let same_settlement = match stopped {
        None => true
        Some(failure) =>
          records.matches(
            "client_model_call_originals",
            failure.entry.key,
            Some({ revision: failure.entry.revision, body: failure.entry.body, }),
          ) &&
          records.matches(
            "client_model_call_settlements",
            failure.settlement.key,
            Some({
              revision: failure.settlement.revision,
              body: failure.settlement.body,
            }),
          )
      }
      guard recovered_node_model_has_unresolved_original(
          records, definition_cid, scopes, fund_body,
        ) ==
        Some(unresolved) &&
        same_settlement &&
        records.matches(
          @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
          storage_key,
          None,
        ) &&
        records.matches("metadata_deletion_fences", storage_key, None) &&
        read.point(owner_key.namespace_name, owner_key.key, owner_extent)
        is Ok(Some(owner)) &&
        @publication_host.prepare_client_recovered_direct_model_stop(
          saved,
          owner,
          prior => prior_stopped(prior.token, prior.anchor_identity),
          at,
          @publication_host.client_compiled_run_result_names(recovery.compiled),
          fund_state,
          unresolved~,
        )
        is Ok(update) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      Some(@publication_host.client_run_state_storage_update_plan(update))
    },
    assert_current,
    observe_unchanged=Some(() => unchanged = true),
  )
  match result {
    Committed(_) => Ok(true)
    DefinitelyNotCommitted(_) if unchanged => Ok(false)
    OutcomeUnknown(_, _) =>
      Err(node_publication_coded_error("RunStateOutcomeUnknown"))
    Unavailable(cause) | Conflict(cause) | DefinitelyNotCommitted(cause) =>
      Err(cause)
  }
}
