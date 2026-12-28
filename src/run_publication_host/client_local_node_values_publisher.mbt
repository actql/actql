///|
/// The existing Node Local Values publication policy preimage. The adopted
/// Account has its own original identity and supplies a separate permission.
fn client_local_node_values_publication_policy_cid() -> String {
  let body = b"{\"version\":\"actql-installed-local-policy/0.1\",\"name\":\"local-publication\"}"
  "sha256:" + @sha.hex(body)
}

///|
/// The accepted Run and Store originals needed by the existing publisher.
/// Preparing a publisher never requires the first Write's issuance rows.
pub struct ClientLocalNodeValuesPublicationOriginal {
  priv request : ClientRequestIdentity
  priv definition : @publication.PublicationContract
  priv binding : String
  priv account : ClientLocalNodePolicyAccount
  priv policy_digest : String
  priv retained_source : PreparedClientProgram?
  priv model_compiled : ClientCompiledRun?
}

///|
pub fn ClientLocalNodeValuesFirstWrite::publication_original(
  self : Self,
) -> ClientLocalNodeValuesPublicationOriginal {
  let first = self.original
  let prepared = match (first.captured_task_materials, first.infer_materials) {
    (Some(task), _) => Some(task.compiled.owner)
    (_, Some(model)) if prepared_client_has_checked_sources(
        model.compiled.owner,
      ) => Some(model.compiled.owner)
    _ => None
  }
  {
    request: first.request,
    definition: first.definition,
    binding: self.publication.body,
    account: self.account,
    policy_digest: @sha.hex_bytes(self.policy_digest),
    retained_source: prepared,
    model_compiled: first.infer_materials.map(model => model.compiled),
  }
}

///|
pub fn ClientLocalNodeValuesPendingStart::retained_values_publication(
  self : Self,
  saved : ClientLocalSavedRunOriginal,
) -> ClientLocalNodeValuesPublicationOriginal? {
  let (row, _) = saved.run()
  guard self.is_restored_values() &&
    self.companion is Compiled(compiled) &&
    row.key == self.run.key &&
    row.revision == self.run.revision &&
    row.body == self.run.body else {
    return None
  }
  Some({
    request: self.request,
    definition: self.definition,
    binding: self.publication.body,
    account: self.account,
    policy_digest: @sha.hex_bytes(saved.policy.body_digest),
    retained_source: self.source_original.map(_ => compiled.owner),
    model_compiled: None,
  })
}

///|
pub fn ClientLocalNodeValuesPublicationOriginal::matches_model_definition(
  self : Self,
  definition : @publication.PublicationContract,
) -> Bool {
  self.model_compiled is Some(_) && physical_equal(self.definition, definition)
}

///|
/// Recover the publisher from the already admitted Run and restored compiler.
pub fn ClientLocalSavedRunOriginal::direct_model_publication(
  self : Self,
  installed : ClientLocalNodeValuesInstalledPolicy,
  compiled : ClientCompiledRun,
  selected : ClientLocalNodeValuesPublicationBinding,
  fund : (Int32, Int32, Int32) -> Bool,
) -> (
  ClientLocalNodeModelJournalOriginal,
  ClientLocalNodeValuesPublicationOriginal,
  @publication.PublicationContract,
  String,
  @publication.PublicationContract?,
)? {
  let (_, run) = self.run()
  let definition = selected.definition
  let retention = self.policy.retention
  let source_backed = client_request_input_cid(run.request) !=
    source_free_caller_input_intent_cid()
  guard self.can_recover_direct_model() is Ok(true) &&
    prepared_client_has_checked_sources(compiled.owner) == source_backed &&
    installed.authority_scope_cid ==
    client_request_authority_scope_cid(run.request) &&
    run.publication_binding == Some(selected.body) &&
    @publication.publication_contract_identity(run.definition) ==
    @publication.publication_contract_identity(definition) &&
    client_compiled_run_has_infers(compiled) &&
    validate_client_run_binding(
      run.request,
      compiled.owner,
      compiled,
      definition,
    )
    is Ok(_) &&
    client_compiled_run_infer_observation_policy(compiled) is Some(policy_cid) &&
    @publication.result_retention_policy_construction_geometry(
      retention, policy_cid, 8192, 512, 8,
    )
    is Ok(geometry) &&
    geometry
    .map(value => fund(value.bytes, value.nodes, value.depth))
    .unwrap_or(true) &&
    @publication.issue_result_retention_for_data_policy(
      retention, policy_cid, 8192, 512, 8,
    )
    is Ok(retention) else {
    return None
  }
  // A cold compiler can restore an equivalent Definition as a separate
  // object. The waiting Checkpoint must use that compiler original. Existing
  // Entries and publication keep the selected Store binding and its original.
  let waiting_definition = compiled.definition_binding.bind(waiting => {
    guard @publication.publication_contract_identity(waiting.definition) ==
      @publication.publication_contract_identity(definition) &&
      client_compiled_run_has_original_definition(compiled, waiting.definition) else {
      return None
    }
    Some(waiting.definition)
  })
  Some(
    (
      { compiled, request: run.request, definition, publication: selected, },
      {
        request: run.request,
        definition,
        binding: selected.body,
        account: installed.account,
        policy_digest: @sha.hex_bytes(self.policy.body_digest),
        retained_source: if source_backed {
          Some(compiled.owner)
        } else {
          None
        },
        model_compiled: Some(compiled),
      },
      retention,
      policy_cid,
      waiting_definition,
    ),
  )
}

///|
/// Bind the actual Node Values Run and its selected Store to the shared
/// publication port. The trusted Host supplies current Run/Store custody and
/// the live Account. An unchanged policy CID does not imply current consent.
pub fn install_client_local_node_values_publisher(
  original : ClientLocalNodeValuesPublicationOriginal,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  principal : String,
  connection : String,
  read_account : () -> @authorization.AdmittedAccountConfiguration?,
  current : () -> Bool,
  authorize : (@publication.PublicationPublisherAuthorization) -> Bool,
) -> Result[
  @publication.PublicationPublisherPort,
  @publication.PublicationPublisherIssue,
] {
  install_client_local_node_publisher(
    original.request,
    original.definition,
    original.binding,
    original.account,
    store,
    request,
    attempt,
    principal,
    connection,
    read_account,
    current,
    authorize,
  )
}

///|
/// The Run, compiled inputs, and publication Store used to stage private
/// Effect payloads. This value never grants permission to send an Effect.
pub struct ClientEffectCaptureOriginal {
  priv request : ClientRequestIdentity
  priv materials : ClientEffectRunMaterials
  priv publication : ClientLocalNodeValuesPublicationBinding
  priv account : ClientLocalNodePolicyAccount
  priv model_effect_packet_wire : String?
}

///|
pub fn ClientLocalNodeValuesStartStep::effect_capture_original(
  self : Self,
) -> ClientEffectCaptureOriginal? {
  let { request, companion, publication, account, .. } = self.pending
  guard self.physical && companion is Effect(materials) else { return None }
  Some({
    request,
    materials,
    publication,
    account,
    model_effect_packet_wire: None,
  })
}

///|
pub fn ClientEffectClosedOriginal::target_capture_original(
  self : Self,
  intent_id : String,
  claim : @checkpoint.ResumeClaim,
  binding : @checkpoint.ResumeBinding,
  clock : Int64,
  retained : ClientEffectResumeSubmission,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  installed : ClientLocalNodeValuesInstalledPolicy,
) -> ClientEffectCaptureOriginal? {
  guard self.checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    self.admit_resume(intent_id, claim, binding, clock) is Ok(_) &&
    self.current is Some((_, (run, _, _))) else {
    return None
  }
  bind_resumed_effect_capture(
    run,
    retained,
    restored,
    selected,
    installed.authority_scope_cid,
    installed.account,
    None,
  )
}

///|
/// Select the Effect capture owner from a live Model claim. The approved
/// Model scope permits Model calls only. The next Effect uses its own gate.
pub fn ClientClosedModelCheckpointOriginal::effect_capture_original(
  self : Self,
  lease : ClientModelResumeLease,
  clock : Int64,
  preparation : ClientModelResumePreparationOriginal,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  installed : ClientLocalNodeValuesInstalledPolicy,
) -> ClientEffectCaptureOriginal? {
  self.select_model_effect_capture(
    lease,
    clock,
    preparation,
    restored,
    selected,
    installed.authority_scope_cid,
    installed.account,
  )
}

///|
/// The native Local Read supplies its original configuration's authority
/// scope. The caller checks current submit/read authority before publication.
pub fn ClientClosedModelCheckpointOriginal::effect_capture_from_local_original(
  self : Self,
  lease : ClientModelResumeLease,
  clock : Int64,
  preparation : ClientModelResumePreparationOriginal,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  authority_scope_cid : String,
) -> ClientEffectCaptureOriginal? {
  self.select_model_effect_capture(
    lease,
    clock,
    preparation,
    restored,
    selected,
    authority_scope_cid,
    OriginalConfiguration,
  )
}

///|
fn ClientClosedModelCheckpointOriginal::select_model_effect_capture(
  self : Self,
  lease : ClientModelResumeLease,
  clock : Int64,
  preparation : ClientModelResumePreparationOriginal,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  authority_scope_cid : String,
  account : ClientLocalNodePolicyAccount,
) -> ClientEffectCaptureOriginal? {
  guard self.current is Some((_, (run, _, _))) &&
    self.approval is Some(approval) &&
    lease.matches_current_claim(
      self.checkpoint,
      approval,
      lease.scope_cid,
      clock,
    ) &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    !run.cancellation_requested() &&
    preparation.effect is Some(retained) &&
    preparation.effect_packet_wire is Some(_) &&
    run.effect_material_originals == preparation.effect_packet_wire else {
    return None
  }
  bind_resumed_effect_capture(
    run,
    retained,
    restored,
    selected,
    authority_scope_cid,
    account,
    preparation.effect_packet_wire,
  )
}

///|
fn bind_resumed_effect_capture(
  run : ClientRunJournalEncoding,
  retained : ClientEffectResumeSubmission,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  authority_scope_cid : String,
  account : ClientLocalNodePolicyAccount,
  model_effect_packet_wire : String?,
) -> ClientEffectCaptureOriginal? {
  guard run.publication_binding == Some(selected.body) &&
    authority_scope_cid == client_request_authority_scope_cid(run.request) &&
    client_request_identity_relation(run.request, retained.request) ==
    SameRequest &&
    restored.original_materials_cid == Some(retained.materials.materials_cid) &&
    restored.request is Some(request) &&
    client_request_identity_relation(request, run.request) == SameRequest &&
    physical_equal(restored.run_definition, selected.definition) &&
    @publication.publication_contract_identity(selected.definition) ==
    @publication.publication_contract_identity(run.definition) else {
    return None
  }
  Some({
    request: run.request,
    materials: restored,
    publication: selected,
    account,
    model_effect_packet_wire,
  })
}

///|
/// Begin retaining an Effect Result for review under the original physical
/// claim. The published index still requires the later Effect outcome.
pub fn ClientLocalNodeValuesStartStep::install_effect_capture_publisher(
  self : Self,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  principal : String,
  connection : String,
  read_account : () -> @authorization.AdmittedAccountConfiguration?,
  current : () -> Bool,
  authorize : (@publication.PublicationPublisherAuthorization) -> Bool,
) -> Result[
  @publication.PublicationPublisherPort,
  @publication.PublicationPublisherIssue,
] {
  guard self.effect_capture_original() is Some(capture) else {
    return Err(@publication.ForeignRequest)
  }
  capture.install_publisher(
    store, request, attempt, principal, connection, read_account, current, authorize,
  )
}

///|
pub fn ClientEffectCaptureOriginal::install_publisher(
  self : Self,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  principal : String,
  connection : String,
  read_account : () -> @authorization.AdmittedAccountConfiguration?,
  current : () -> Bool,
  authorize : (@publication.PublicationPublisherAuthorization) -> Bool,
) -> Result[
  @publication.PublicationPublisherPort,
  @publication.PublicationPublisherIssue,
] {
  install_client_local_node_publisher(
    self.request,
    self.materials.run_definition,
    self.publication.body,
    self.account,
    store,
    request,
    attempt,
    principal,
    connection,
    read_account,
    current,
    fact => fact.stage == "request" && authorize(fact),
  ).map(@publication.PublicationPublisherPort::for_retained_effect_capture)
}

///|
/// Use the same publisher and live Account with the resumed Run's accepted
/// Store binding.
pub fn ClientEffectDispatchReceiptSet::install_resumed_effect_publisher(
  self : Self,
  installed : ClientLocalNodeValuesInstalledPolicy,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  principal : String,
  connection : String,
  read_account : () -> @authorization.AdmittedAccountConfiguration?,
  current : () -> Bool,
) -> Result[
  @publication.PublicationPublisherPort,
  @publication.PublicationPublisherIssue,
] {
  guard self.original.current is Some((_, (run, _, _))) &&
    installed.authority_scope_cid ==
    client_request_authority_scope_cid(run.request) &&
    run.publication_binding is Some(binding) else {
    return Err(@publication.ForeignRequest)
  }
  install_client_local_node_publisher(
    run.request,
    run.definition,
    binding,
    installed.account,
    store,
    request,
    attempt,
    principal,
    connection,
    read_account,
    current,
    // The resume receipt binds the request. The publisher's current check enforces the live grant.
    _ => true,
  )
}

///|
fn install_client_local_node_publisher(
  original_request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  account : ClientLocalNodePolicyAccount,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  principal : String,
  connection : String,
  read_account : () -> @authorization.AdmittedAccountConfiguration?,
  current : () -> Bool,
  authorize : (@publication.PublicationPublisherAuthorization) -> Bool,
) -> Result[
  @publication.PublicationPublisherPort,
  @publication.PublicationPublisherIssue,
] {
  let context = match
    @publication.project_publication_request_context(request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if binding != store.binding ||
    context.publication_target_cid != store.authority_cid {
    return Err(@publication.InvalidStore)
  }
  if context.namespace_id != store.namespace_id ||
    context.authority_scope_cid !=
    client_request_authority_scope_cid(original_request) ||
    context.run_definition_cid !=
    @publication.publication_contract_identity(definition) ||
    context.publication_policy_cid !=
    client_local_node_values_publication_policy_cid() {
    return Err(@publication.ForeignRequest)
  }
  let publication_current = match account {
    // Configured Values use the original operation's live realization/write
    // grant. This is the current predicate held by the admitted submission.
    ConfiguredAccount(_) => current
    OriginalConfiguration => {
      let tuple : @authorization.AccessTuple = {
        principal,
        connection,
        resource: "run",
        operation: "publish",
      }
      let original = store.installation.account
      guard @authorization.evaluate_account(original, tuple)
        is @authorization.Allow(_) else {
        return Err(@publication.AccessDenied)
      }
      () => {
        guard current() &&
          read_account() is Some(account) &&
          account.account_id() == original.account_id() else {
          return false
        }
        @authorization.evaluate_account(account, tuple)
        is @authorization.Allow(_) &&
        current()
      }
    }
  }
  @publication.install_publication_publisher_port(
    request,
    attempt,
    store.authority_cid,
    publication_current,
    authorize,
  )
}
