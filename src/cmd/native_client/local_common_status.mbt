///|
type LocalCommonStatusIssue = @run_host.ClientStatusIssue[
  @local_host.NativeClientStatusCause,
]

///|
priv struct LocalCommonStatusSelection {
  original : @local_host.NativeClientOriginalRunSelection
  reference : Json
  namespace_id : String
  scope : String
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
  guard !self.closing &&
    !self.closed &&
    !self.phase_open &&
    !self.journal_read_open &&
    self.primary is None &&
    self.reply_outcome is None &&
    self.journal is Some(capture) else {
    return Err(@run_host.StatusOriginalUnavailable)
  }
  capture
  .with_original_read(host => {
    self.journal_read_open = true
    defer {
      self.journal_read_open = false
    }
    let result = operation(host, capture)
    if self.host is Some(physical) &&
      self.read_domain is Some(domain) &&
      !self.read_inventory_recorded {
      self.read_inventory_recorded = self.record_domain_inventory(
        physical, domain, 4,
      )
    }
    result
  })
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
      let scope = local_host_result(
        capture.authority_scope_cid_in_original_read(
          settings.principal,
          settings.connection,
        ),
      )
      if !local_captured_run_operation_allowed(capture, settings, scope, "read") {
        return Err(@run_host.StatusAccessDenied)
      }
      let original = match optional(child, "run-id") {
        Some(id) => {
          if id.is_empty() ||
            optional(child, "ref-file") is Some(_) ||
            optional(child, "submission-ref-file") is Some(_) {
            stop("InvalidLocalStatusSelection")
          }
          local_host_result(
            capture.lookup_submitted_run_original_by_id_in_original_read(
              settings.principal,
              settings.connection,
              id,
            ),
          )
        }
        None => {
          let submitted = @local_host.admit_native_client_submission_reference(
            text_file(input_root, required(child, "submission-ref-file"), 4096L),
          ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
          local_host_result(
            capture.lookup_submitted_run_original_by_reference_in_original_read(
              settings.principal,
              settings.connection,
              scope,
              submitted,
            ),
          )
        }
      }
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
      Ok({ original, reference, namespace_id, scope, })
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
    StatusJournalFailure(StatusSavedState(issue))
    | StatusObservationFailure(StatusSavedState(issue)) =>
      local_saved_state_issue(issue)
    StatusJournalFailure(StatusAdoption(issue))
    | StatusObservationFailure(StatusAdoption(issue)) => local_host_issue(issue)
    _ => command_failure.unwrap_or("LocalOriginalRunStateUnavailable")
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
  let settings = configuration.settings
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
  let output = try {
    if local_status_watch_options(child) is Some(options) {
      let scope = match
        self.status_read_scope((_, capture) => {
          capture
          .authority_scope_cid_in_original_read(
            settings.principal,
            settings.connection,
          )
          .map_err(issue => {
            @run_host.StatusJournalFailure(@local_host.StatusAdoption(issue))
          })
        }) {
        Ok(scope) => scope
        Err(issue) => stop(local_common_status_failure(issue, None))
      }
      local_watch_saved_run_status(
        child,
        options,
        () => {
          let (_, sample, _) = self.common_status_sample(
            configuration, runtime, input_root, child,
          )
          sample
        },
        () => self.current_selected_status(settings, scope),
        display,
      )
    } else {
      let (selected, sample, control) = self.common_status_sample(
        configuration, runtime, input_root, child,
      )
      local_render_saved_run_status(
        selected.reference,
        selected.original.reference(),
        sample.wire,
        control,
        child,
        () => self.current_selected_status(settings, selected.scope),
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
  settings : LocalHostSettings,
  scope : String,
) -> Bool {
  self
  .status_read_scope((_, capture) => {
    Ok(local_captured_run_operation_allowed(capture, settings, scope, "read"))
  })
  .unwrap_or(false)
}

///|
async fn LocalCommandPreparationOriginal::common_status_sample(
  self : Self,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  input_root : String,
  child : @argparse.Matches,
) -> (LocalCommonStatusSelection, LocalStatusWatchSample, Int64) raise ClientStop {
  let settings = configuration.settings
  let command_failure : Ref[String?] = Ref(None)
  let selected = match
    self.select_common_status(configuration, input_root, child, command_failure) {
    Ok(value) => value
    Err(issue) => stop(local_common_status_failure(issue, command_failure.val))
  }
  let by_reference = local_status_uses_reference_files(child)
  let store : Ref[@local_store.Store?] = Ref(None)
  let observed_prior : Ref[@local_host.NativeClientSavedRunState?] = Ref(None)
  let journal : @run_host.ClientStatusJournalPort[
    LocalCommonStatusSelection,
    @run_host.ClientSavedSubmissionSnapshot,
    @local_host.NativeClientStatusEvidence,
    @run_host.ClientStatusRowWrite,
    Unit,
    @local_host.NativeClientStatusCause,
  ] = {
    read_original: selected => {
      self.status_read_scope((_, capture) => {
        capture.read_status_original_in_original_read(
          settings.principal,
          settings.connection,
          selected.original,
          @env.now().to_double(),
        )
      })
    },
    compare_exchange: (selected, plan) => {
      let issued : Ref[
        @run_host.ClientStatusCommitObservation[
          Unit,
          @local_host.NativeClientStatusCause,
        ]?,
      ] = Ref(None)
      let result = self.status_read_scope((_, capture) => {
        let write = capture.write_status_original_in_original_read(
          settings.principal,
          settings.connection,
          selected.original,
          plan.change.guards,
          plan.change.mutations,
          () => {
            match store.val {
              Some(actual) =>
                plan.evidence.check_store(actual, selected.namespace_id)
              None => Err(@local_host.CustodyLost)
            }
          },
        )
        if write is Ok(report) {
          issued.val = Some(report)
        }
        write
      })
      match (result, issued.val) {
        (Err(StatusJournalFailure(cause)), Some(report)) =>
          Ok({
            ..report,
            reply: @run_host.ScopeUnavailable,
            cause: Some(report.cause.unwrap_or(cause)),
          })
        _ => result
      }
    },
    read_attempt: (_, _) => Ok(@run_host.StatusAttemptUnproven),
  }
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
  let observer : @run_host.ClientStatusObservationPort[
    LocalCommonStatusSelection,
    @run_host.ClientSavedSubmissionSnapshot,
    @local_host.NativeClientStatusEvidence,
    @local_host.NativeClientStatusCause,
  ] = {
    authorize: selected => {
      self.status_read_scope((_, capture) => {
        if local_captured_run_operation_allowed(
            capture,
            settings,
            selected.scope,
            "read",
          ) {
          Ok(())
        } else {
          Err(@run_host.StatusAccessDenied)
        }
      })
    },
    observe: (selected, _, sample) => {
      self.status_read_scope((host, capture) => {
        let observed = try {
          if by_reference {
            let prior = match
              local_host_result(
                capture.lookup_submitted_run_state_for_original_in_original_read(
                  settings.principal,
                  settings.connection,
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
              settings.principal,
              settings.connection,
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
        if observed is Ok(value) {
          observed_prior.val = Some(value.evidence.prior())
        }
        observed
      })
    },
    current: (selected, evidence) => {
      self.status_read_scope((_, capture) => {
        if !local_captured_run_operation_allowed(
            capture,
            settings,
            selected.scope,
            "read",
          ) {
          return Err(@run_host.StatusAccessDenied)
        }
        check_store(evidence)
      })
    },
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
    selected,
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
    retain_unpublished=true,
  ) catch {
    _ => stop("LocalOriginalRunStateUnavailable")
  }
  let wire = match completed {
    Ok(value) => value
    Err(issue) => stop(local_common_status_failure(issue, command_failure.val))
  }
  guard observed_prior.val is Some(prior) else {
    stop("LocalOriginalRunStateUnavailable")
  }
  (
    selected,
    { wire, original_checkpoint: prior.is_original_checkpoint(), },
    prior.control_revision(),
  )
}
