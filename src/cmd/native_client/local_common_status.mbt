///|
type LocalCommonStatusIssue = @run_host.ClientStatusIssue[
  @local_host.NativeClientStatusCause,
]

///|
priv struct LocalCommonStatusSelection {
  original : @local_host.NativeClientOriginalRunSelection
  reference : Json
  namespace_id : String
  authority : @local_host.NativeLocalPolicyAuthority
}

///|
// Keep each synchronous Native request inside its original HostRead. Common
// sees the result only after return. The command owns any unsettled child.
fn[T] LocalCommandPreparationOriginal::status_read_scope(
  self : Self,
  operation : (
    @local_host.NativeLocalHostConnection,
    @local_host.NativeLocalJournalCapture,
  ) -> Result[T, LocalCommonStatusIssue],
) -> Result[T, LocalCommonStatusIssue] {
  guard self.command_journal() is Some(capture) else {
    return Err(@run_host.StatusOriginalUnavailable)
  }
  self
  .with_command_journal_read(capture, operation)
  .map_err(issue => {
    @run_host.StatusJournalFailure(@local_host.StatusAdoption(issue))
  })
  .bind(value => value)
}

///|
fn LocalCommandPreparationOriginal::select_common_status(
  self : Self,
  configuration : LocalCommandConfiguration,
  input_root : String,
  child : @argparse.Matches,
  command_failure : Ref[String?],
) -> Result[LocalCommonStatusSelection, LocalCommonStatusIssue] {
  let settings = configuration.settings
  self.status_read_scope((_, capture) => {
    try {
      let authority = match
        capture.admit_run_read_in_original_read(
          settings.principal,
          settings.connection,
        ) {
        Ok(value) => value
        Err(RunReadUnavailable) =>
          return Err(@run_host.StatusOriginalUnavailable)
        Err(RunReadDenied) => return Err(@run_host.StatusAccessDenied)
        Err(RunReadScope(issue)) =>
          return Err(
            @run_host.StatusJournalFailure(@local_host.StatusAdoption(issue)),
          )
      }
      let scope = authority.run_read_scope()
      let target = match optional(child, "run-id") {
        Some(id) => {
          if id.is_empty() ||
            optional(child, "ref-file") is Some(_) ||
            optional(child, "submission-ref-file") is Some(_) {
            stop("InvalidLocalStatusSelection")
          }
          @local_host.ReadRunId(id)
        }
        None => {
          let submitted = @local_host.admit_native_client_submission_reference(
            text_file(input_root, required(child, "submission-ref-file"), 4096L),
          ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
          local_host_result(capture.check_current_in_original_read()) |> ignore
          @local_host.ReadSubmissionReference(submitted)
        }
      }
      let original = local_host_result(
        capture.select_saved_run_original_in_original_read(authority, target),
      )
      let original = match original {
        Ok(value) => value
        Err(issue) =>
          return Err(
            @run_host.StatusJournalFailure(@local_host.StatusSavedState(issue)),
          )
      }
      let reference = local_original_run_reference(original.definition(), scope)
      if local_status_uses_reference_files(child) {
        ignore(local_require_same_run_reference(input_root, child, reference))
      }
      guard reference is Object(fields) &&
        json_text(fields, "namespaceId") is Some(namespace_id) else {
        stop("LocalOriginalRunUnavailable")
      }
      Ok({ original, reference, namespace_id, authority, })
    } catch {
      ClientStop(message) => {
        command_failure.val = Some(message)
        Err(@run_host.StatusOriginalUnavailable)
      }
    }
  })
}

///|
fn local_common_status_failure(
  issue : LocalCommonStatusIssue,
  command_failure : String?,
) -> String {
  match issue {
    StatusAccessDenied => "LocalRunStateReadAuthorizationDenied"
    StatusForeignOriginal => "LocalOriginalRunReferenceMismatch"
    StatusCancelled => "WaitAborted"
    StatusClockFailure(_) => "LocalStatusClockUnavailable"
    StatusCommitUnknown(_) => "LocalRunStateLookupUnknown"
    StatusExecutionFailure(_) => "LocalOriginalRunStateUnavailable"
    StatusJournalFailure(StatusSavedState(issue))
    | StatusObservationFailure(StatusSavedState(issue)) =>
      local_saved_state_issue(issue)
    StatusJournalFailure(StatusAdoption(issue))
    | StatusObservationFailure(StatusAdoption(issue)) => local_host_issue(issue)
    StatusOriginalUnavailable
    | StatusObservationChanged
    | StatusStateFailure(_) =>
      command_failure.unwrap_or("LocalOriginalRunStateUnavailable")
  }
}

///|
async fn LocalCommandPreparationOriginal::read_selected_status(
  self : Self,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  input_root : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  let display = fn(wire : String) -> String raise ClientStop {
    let failure : Ref[String?] = Ref(None)
    match
      self.status_read_scope((_, capture) => {
        Ok(self.display_saved_waiting_run(capture, configuration, wire)) catch {
          ClientStop(message) => {
            failure.val = Some(message)
            Err(@run_host.StatusOriginalUnavailable)
          }
        }
      }) {
      Ok(value) => value
      Err(issue) => stop(local_common_status_failure(issue, failure.val))
    }
  }
  let select = () => {
    let failure : Ref[String?] = Ref(None)
    match self.select_common_status(configuration, input_root, child, failure) {
      Ok(value) => value
      Err(issue) => stop(local_common_status_failure(issue, failure.val))
    }
  }
  let output = try {
    if local_status_watch_options(child) is Some(options) {
      let selected : Ref[LocalCommonStatusSelection?] = Ref(None)
      local_watch_saved_run_status(
        child,
        options,
        () => {
          let original = match selected.val {
            Some(value) => value
            None => {
              let value = select()
              selected.val = Some(value)
              value
            }
          }
          let (sample, _) = self.common_status_sample(
            configuration, runtime, child, original,
          )
          sample
        },
        () => {
          selected.val
          .map(value => self.current_selected_status(value.authority))
          .unwrap_or(true)
        },
        display,
      )
    } else {
      let selected = select()
      let (sample, control) = self.common_status_sample(
        configuration, runtime, child, selected,
      )
      local_render_saved_run_status(
        selected.reference,
        selected.original.reference(),
        sample.wire,
        control,
        child,
        () => self.current_selected_status(selected.authority),
        display,
      )
    }
  } catch {
    ClientStop(message) => {
      self.retain_primary(
        CommandApplication(command_control_copy_text(message)),
      )
      stop(message)
    }
  }
  self.reply_outcome = Some(Ok(output))
  output
}

///|
fn LocalCommandPreparationOriginal::current_selected_status(
  self : Self,
  authority : @local_host.NativeLocalPolicyAuthority,
) -> Bool {
  self
  .status_read_scope((_, capture) => {
    Ok(authority.belongs_to_original_run_read(capture))
  })
  .unwrap_or(false)
}

///|
async fn LocalCommandPreparationOriginal::common_status_sample(
  self : Self,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  child : @argparse.Matches,
  selected : LocalCommonStatusSelection,
) -> (LocalStatusWatchSample, Int64) raise ClientStop {
  let command_failure : Ref[String?] = Ref(None)
  let by_reference = local_status_uses_reference_files(child)
  let store : Ref[@local_store.Store?] = Ref(None)
  let observed : Ref[@local_host.NativeClientStatusEvidence?] = Ref(None)
  let check_store = (evidence : @local_host.NativeClientStatusEvidence) => {
    if store.val is Some(actual) &&
      evidence.check_store(actual, selected.namespace_id) is Err(issue) {
      return Err(
        @run_host.StatusObservationFailure(
          @local_host.StatusSavedState(@local_host.Journal(issue)),
        ),
      )
    }
    Ok(())
  }
  let journal : @run_host.ClientOperationJournal[
    @run_host.ClientStatusReadPurpose[Unit],
    @run_host.ClientSavedStatusOriginal,
    Unit,
    @local_host.NativeClientStatusEvidence,
    Unit,
    @local_host.NativeClientStatusCause,
    LocalCommonStatusIssue,
  ] = {
    read_original: _ => {
      self.status_read_scope((_, capture) => {
        let original = match
          capture.read_saved_submission_original_in_original_read(
            selected.authority,
            selected.original,
            @env.now().to_double(),
          ) {
          Ok(Ok(Some(snapshot))) => snapshot
          Ok(Ok(None)) => return Err(@run_host.StatusOriginalUnavailable)
          Ok(Err(issue)) =>
            return Err(@local_host.native_status_journal_issue(issue))
          Err(issue) =>
            return Err(
              @run_host.StatusJournalFailure(@local_host.StatusAdoption(issue)),
            )
        }
        if observed.val is Some(evidence) && check_store(evidence) is Err(issue) {
          return Err(issue)
        }
        Ok({
          original: { snapshot: original, stopped: None, matched_owner: false, },
          stamp: None,
        })
      })
    },
    compare_exchange: (plan, evidence) => {
      let committed = Ref(None)
      let entered = Ref(false)
      let conflict = Ref(false)
      let returned = self.status_read_scope((_, capture) => {
        guard selected.authority.belongs_to_original_run_read(capture) else {
          return Err(@run_host.StatusForeignOriginal)
        }
        capture
        .write_journal_plan_in_original_read(
          plan,
          () => {
            entered.val = true
            match store.val {
              Some(actual) =>
                evidence.check_store(actual, selected.namespace_id)
              None => Err(@local_host.CustodyLost)
            }
          },
          () => conflict.val = true,
          result => committed.val = Some(result),
        )
        .map_err(issue => {
          match issue {
            @local_host.Journal(original) if !original.requires_transaction_reconciliation() =>
              @local_host.native_status_journal_issue(original)
            Journal(_)
            | InvalidInput
            | ConfigurationLimit
            | Configuration(_)
            | ForeignAccount
            | UninstalledBootstrapProfile
            | CustodyLost
            | SourceChanged
            | AmbiguousInitialization
            | InterruptedInitialization
            | Closed
            | Encoding
            | Crypto(_)
            | Filesystem(_)
            | ReadAcquisitionFailure(_)
            | ReadPending(_, _)
            | WritePending(_, _)
            | Physical(_)
            | PublicationBootstrap(_)
            | Epoch(_)
            | Fenced
            | TransactionUnknown
            | JournalStepFailed(_, _)
            | DatabasePending(_, _)
            | Inspection(_)
            | InstallationReadTransactionFailure(_, _)
            | OriginalResources(_)
            | OriginalResourceScopePending
            | OriginalResourceLeave(_, _)
            | InspectionCleanup(_)
            | InspectionPending(_, _, _) =>
              @run_host.StatusJournalFailure(@local_host.StatusAdoption(issue))
          }
        })
      })
      match (committed.val, returned) {
        (Some(Err(issue)), _) =>
          OutcomeUnknown(
            None,
            Some(@local_host.StatusSavedState(@local_host.Journal(issue))),
          )
        (Some(Ok(_)), Err(StatusJournalFailure(cause))) =>
          OutcomeUnknown(None, Some(cause))
        (Some(Ok(_)), Err(_)) => OutcomeUnknown(None, None)
        (Some(Ok(_)), Ok(_)) => Committed(None)
        (None, Err(issue)) if conflict.val => Conflict(issue)
        (None, Err(issue)) if entered.val => DefinitelyNotCommitted(issue)
        (None, Err(issue)) => Unavailable(issue)
        (None, Ok(_)) => Unavailable(StatusOriginalUnavailable)
      }
    },
    read_attempt: (_, _, _) => Ok(false),
  }
  let observer : @run_host.ClientStatusObservationPort[
    @run_host.ClientSavedSubmissionSnapshot,
    @local_host.NativeClientStatusEvidence,
    @local_host.NativeClientStatusCause,
  ] = {
    // Selection already authorized the original. Each physical read rechecks
    // its capture, including the read after observation or COMMIT.
    authorize: () => Ok(()),
    observe: (_, sample) => {
      self.status_read_scope((host, capture) => {
        let result = try {
          if by_reference {
            let prior = match
              local_host_result(
                capture.restore_status_original_in_original_read(
                  selected.authority,
                  selected.original,
                  sample.to_double(),
                ),
              ) {
              Ok(value) => value
              Err(@local_host.ModelProofRequired) =>
                self.read_model_terminal_observation_state(
                  host,
                  capture,
                  configuration,
                  runtime,
                  selected.authority,
                  selected.original,
                  selected.namespace_id,
                )
              Err(issue) =>
                return Err(
                  @run_host.StatusObservationFailure(
                    @local_host.StatusSavedState(issue),
                  ),
                )
            }
            @local_host.native_status_retained_observation(prior)
          } else {
            let run_file = self.bind_run_observation_runtime(
              host, capture, configuration, runtime,
            )
            let (actual, operation) = self.open_selected_run_observation_store(
              capture,
              configuration,
              run_file,
              selected.namespace_id,
            )
            store.val = Some(actual)
            capture.observe_status_original_in_original_read(
              selected.authority,
              selected.original,
              actual,
              selected.namespace_id,
              operation,
              sample,
            )
          }
        } catch {
          ClientStop(message) => {
            command_failure.val = Some(message)
            return Err(@run_host.StatusOriginalUnavailable)
          }
        }
        if result is Ok(value) {
          observed.val = Some(value.evidence)
        }
        result
      })
    },
    // read_original already checked the Store in the same returned Read.
    current: _ => Ok(()),
    // The command's existing cleanup owns the installed AQLP Store and its
    // descriptors. These observations hold no transaction or payload reader.
    release: _ => Ok(()),
  }
  let clock : @run_host.ClientStatusClock[@local_host.NativeClientStatusCause] = {
    read: source => {
      let sample = match source {
        @run_host.UnixMilliseconds => @env.now().reinterpret_as_int64()
        @run_host.MonotonicMilliseconds => local_status_watch_now_ffi()
      }
      if sample < 0L {
        Err(
          @run_host.StatusClockFailure(
            @local_host.StatusSavedState(@local_host.Unavailable),
          ),
        )
      } else {
        Ok(sample)
      }
    },
  }
  let completed = @run_host.client_status_saved_run(
    journal,
    observer,
    clock,
    (retained, working) => {
      self
      .status_read_scope((_, _) => {
        Ok(self.prepare_host_metadata(retained, working) is Ok(_))
      })
      .unwrap_or(false)
    },
    (_, _) => false,
    retain_unpublished=true,
  )
  let wire = match completed {
    Ok(value) => value
    Err(issue) => stop(local_common_status_failure(issue, command_failure.val))
  }
  guard observed.val is Some(evidence) else {
    stop("LocalOriginalRunStateUnavailable")
  }
  let prior = evidence.prior()
  (
    { wire, original_checkpoint: prior.is_original_checkpoint(), },
    prior.control_revision(),
  )
}
