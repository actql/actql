///|
/// Own the original request, File Work and publication until their
/// respective Read and Store lenders acknowledge return.
struct NativeLocalSavedEffectAnswer {
  scope : @arena.InstalledLocalRequestScope[Unit]
  file : NativeLocalFileRun
  mut review : NativeLocalSavedEffectReview?
  mut application : NativeLocalSavedEffectFileWork?
  mut continuation : NativeLocalEffectResumeOriginal?
  mut _retained_publisher : NativeLocalPublisherBinding?
  mut _retained_publication_service : @native_publication.NativeRunPublicationService?
  mut failed : Bool
}

///|
pub(all) struct NativeLocalSavedEffectOriginal {
  subjects : (String, String)
  run_file : String
  installation : @local.ClientLocalRunInstallationData
  policy : NativeLocalRunPolicyBinding?
  physical_domain_bytes : Int64?
  file_writes : (
    Array[LocalProjectMockWriteInstallation],
    ((String) -> String?)?,
  )?
  observe_publication : (NativeLocalObservedRunState) -> Unit
}

///|
fn adopted_saved_effect_original(
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
) -> NativeLocalSavedEffectOriginal {
  {
    subjects: policy.subjects(),
    run_file: policy.run_installation_name(),
    installation,
    policy: Some(policy),
    physical_domain_bytes: None,
    file_writes: None,
    observe_publication: _ => (),
  }
}

///|
pub(all) enum NativeLocalSavedEffectAnswerIssue {
  SavedEffectAnswerAdoption(NativeLocalAdoptionIssue)
  SavedEffectAnswerRequestScope(@arena.InstalledLocalRequestScopeIssue)
  SavedEffectAnswerStoreOperation(NativeLocalStoreOperationIssue)
  SavedEffectAnswerSigning(NativeLocalSavedEffectResolutionIssue)
  SavedEffectAnswerEntry(NativeLocalSavedEffectEntryIssue)
  SavedEffectAnswerResume(NativeLocalInitialHostAttestationIssue)
  SavedEffectAnswerApplication(NativeLocalSavedEffectApplicationIssue)
  SavedEffectAnswerPublication(NativeLocalSavedEffectPublicationIssue)
  SavedEffectAnswerOutput(@native_publication.NativePublicationOutputIssue)
  SavedEffectAnswerCompletion(NativeFileEffectEvidenceIssue)
}

///|
pub fn NativeLocalSavedEffectAnswer::new(
  scope : @arena.InstalledLocalRequestScope[Unit],
) -> Self {
  {
    scope,
    file: NativeLocalFileRun::new(),
    review: None,
    application: None,
    continuation: None,
    _retained_publisher: None,
    _retained_publication_service: None,
    failed: false,
  }
}

///|
priv suberror NativeLocalSavedEffectAnswerStop {
  NativeLocalSavedEffectAnswerStop(NativeLocalSavedEffectAnswerIssue)
}

///|
fn[T] require_saved_effect_answer(
  result : Result[T, NativeLocalSavedEffectAnswerIssue],
) -> T raise NativeLocalSavedEffectAnswerStop {
  match result {
    Ok(value) => value
    Err(issue) => raise NativeLocalSavedEffectAnswerStop(issue)
  }
}

///|
fn[T] NativeLocalSavedEffectAnswer::in_business(
  self : Self,
  journal : NativeLocalJournalCapture,
  perform : () -> T raise,
) -> T raise {
  require_saved_effect_answer(
    journal
    .suspend_original_read_for_preparation()
    .map_err(issue => SavedEffectAnswerAdoption(issue)),
  )
  require_saved_effect_answer(
    self.scope.enter().map_err(issue => SavedEffectAnswerRequestScope(issue)),
  )
  let result = Ok(perform()) catch { issue => Err(issue) }
  let returned = self.scope
    .leave()
    .map_err(issue => {
      NativeLocalSavedEffectAnswerIssue::SavedEffectAnswerRequestScope(issue)
    })
  let restored = returned.bind(_ => {
    journal
    .resume_original_read_after_preparation()
    .map_err(issue => SavedEffectAnswerAdoption(issue))
  })
  match result {
    Ok(value) => {
      require_saved_effect_answer(restored)
      value
    }
    Err(issue) => raise issue
  }
}

///|
fn NativeLocalSavedEffectAnswer::restore(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  original : NativeLocalSavedEffectOriginal,
  runtime : NativeLocalPackagedRuntime,
  selected : NativeLocalCheckpointSelection,
  action : NativeLocalEffectCheckpointAction,
  now : Double,
) -> Unit raise {
  let (principal, connection) = original.subjects
  let installation = original.installation
  let record_bytes = installation.store_record_bytes
  guard record_bytes > 0L && record_bytes <= 2147483647L else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(ConfigurationLimit),
    )
  }
  require_saved_effect_answer(
    journal
    .restore_saved_effect_review_in_original_read(
      store,
      selected,
      principal,
      connection,
      installation.namespace_id,
      () => now,
      review => self.review = Some(review),
    )
    .map_err(issue => SavedEffectAnswerAdoption(issue)),
  )
  let review = self.review.unwrap()
  let capacity = require_saved_effect_answer(
    review
    .prepare_saved_approval_capture_in_original_read(
      operation,
      () => now,
      record_bytes.to_int(),
      _ => self.failed = true,
    )
    .map_err(issue => {
      match issue {
        CheckpointObservation(cause) | Restore(cause) =>
          SavedEffectAnswerAdoption(cause)
        BeginRead(cause) | ReturnRead(cause) =>
          SavedEffectAnswerStoreOperation(cause)
      }
    }),
  )
  guard @execution.checked_preparation_add_product(
      limits.retained_bytes,
      limits.execution_bytes,
      1L,
    )
    is Some(initial_bytes) else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(ConfigurationLimit),
    )
  }
  let execution = require_saved_effect_answer(
    journal
    .outside_original_read(() => {
      self.scope.acquire_nonmodel(
        original.physical_domain_bytes.unwrap_or(initial_bytes),
        limits,
        execution_ceiling?=original.physical_domain_bytes,
      )
    })
    .map_err(issue => SavedEffectAnswerAdoption(issue))
    .bind(value => value.map_err(issue => SavedEffectAnswerRequestScope(issue))),
  )
  require_saved_effect_answer(
    review
    .prepare_saved_effect_file_entry_in_original_read()
    .map_err(issue => SavedEffectAnswerResume(issue)),
  )
  let ready = require_saved_effect_answer(
    journal
    .prepare_saved_effect_file_work_in_original_read(execution, capacity, work => {
      self.application = Some(work)
    })
    .map_err(issue => SavedEffectAnswerEntry(issue)),
  )
  guard ready && self.application is Some(work) else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(OriginalResourceScopePending),
    )
  }
  let verify = match original.file_writes {
    Some((_, verify)) => verify
    None => {
      let source = require_saved_effect_answer(
        journal
        .adopted_sdk_source_in_original_read()
        .map_err(issue => SavedEffectAnswerAdoption(issue)),
      )
      if source.bind(value => value.source) is Some(DeclaredFile(declared)) {
        require_saved_effect_answer(
          self.file
          .prepare_declarations(
            journal,
            declared,
            principal,
            (retained, executing) => {
              journal.fund_saved_result_read_metadata(retained, executing)
            },
            effect_runtime=Some(runtime),
          )
          .map_err(_ => SavedEffectAnswerAdoption(ConfigurationLimit)),
        )
        |> ignore
      }
      self.file
      .declared_sources()
      .map(source => subject => source.verify_request_value_policy(subject))
    }
  }
  self.in_business(journal, () => {
    require_saved_effect_answer(
      work
      .construct_saved_approval(
        review,
        record_bytes.to_int(),
        action,
        () => !self.failed,
        _ => self.failed = true,
        verify_request_value_policy=verify,
      )
      .map_err(issue => SavedEffectAnswerAdoption(issue)),
    )
  })
}

///|
fn NativeLocalSavedEffectAnswer::finish(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  original : NativeLocalSavedEffectOriginal,
  now : Double,
) -> NativeClientSavedRunState raise {
  guard self.continuation is Some(continuation) &&
    self.application is Some(work) &&
    self.scope.retained_execution() is Some(execution) &&
    store.retained_data_current() is Ok(_) &&
    journal.check_current_in_original_read() is Ok(_) &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(CustodyLost),
    )
  }
  let rows = []
  let physical = match original.file_writes {
    Some((writes, _)) =>
      continuation.prepare_saved_effect_file_rows_in_original_read(writes, rows)
    None =>
      continuation.prepare_adopted_file_effect_rows_in_original_read(
        self.file,
        rows,
      )
  }
  if physical is Some((physical, raw)) {
    let capacity = saved_effect_file_application_capacity(
      rows.length(),
      physical,
      0L,
    ).unwrap_or_else(() => {
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerAdoption(ConfigurationLimit),
      )
    })
    work.apply_in_original_read(
      journal,
      continuation,
      capacity,
      raw,
      execution,
      operation,
      rows,
      action => self.in_business(journal, action),
      () => !self.failed,
      _ => self.failed = true,
    ) catch {
      SavedEffectApplicationAdmission(issue) =>
        raise NativeLocalSavedEffectAnswerStop(
          SavedEffectAnswerApplication(issue),
        )
      issue => raise issue
    }
  }
  continuation.publish_completed_file_effect_in_original_read(
    operation,
    store,
    work,
    original.run_file,
    original.installation.result_payload_bytes,
    () => at,
    publisher => self._retained_publisher = Some(publisher),
    service => self._retained_publication_service = Some(service),
    _ => self.failed = true,
    original.observe_publication,
    sdk_policy?=original.policy,
  ) catch {
    FileEffectSaveCancelled(publisher) =>
      continuation
      .retain_cancelled_file_save_in_original_read(publisher, at)
      .map_err(_ => {
        NativeLocalSavedEffectAnswerIssue::SavedEffectAnswerAdoption(
          TransactionUnknown,
        )
      })
      |> require_saved_effect_answer
    FileEffectCommitFailed(issue) =>
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerPublication(Service(issue)),
      )
    FileEffectServiceFailed(issue) | FileEffectSettlementFailed(issue) =>
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerPublication(issue),
      )
    FileEffectPublisherUnavailable(issue) =>
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerPublication(Publisher(issue)),
      )
    FileEffectOutputFailed(issue) =>
      raise NativeLocalSavedEffectAnswerStop(SavedEffectAnswerOutput(issue))
    FileEffectReceiptUnavailable(issue) =>
      raise NativeLocalSavedEffectAnswerStop(SavedEffectAnswerCompletion(issue))
    issue => raise issue
  }
}

///|
pub(all) enum NativeLocalSavedEffectAnswerResult {
  SavedEffectAnswered(String)
  SavedEffectReviewerRejected
}

///|
priv enum NativeLocalSavedEffectActionOutcome {
  AnsweredEffectState(String)
  AnsweredEffectSignature(String)
  RefusedEffectSignature
  ReconciledEffectState(NativeClientSavedRunState)
}

///|
fn NativeLocalSavedEffectAnswer::perform_action(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  original : NativeLocalSavedEffectOriginal,
  selected : NativeLocalCheckpointSelection,
  action : NativeLocalEffectCheckpointAction,
  now : Double,
  may_have_answered~ : Ref[Bool]? = None,
  configured_reviewer~ : (String, () -> Bytes?)? = None,
) -> Result[
  NativeLocalSavedEffectActionOutcome,
  NativeLocalSavedEffectAnswerIssue,
] {
  try {
    self.restore(
      limits, journal, operation, store, original, runtime, selected, action, now,
    )
    if configured_reviewer is Some((principal, account)) {
      let scope = @host.client_request_authority_scope_cid(selected.request())
      guard account() is Some(wire) &&
        journal.configured_checkpoint_resolution_current(principal, scope, wire) else {
        return Err(SavedEffectAnswerAdoption(Journal(AuthorizationDenied)))
      }
    }
    let signed = Ref(None)
    if may_have_answered is Some(flag) {
      flag.val = true
    }
    let reply = match
      self.review
      .unwrap()
      .resolve_configured_effect_in_original_read(
        operation,
        action,
        "host.json",
        () => now,
        continuation => self.continuation = Some(continuation),
        _ => self.failed = true,
        retain_record?=if action is SignedResolution(_, _) {
          Some(record => {
            signed.val = record.signed_effect_checkpoint_reply(
              selected.checkpoint_cid(),
            )
          })
        } else {
          None
        },
        resume_pending=true,
      ) {
      Ok(value) => value
      Err(Resolution(SavedResolutionEncoding | SavedResolutionReviewer(_))) if action
        is SignedResolution(_, _) => return Ok(RefusedEffectSignature)
      Err(Observation(issue) | Restoration(issue)) =>
        return Err(SavedEffectAnswerAdoption(issue))
      Err(JournalEntry(issue)) =>
        return Err(SavedEffectAnswerStoreOperation(issue))
      Err(Resolution(issue)) if !(action is SignedResolution(_, _)) =>
        return Err(SavedEffectAnswerSigning(issue))
      Err(JournalReturn | Resolution(_) | StateUnavailable) =>
        return Err(SavedEffectAnswerAdoption(TransactionUnknown))
    }
    if action is Reconcile {
      guard reply is None && self.continuation is Some(continuation) else {
        return Err(SavedEffectAnswerAdoption(CustodyLost))
      }
      if !continuation.settlement_only {
        return Ok(
          ReconciledEffectState(
            self.finish(journal, operation, store, original, now),
          ),
        )
      }
      guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
        return Err(SavedEffectAnswerAdoption(CustodyLost))
      }
      return continuation
        .settle_original_file_effect_in_original_read(
          operation,
          store,
          original.run_file,
          at,
          publisher => self._retained_publisher = Some(publisher),
          sdk_policy?=original.policy,
        )
        .map(state => ReconciledEffectState(state))
        .map_err(_ => SavedEffectAnswerAdoption(TransactionUnknown))
    }
    guard reply is Some(state) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    if action is SignedResolution(_, _) {
      guard signed.val is Some(wire) else {
        return Err(SavedEffectAnswerAdoption(CustodyLost))
      }
      if self.continuation is Some(_) {
        self.finish(journal, operation, store, original, now) |> ignore
      }
      return Ok(AnsweredEffectSignature(wire))
    }
    if self.continuation is Some(_) {
      return Ok(
        AnsweredEffectState(
          self.finish(journal, operation, store, original, now).wire(),
        ),
      )
    }
    Ok(AnsweredEffectState(state))
  } catch {
    NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
}

///|
/// Answer a selected Checkpoint using the existing Host-configured signer.
pub fn NativeLocalSavedEffectAnswer::configured_action(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  original : NativeLocalSavedEffectOriginal,
  selected : NativeLocalCheckpointSelection,
  action : NativeLocalEffectCheckpointAction,
  now : Double,
) -> Result[String, NativeLocalSavedEffectAnswerIssue] {
  guard !(action is SignedResolution(_, _)) else {
    return Err(SavedEffectAnswerAdoption(InvalidInput))
  }
  self
  .perform_action(
    limits, journal, operation, store, runtime, original, selected, action, now,
  )
  .bind(result => {
    match result {
      AnsweredEffectState(wire) => Ok(wire)
      ReconciledEffectState(state) => Ok(state.wire())
      _ => Err(SavedEffectAnswerAdoption(CustodyLost))
    }
  })
}

///|
pub fn NativeLocalSavedEffectAnswer::resolve(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  selected : NativeLocalCheckpointSelection,
  resolution_wire : String,
  approval_wire : String?,
  now : Double,
  may_have_answered : Ref[Bool],
  configured_reviewer~ : (String, () -> Bytes?)? = None,
) -> Result[
  NativeLocalSavedEffectAnswerResult,
  NativeLocalSavedEffectAnswerIssue,
] {
  self
  .perform_action(
    limits,
    journal,
    operation,
    store,
    runtime,
    adopted_saved_effect_original(policy, installation),
    selected,
    SignedResolution(resolution_wire, approval_wire),
    now,
    may_have_answered=Some(may_have_answered),
    configured_reviewer~,
  )
  .bind(result => {
    match result {
      AnsweredEffectSignature(wire) => Ok(SavedEffectAnswered(wire))
      RefusedEffectSignature => Ok(SavedEffectReviewerRejected)
      _ => Err(SavedEffectAnswerAdoption(CustodyLost))
    }
  })
}

///|
/// Borrow the same saved approval and original signing use without committing an answer.
pub fn NativeLocalSavedEffectAnswer::sign(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  selected : NativeLocalCheckpointSelection,
  approve : Bool,
  now : Double,
) -> Result[(String, String), NativeLocalSavedEffectAnswerIssue] {
  try {
    let action = if approve { Approve } else { Reject }
    self.restore(
      limits,
      journal,
      operation,
      store,
      adopted_saved_effect_original(policy, installation),
      runtime,
      selected,
      action,
      now,
    )
    self.review
    .unwrap()
    .local_effect_answer_candidate_in_original_read(
      operation,
      if approve {
        "approve"
      } else {
        "reject"
      },
      now,
      _ => self.failed = true,
    )
    .map_err(issue => {
      match issue {
        Observation(cause) | Restoration(cause) =>
          SavedEffectAnswerAdoption(cause)
        JournalEntry(cause) => SavedEffectAnswerStoreOperation(cause)
        Resolution(cause) => SavedEffectAnswerSigning(cause)
        JournalReturn | StateUnavailable =>
          SavedEffectAnswerAdoption(TransactionUnknown)
      }
    })
  } catch {
    NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
}

///|
/// Reconcile an earlier approval using only its retained responses and Result.
pub fn NativeLocalSavedEffectAnswer::reconcile(
  self : Self,
  limits : @resources.LedgerLimits,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  selected : NativeLocalCheckpointSelection,
  now : Double,
  configured_reviewer~ : (String, () -> Bytes?)? = None,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectAnswerIssue] {
  self
  .perform_action(
    limits,
    journal,
    operation,
    store,
    runtime,
    adopted_saved_effect_original(policy, installation),
    selected,
    Reconcile,
    now,
    configured_reviewer~,
  )
  .bind(result => {
    match result {
      ReconciledEffectState(state) => Ok(state)
      _ => Err(SavedEffectAnswerAdoption(CustodyLost))
    }
  })
}

///|
pub fn NativeLocalSavedEffectAnswer::return_effect_children(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store?,
  operation : NativeLocalStoreOperation?,
) -> Result[Unit, NativeLocalSavedEffectAnswerIssue] {
  let returned = journal.with_original_read(_ => {
    try {
      if self.application is Some(work) {
        if work.response_pending is Some(_) {
          guard operation is Some(owner) else {
            return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
          }
          match work.return_pending_file_response(owner) {
            Ok(_) => ()
            Err(Journal(issue)) =>
              return Err(SavedEffectAnswerStoreOperation(issue))
            Err(_) => return Err(SavedEffectAnswerAdoption(TransactionUnknown))
          }
        }
        if work.publication is Some(saved) {
          guard store is Some(store) && saved.close(store) is Ok(_) else {
            return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
          }
          work.publication = None
        }
        if work.ledger is Some(_) {
          self.in_business(journal, () => {
            guard work.finish_business_children() is Ok(_) else {
              raise NativeLocalSavedEffectAnswerStop(
                SavedEffectAnswerAdoption(OriginalResourceScopePending),
              )
            }
          })
        }
      }
      self.file.retire_declarations()
      if self.continuation is Some(continuation) {
        continuation.retire_read_aliases()
        self.continuation = None
      }
      if self.review is Some(review) {
        review.retire_read_aliases()
        self.review = None
      }
      self._retained_publisher = None
      self._retained_publication_service = None
      Ok(())
    } catch {
      NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
      _ => Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
    }
  })
  returned
  .map_err(issue => SavedEffectAnswerAdoption(issue))
  .bind(value => value)
}

///|
pub fn NativeLocalSavedEffectAnswer::close_after_store(
  self : Self,
) -> Result[Unit, NativeLocalSavedEffectAnswerIssue] {
  if self.application is Some(work) {
    if !work.retire_after_store_return() {
      return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
    }
    self.application = None
  }
  self.scope.close().map_err(issue => SavedEffectAnswerRequestScope(issue))
}
