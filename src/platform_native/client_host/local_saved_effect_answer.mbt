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
pub(all) enum NativeLocalSavedEffectAnswerIssue {
  SavedEffectAnswerAdoption(NativeLocalAdoptionIssue)
  SavedEffectAnswerRequestScope(@arena.InstalledLocalRequestScopeIssue)
  SavedEffectAnswerStoreOperation(NativeLocalStoreOperationIssue)
  SavedEffectAnswerSigning(NativeLocalSavedEffectResolutionIssue)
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
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  runtime : NativeLocalPackagedRuntime,
  selected : NativeLocalCheckpointSelection,
  action : NativeLocalEffectCheckpointAction,
  now : Double,
) -> Unit raise {
  let (principal, connection) = policy.subjects()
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
      self.scope.acquire_nonmodel(initial_bytes, limits)
    })
    .map_err(issue => SavedEffectAnswerAdoption(issue))
    .bind(value => value.map_err(issue => SavedEffectAnswerRequestScope(issue))),
  )
  guard review.prepare_saved_effect_file_entry_in_original_read() is Ok(_) &&
    journal.prepare_saved_effect_file_work_in_original_read(
      execution,
      capacity,
      work => self.application = Some(work),
    )
    is Ok(true) &&
    self.application is Some(work) else {
    raise NativeLocalSavedEffectAnswerStop(
      SavedEffectAnswerAdoption(OriginalResourceScopePending),
    )
  }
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
  self.in_business(journal, () => {
    require_saved_effect_answer(
      work
      .construct_saved_approval(
        review,
        record_bytes.to_int(),
        action,
        () => !self.failed,
        _ => self.failed = true,
        verify_request_value_policy=self.file
          .declared_sources()
          .map(source => subject => source.verify_request_value_policy(subject)),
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
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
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
  if continuation.prepare_adopted_file_effect_rows_in_original_read(
      self.file,
      rows,
    )
    is Some((physical, raw)) {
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
    )
  }
  continuation.publish_completed_file_effect_in_original_read(
    operation,
    store,
    work,
    policy.run_installation_name(),
    installation.result_payload_bytes,
    () => at,
    publisher => self._retained_publisher = Some(publisher),
    service => self._retained_publication_service = Some(service),
    _ => self.failed = true,
    _ => (),
    sdk_policy=policy,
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
    issue => raise issue
  }
}

///|
pub(all) enum NativeLocalSavedEffectAnswerResult {
  SavedEffectAnswered(String)
  SavedEffectReviewerRejected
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
  let action = SignedResolution(resolution_wire, approval_wire)
  try {
    self.restore(
      limits, journal, operation, store, policy, installation, runtime, selected,
      action, now,
    )
    if configured_reviewer is Some((principal, account)) {
      let scope = @host.client_request_authority_scope_cid(selected.request())
      guard account() is Some(wire) &&
        journal.configured_checkpoint_resolution_current(principal, scope, wire) else {
        raise NativeLocalSavedEffectAnswerStop(
          SavedEffectAnswerAdoption(Journal(AuthorizationDenied)),
        )
      }
    }
    let accepted = Ref(None)
    may_have_answered.val = true
    let resolved = self.review
      .unwrap()
      .resolve_configured_effect_in_original_read(
        operation,
        action,
        "host.json",
        () => now,
        continuation => self.continuation = Some(continuation),
        _ => self.failed = true,
        retain_record=record => {
          accepted.val = record.signed_effect_checkpoint_reply(
            selected.checkpoint_cid(),
          )
        },
      )
    match resolved {
      Ok(Some(_)) => ()
      Ok(None) =>
        raise NativeLocalSavedEffectAnswerStop(
          SavedEffectAnswerAdoption(CustodyLost),
        )
      Err(Resolution(SavedResolutionEncoding | SavedResolutionReviewer(_))) =>
        return Ok(SavedEffectReviewerRejected)
      Err(Observation(issue)) | Err(Restoration(issue)) =>
        raise NativeLocalSavedEffectAnswerStop(SavedEffectAnswerAdoption(issue))
      Err(JournalEntry(issue)) =>
        raise NativeLocalSavedEffectAnswerStop(
          SavedEffectAnswerStoreOperation(issue),
        )
      Err(JournalReturn | Resolution(_) | StateUnavailable) =>
        raise NativeLocalSavedEffectAnswerStop(
          SavedEffectAnswerAdoption(TransactionUnknown),
        )
    }
    let wire = accepted.val.unwrap_or_else(() => {
      raise NativeLocalSavedEffectAnswerStop(
        SavedEffectAnswerAdoption(CustodyLost),
      )
    })
    if self.continuation is Some(_) {
      self.finish(journal, operation, store, policy, installation, now)
      |> ignore
    }
    Ok(SavedEffectAnswered(wire))
  } catch {
    NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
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
      limits, journal, operation, store, policy, installation, runtime, selected,
      action, now,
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
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectAnswerIssue] {
  try {
    self.restore(
      limits,
      journal,
      operation,
      store,
      policy,
      installation,
      runtime,
      selected,
      Reconcile,
      now,
    )
    let restored = self.review
      .unwrap()
      .resolve_configured_effect_in_original_read(
        operation,
        Reconcile,
        "host.json",
        () => now,
        continuation => self.continuation = Some(continuation),
        _ => self.failed = true,
        resume_pending=true,
      )
    match restored {
      Ok(None) => ()
      Ok(Some(_)) => return Err(SavedEffectAnswerAdoption(CustodyLost))
      Err(Observation(issue) | Restoration(issue)) =>
        return Err(SavedEffectAnswerAdoption(issue))
      Err(JournalEntry(issue)) =>
        return Err(SavedEffectAnswerStoreOperation(issue))
      Err(JournalReturn | Resolution(_) | StateUnavailable) =>
        return Err(SavedEffectAnswerAdoption(TransactionUnknown))
    }
    guard self.continuation is Some(continuation) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    if !continuation.settlement_only {
      return Ok(
        self.finish(journal, operation, store, policy, installation, now),
      )
    }
    guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    continuation
    .settle_original_file_effect_in_original_read(
      operation,
      store,
      policy.run_installation_name(),
      at,
      publisher => self._retained_publisher = Some(publisher),
      sdk_policy=policy,
    )
    .map_err(_ => SavedEffectAnswerAdoption(TransactionUnknown))
  } catch {
    NativeLocalSavedEffectAnswerStop(issue) => Err(issue)
    _ => Err(SavedEffectAnswerAdoption(TransactionUnknown))
  }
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
