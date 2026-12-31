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
      Some((binding, retention)) if native_content_result_port_matches(
          graph,
          index,
          binding.task,
          binding.target,
        ) => (retention, [binding.input], binding.policy)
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
      publication_account_current=current,
      atomic_publication~,
    ) {
    Ok(Err(SaveAccessDenied)) => Err(@native_publication.AccessDenied)
    Ok(outcome) => outcome
    Err(_) => Err(@native_publication.CommitFenceUnavailable)
  }
}

///|
// Work authorization may reuse the material admitted for this Read. At the
// publication fence the same owner must still see the original Account bytes.
fn NativeLocalStoreOperationReceiver::publication_account_current(
  self : Self,
  host : NativeLocalHostConnection,
) -> Bool {
  guard self.capture.opening is JournalAcquired(owner) &&
    physical_equal(owner, host) &&
    self.capture.original_resources is Some(original) else {
    return false
  }
  native_timing_count(37)
  host.session.check_account_source_original(
    Some(value => original.prepare_account_construction(value)),
  )
  is Ok(_)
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
  publication_account_current~ : () -> Bool,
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
        refused = Some(SaveAccessDenied)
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
          refused = Some(SaveAccessDenied)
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
