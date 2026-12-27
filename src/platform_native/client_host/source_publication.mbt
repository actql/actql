///|
pub(all) enum NativeClientSourcePublicationIssue {
  Work(NativeClientSourceWorkIssue)
  SourceBindingMismatch
  Retention(@publication.PublicationContractIssue)
  ModelEvidenceRequired
  Publication(@resident.ResidentSourceResultPublicationIssue)
  Service(@native_publication.NativeRunPublicationIssue)
  OriginalNormalizationMissing
  Normalization(@host.ClientLocalNormalizationIssue)
  CapturedPublication(
    @native_publication.NativeCapturedRunPublicationPreparationIssue,
  )
  Policy(NativeClientRunJournalIssue)
}

///|
pub(all) enum NativeLocalSourceSavePreparationIssue {
  ResultContexts(NativeClientSourcePublicationIssue)
  PublicationService(NativeClientSourcePublicationIssue)
  Prepare(NativeClientSourcePublicationIssue)
}

///|
/// The original checked publication facts for the captured Source inputs.
/// These facts do not confer publication authority or transfer Source custody.
pub struct NativeClientSourcePublicationOriginal {
  source_evidence : Array[@publication.RunEvidenceValue]
  input_relation_cids : Array[String]
  data_policy_cid : String
  observation : @publication.RunEvidenceValue
  invocation : @publication.PublicationContract
}

///|
pub fn NativeClientSourceWork::publication_original(
  self : NativeClientSourceWork,
  limits : @host.PublicationOutputExportLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[NativeClientSourcePublicationOriginal, NativeClientSourceWorkIssue] {
  if self.require_current() is Err(issue) {
    return Err(issue)
  }
  self.read_publication_original(limits, max_wire_bytes, max_nodes, max_depth)
}

///|
/// Observe already authorized Work. The closing check covers the same Run
/// after reading its retained Source data.
fn NativeClientSourceWork::read_publication_original(
  self : NativeClientSourceWork,
  limits : @host.PublicationOutputExportLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[NativeClientSourcePublicationOriginal, NativeClientSourceWorkIssue] {
  let authority = @host.client_request_authority_scope_cid(self.request)
  guard self.capture_completed_at.val is Some(capture_completed_at) else {
    return Err(Work(Unavailable))
  }
  let observations = match
    self.owner.source_publication_observations(
      authority, capture_completed_at, limits,
    ) {
    Err(issue) => return Err(Observation(issue))
    Ok(value) => value
  }
  let (
    source_evidence,
    input_relation_cids,
    data_policy_cid,
    observation,
    invocation,
  ) = match
    @resident.issue_resident_source_publication_invocation(
      self.compiled,
      self.definition,
      observations,
      authority,
      self.capture_started_at,
      capture_completed_at,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  if self.require_current() is Err(issue) {
    return Err(issue)
  }
  Ok({
    source_evidence,
    input_relation_cids,
    data_policy_cid,
    observation,
    invocation,
  })
}

///|
/// Derive each Named Result's publication context from this Work's captured
/// inputs and compiled Run. The caller supplies the original Store allocation
/// and generation for each result. Commit still rechecks original authority.
pub fn NativeClientSourceWork::prepare_local_result_contexts(
  self : NativeClientSourceWork,
  original_retention : @publication.PublicationContract,
  intent : @native_publication.NativeRunPublicationIntent,
  generations : ArrayView[String],
  max_payload_bytes : Int64,
  limits : @host.PublicationOutputExportLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[@native_publication.NativeCapturedResultPublicationContext],
  NativeClientSourcePublicationIssue,
] {
  let original = match
    self.publication_original(limits, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(Work(issue))
  }
  original_source_result_contexts(
    self.compiled,
    self.definition,
    original_retention,
    original.data_policy_cid,
    original.input_relation_cids,
    intent,
    generations,
    max_payload_bytes,
  )
}

///|
fn original_source_result_contexts(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  original_retention : @publication.PublicationContract,
  policy : String,
  input_relation_cids : Array[String],
  intent : @native_publication.NativeRunPublicationIntent,
  generations : ArrayView[String],
  max_payload_bytes : Int64,
  content~ : NativeFileModelContentResult? = None,
) -> Result[
  Array[@native_publication.NativeCapturedResultPublicationContext],
  NativeClientSourcePublicationIssue,
] {
  let retention_for = selected => {
    @publication.issue_result_retention_for_data_policy(
      original_retention, selected, 8192, 64, 8,
    ).map_err(issue => NativeClientSourcePublicationIssue::Retention(issue))
  }
  let retention = match retention_for(policy) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let generated = match content {
    None => None
    Some(binding) =>
      match retention_for(binding.policy) {
        Ok(value) => Some((binding, value))
        Err(issue) => return Err(issue)
      }
  }
  let graph = @host.prepared_client_graph(compiled.owner)
  let computation = @publication.publication_contract_identity(
    @host.client_compiled_run_plan(compiled),
  )
  let scope = @publication.publication_contract_identity(definition)
  let results : Array[
    @native_publication.NativeCapturedResultPublicationContext,
  ] = []
  for index, generation in generations {
    let (retention, input_relation_cids, policy) = match generated {
      Some((binding, retention)) if @strategy.graph_result_task(graph, index) ==
        Some(binding.task) => (retention, [binding.input], binding.policy)
      _ => (retention, input_relation_cids, policy)
    }
    results.push({
      retention,
      computation_contract_cid: computation,
      input_relation_cids,
      scope_cid: scope,
      effective_data_policy_cid: policy,
      store_authority_cid: intent.publication_target_cid,
      material_generation_cid: generation,
      max_payload_bytes,
    })
  }
  Ok(results)
}

///|
/// Prepare the completed Local Source Work through its original publisher.
/// Each original is retained before the next step can fail.
pub fn NativeClientSourceWork::prepare_local_publication(
  self : NativeClientSourceWork,
  publisher : NativeLocalPublisherBinding,
  terminal : NativeAtomicValuesTerminal,
  original_retention : @publication.PublicationContract,
  generations : ArrayView[String],
  max_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeLocalSourceSavePreparationIssue,
] {
  let original = match
    self.publication_original(limits, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(ResultContexts(Work(issue)))
  }
  let results = match
    original_source_result_contexts(
      self.compiled,
      self.definition,
      original_retention,
      original.data_policy_cid,
      // The retained Result contexts expose a mutable array to the caller.
      // Keep the captured originals independent for the binding check.
      original.input_relation_cids.copy(),
      intent,
      generations,
      max_payload_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ResultContexts(issue))
  }
  retain(ResultContexts(results))
  guard self.original_entry is Some(entry) else {
    return Err(
      PublicationService(Service(@native_publication.InvalidConfiguration)),
    )
  }
  let service = match
    entry.install_publication_service(
      self, publisher, terminal, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PublicationService(issue))
  }
  retain(RetainedService(service))
  let normalization = match self.original_publication_normalization() {
    Ok(value) => value
    Err(issue) => return Err(Prepare(issue))
  }
  match
    self.prepare_publication_from(
      service,
      results,
      normalization,
      authoring,
      intent,
      occurrence,
      limits,
      () => Ok(original),
    ) {
    Ok(value) => {
      retain(PreparedSave(value))
      Ok(value)
    }
    Err(Publication(Publication(PrepareCleanup(_, _) as failure))) =>
      Err(Prepare(CapturedPublication(failure)))
    Err(issue) => Err(Prepare(issue))
  }
}

///|
/// Publish the installed Local profile using its retained original audit.
/// Neither arbitrary journal bytes nor a journal from another preparation can
/// enter this boundary. Opening the profile already checked the audit before
/// Source I/O; publication rechecks its exact owner and current Run authority.
pub fn NativeClientSourceWork::prepare_original_local_publication(
  self : NativeClientSourceWork,
  service : @native_publication.NativeRunPublicationService,
  results : Array[@native_publication.NativeCapturedResultPublicationContext],
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeClientSourcePublicationIssue,
] {
  self
  .original_publication_normalization()
  .bind(normalization => {
    self.prepare_publication(
      service, results, normalization, authoring, intent, occurrence, limits, max_wire_bytes,
      max_nodes, max_depth,
    )
  })
}

///|
fn NativeClientSourceWork::original_publication_normalization(
  self : Self,
) -> Result[@publication.RunEvidenceValue, NativeClientSourcePublicationIssue] {
  match self.require_current() {
    Err(issue) => return Err(Work(issue))
    Ok(_) => ()
  }
  guard self.local_normalization is Some((prepared, original)) else {
    return Err(OriginalNormalizationMissing)
  }
  if !@host.client_compiled_run_matches(self.compiled, prepared) {
    return Err(Normalization(@host.ForeignPreparation))
  }
  @host.prepared_client_local_normalization_evidence(prepared, original).map_err(issue => {
      Normalization(issue)
    },
  )
}

///|
/// Install the existing publication service with both original-Run fencing
/// and current Host publication authority. Recheck after the Host callback;
/// a callback may itself accept cancellation or observe authority changes.
/// This grants neither delivery authority nor permission to replay execution.
pub fn NativeClientSourceWork::install_publication_service(
  self : NativeClientSourceWork,
  store : @publication_store.Store,
  namespace_id : String,
  authorize : (@native_publication.NativeRunPublicationAuthorization) -> Bool,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  request_authorize~ : ((
    @publication.PublicationRequestContext,
    @native_publication.NativeRunPublicationAuthorization,
  ) -> Bool)? = None,
) -> Result[
  @native_publication.NativeRunPublicationService,
  NativeClientSourcePublicationIssue,
] {
  if self.original_entry is Some(_) || store.uses_combined_publication() {
    return Err(Service(@native_publication.InvalidConfiguration))
  }
  install_native_client_work_publication_service(
    self.journal,
    self.request,
    self.definition,
    self.current_authorization,
    () => self.require_current(),
    store,
    namespace_id,
    authorize,
    max_wire_bytes,
    max_nodes,
    max_depth,
    request_authorize~,
  ).map_err(native_source_publication_service_issue)
}

///|
/// Install publication for this exact captured Source Work. The original
/// Journal owns both the current Source checks and the combined Store Write.
fn NativeLocalResidentSourceEntry::install_publication_service(
  self : Self,
  work : NativeClientSourceWork,
  publisher : NativeLocalPublisherBinding,
  terminal : NativeAtomicValuesTerminal,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @native_publication.NativeRunPublicationService,
  NativeClientSourcePublicationIssue,
] {
  let access = self.original
  let store = publisher.store
  guard work.original_entry is Some(entry) &&
    physical_equal(entry, self) &&
    physical_equal(terminal.publisher, publisher) &&
    physical_equal(access.host, publisher.authority.host) &&
    publisher.operation is Some(operation) &&
    physical_equal(access.operation.receiver, operation.receiver) &&
    @host.client_request_identity_relation(access.request, publisher.request)
    is @host.SameRequest &&
    @publication.publication_contract_identity(self.definition) ==
    @publication.publication_contract_identity(publisher.definition) &&
    store.uses_combined_publication() else {
    return Err(Service(@native_publication.InvalidConfiguration))
  }
  let source = NativeLocalWorkSourceOriginal::ResidentSourceRefs(self.sources)
  install_native_client_work_publication_service(
    access.host.journal,
    access.request,
    self.definition,
    work.current_authorization,
    () => work.require_current(),
    store,
    publisher.namespace_id,
    _ => publisher.current(),
    max_wire_bytes,
    max_nodes,
    max_depth,
    original_host=Some(access.host),
    original_operation=Some(access.operation),
    request_authorize=Some((context, facts) => {
      publisher.authorize_request(context, facts)
    }),
    bind_original=Some(binding => {
      access
      .bind_publication(binding, source~)
      .map_err(issue => NativeClientSourceWorkIssue::OriginalOperation(issue))
    }),
    fence_original=Some((binding, independent, borrowed) => {
      access.fence_publication(
        self.definition,
        binding,
        independent,
        borrowed,
        atomic_publication=true,
        terminal=Some(terminal),
        source~,
      )
    }),
  ).map_err(native_source_publication_service_issue)
}

///|
fn native_source_publication_service_issue(
  issue : NativeClientWorkPublicationServiceIssue[NativeClientSourceWorkIssue],
) -> NativeClientSourcePublicationIssue {
  match issue {
    Work(issue) => Work(issue)
    Journal(issue) => Work(Journal(issue))
    Service(issue) => Service(issue)
  }
}

///|
/// Prepare the retained Named Results together through the existing publication
/// owner. The supplied Host retention/storage occurrence cannot replace the
/// original Run, checked plan, observed input or Source Policy. Normalization
/// and authoring facts remain explicit Host-issued evidence, not invented here.
/// Commit rechecks authority through the installed publication service; this
/// preparation does not mark a Run succeeded or confer a Result read grant.
pub fn NativeClientSourceWork::prepare_publication(
  self : NativeClientSourceWork,
  service : @native_publication.NativeRunPublicationService,
  results : Array[@native_publication.NativeCapturedResultPublicationContext],
  normalization : @publication.RunEvidenceValue,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeClientSourcePublicationIssue,
] {
  self.prepare_publication_from(
    service,
    results,
    normalization,
    authoring,
    intent,
    occurrence,
    limits,
    () => {
      self.publication_original(limits, max_wire_bytes, max_nodes, max_depth)
    },
  )
}

///|
fn NativeClientSourceWork::prepare_publication_from(
  self : Self,
  service : @native_publication.NativeRunPublicationService,
  results : Array[@native_publication.NativeCapturedResultPublicationContext],
  normalization : @publication.RunEvidenceValue,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
  read_original : () -> Result[
    NativeClientSourcePublicationOriginal,
    NativeClientSourceWorkIssue,
  ],
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeClientSourcePublicationIssue,
] {
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(Work(issue))
  }
  if !@host.client_compiled_run_infers(self.compiled).is_empty() {
    return Err(ModelEvidenceRequired)
  }
  if intent.authority_scope_cid !=
    @host.client_request_authority_scope_cid(self.request) {
    return Err(SourceBindingMismatch)
  }
  let scope = @publication.publication_contract_identity(self.definition)
  let computation = @publication.publication_contract_identity(
    @host.client_compiled_run_plan(self.compiled),
  )
  guard results.all(result => {
    result.scope_cid == scope && result.computation_contract_cid == computation
  }) else {
    return Err(SourceBindingMismatch)
  }
  let original = match read_original() {
    Ok(value) => value
    Err(issue) => return Err(Work(issue))
  }
  guard results.all(result => {
    result.input_relation_cids == original.input_relation_cids &&
    result.effective_data_policy_cid == original.data_policy_cid
  }) else {
    return Err(SourceBindingMismatch)
  }
  let context : @native_publication.NativeEffectFreeRunContext = {
    admission: @host.client_compiled_run_admission(self.compiled),
    run_definition: self.definition,
    invocation: original.invocation,
    observation: original.observation,
    normalization_journal: normalization,
    binding_names: [],
    binding_digests: [],
    source_evidence: original.source_evidence,
    model_evidence: [],
    barrier_attempt_receipt_cids: [],
    source_advances: [],
    authoring,
  }
  self.owner
  .prepare_result_publication(
    service,
    context,
    results,
    intent,
    occurrence,
    limits,
    managed_result=if self.captured_outputs is Some(_) {
      Some(result => {
        self
        .prepare_managed_result_export(limits, result)
        .map_err(issue => @resident.ManagedOutput(issue))
      })
    } else {
      None
    },
  )
  .map_err(issue => Publication(issue))
}

///|
/// Serialize the actual Store index commit with original cancellation admission.
/// This is a physical fence over existing Owners, not an atomic two-Store commit.
/// If journal confirmation is lost after the Store wins, the caller must inspect
/// that original Store; an error never proves that publication did not happen.
fn NativeClientRunJournal::fence_publication(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  current : () -> Bool,
  commit : () -> Result[
    @native_publication.NativeRunPublicationResult,
    @native_publication.NativeRunPublicationIssue,
  ],
  atomic_publication~ : Bool = false,
) -> Result[
  @native_publication.NativeRunPublicationResult,
  @native_publication.NativeRunPublicationIssue,
] {
  match
    self.fence_publication_outcome(
      request,
      definition,
      binding,
      current,
      commit,
      standalone_journal_access(self.database),
      atomic_publication~,
    ) {
    Ok(outcome) => outcome
    Err(_) => Err(@native_publication.CommitFenceUnavailable)
  }
}

///|
// Preserve the actual Journal transaction outcome until the selected original
// Read has processed its return. The legacy wrapper retains its same public
// publication error, while the original route can retain COMMIT Unknown too.
fn NativeClientRunJournal::fence_publication_outcome(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  current : () -> Bool,
  commit : () -> Result[
    @native_publication.NativeRunPublicationResult,
    @native_publication.NativeRunPublicationIssue,
  ],
  operations : NativeClientJournalOperationAccess,
  atomic_publication~ : Bool = false,
  publication_account_current~ : () -> Bool = () => true,
  save_terminal~ : ((NativeClientRunRecord) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[
  Result[
    @native_publication.NativeRunPublicationResult,
    @native_publication.NativeRunPublicationIssue,
  ],
  NativeClientRunJournalIssue,
] {
  if !current() {
    return Ok(Err(@native_publication.AccessDenied))
  }
  let reads = Some(operations.reads)
  let mut refused = None
  let outcome = self.transaction_with_reads(
    () => {
      // An independent cancellation can advance the Run while this process
      // holds the payload lock. Re-select the original inside the commit
      // transaction before consulting the cancellation head.
      if atomic_publication {
        self.invalidate_operation_run()
      }
      guard self.retained(request, reads~) is Ok(Some(run)) &&
        @publication.publication_contract_identity(run.definition) ==
        @publication.publication_contract_identity(definition) &&
        run.publication_binding == Some(binding) &&
        run.physical_start_claimed else {
        return Err(CustodyLost)
      }
      if !current() {
        return Err(AuthorizationDenied)
      }
      if run.cancellation_requested() {
        if atomic_publication {
          // Preserve confirmed pre-commit refusal separately from SQL Unknown.
          refused = Some(
            @native_publication.NativeRunPublicationIssue::SaveCancelled,
          )
          return Err(ChangedIntent)
        }
        return Err(CustodyLost)
      }
      if !atomic_publication && !publication_account_current() {
        refused = Some(AccessDenied)
        return Err(ChangedIntent)
      }
      if atomic_publication {
        self.operation_record = Some(run)
      }
      let outcome = {
        self.publication_read_locked = true
        defer {
          self.publication_read_locked = false
        }
        let outcome = commit()
        if outcome is Ok(result) &&
          result.committed &&
          save_terminal is Some(save) {
          match save(run) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
        }
        outcome
      }
      if atomic_publication {
        match outcome {
          Err(issue) => {
            refused = Some(issue)
            return Err(ChangedIntent)
          }
          Ok(result) if result.committed || result.idempotent =>
            if self.retire_cancellable_save_entry_locked(definition, operations)
              is Err(issue) {
              return Err(issue)
            }
          Ok(_) => ()
        }
        // The combined owner has only staged these rows. Check the current
        // Account before returning to its outer COMMIT.
        if !publication_account_current() {
          refused = Some(AccessDenied)
          return Err(ChangedIntent)
        }
      }
      Ok(outcome)
    },
    reads~,
  )
  match (outcome, refused) {
    (Err(ChangedIntent), Some(issue)) => Ok(Err(issue))
    _ => outcome
  }
}

///|
/// Retain the original installed publication namespace and physical Store in
/// the same existing Run journal. Reinstallation cannot replace that binding.
fn NativeClientRunJournal::bind_publication(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  binding : String,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  self.bind_publication_with_authorization(
    request,
    binding,
    () => if current() { Ok(()) } else { Err(AuthorizationDenied) },
    operations,
  )
}

///|
fn NativeClientRunJournal::bind_publication_with_authorization(
  self : Self,
  request : @host.ClientRequestIdentity,
  binding : String,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if current() is Err(issue) {
    return Err(issue)
  }
  let reads = Some(operations.reads)
  self.transaction_with_reads(
    () => {
      let run = match self.retained(request, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      if current() is Err(issue) {
        return Err(issue)
      }
      if run.cancellation_requested() {
        return Err(ChangedIntent)
      }
      match run.publication_binding {
        Some(original) if original == binding => Ok(())
        Some(_) => Err(ChangedIntent)
        None =>
          self
          .save_with_operations(
            { ..run, publication_binding: Some(binding), },
            operations~,
          )
          .map(_ => ())
      }
    },
    reads~,
  )
}

///|
/// Host setup after trusted configuration adoption and original Run admission,
/// before any physical start. This installs no grant and cannot replace an
/// existing scope. Started unbound Runs require their original owner materials;
/// current configuration is not a recovery fallback.
pub fn NativeClientRunJournal::bind_installed_publication(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  publication : NativeClientCancellationPublication,
  current : () -> Bool,
) -> Result[Unit, NativeClientRunJournalIssue] {
  self.bind_installed_publication_with_operations(
    request,
    publication,
    current,
    standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::bind_installed_publication_with_operations(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  publication : NativeClientCancellationPublication,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  guard publication.binding is Some(binding) else { return Err(Encoding) }
  let reads = Some(operations.reads)
  self.transaction_with_reads(
    () => {
      let run = match self.retained(request, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      if !current() {
        return Err(AuthorizationDenied)
      }
      match run.publication_binding {
        Some(original) if original == binding => Ok(())
        Some(_) => Err(ChangedIntent)
        None if !run.physical_start_claimed && !run.cancellation_requested() =>
          self
          .save_with_operations(
            { ..run, publication_binding: Some(binding), },
            operations~,
          )
          .map(_ => ())
        None => Err(ChangedIntent)
      }
    },
    reads~,
  )
}
