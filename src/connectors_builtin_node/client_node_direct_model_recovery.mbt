///|
/// Discovery uses the existing encrypted Model-input index. It never reopens
/// a legacy Store or grants permission to repeat an entered call.
pub struct ClientNodeDirectModelRecoveryPage {
  definitions : FixedArray[String]
  next : String?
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
    let keys = reader.keys_after(
      node_model_scope_index_namespace,
      after,
      limit,
      max_key_bytes=@model.MODEL_SCOPE_INDEX_CID_BYTES,
    )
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
    Ok({
      definitions: FixedArray::from_array(definitions),
      next: if keys.length() == limit {
        Some(keys[limit - 1])
      } else {
        None
      },
    })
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
  locations : FixedArray[@model.ModelScopeIndexLocation]
}

///|
#export_name("clientReadNodeDirectModelRecovery")
pub fn client_read_node_direct_model_recovery(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  read : ClientNodePublicationRead,
  fund : (Int64) -> Bool,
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
  ),
  @node_journal.HostError,
] {
  guard saved.direct_model_publication(installed, compiled, binding, fund)
    is Some((journal, accepted, retention, policy_cid)) else {
    return Err(
      node_publication_coded_error("ClientModelRecoveryOriginalUnavailable"),
    )
  }
  Ok((journal, { accepted, }, retention, policy_cid))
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
