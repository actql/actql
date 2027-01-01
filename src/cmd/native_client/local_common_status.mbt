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
  revision : Int64?
  durability : @run_host.ClientJournalDurability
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
fn select_common_status_in_original_read(
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
  command_failure : Ref[String?],
  admitted_reference~ : Json? = None,
  admitted_checkpoint~ : @local_host.NativeLocalCheckpointSelection? = None,
) -> Result[LocalCommonStatusSelection, LocalCommonStatusIssue] {
  let settings = configuration.settings
  guard capture.journal_durability() is Some(durability) else {
    return Err(@run_host.StatusOriginalUnavailable)
  }
  try {
    let authority = match
      capture.admit_run_read_in_original_read(
        settings.principal,
        settings.connection,
      ) {
      Ok(value) => value
      Err(RunReadUnavailable) => return Err(@run_host.StatusOriginalUnavailable)
      Err(RunReadDenied) => return Err(@run_host.StatusAccessDenied)
      Err(RunReadScope(issue)) =>
        return Err(
          @run_host.StatusJournalFailure(@local_host.StatusAdoption(issue)),
        )
    }
    let scope = authority.run_read_scope()
    // A reobservation already has the exact authenticated reference even
    // when the first status selected it by Run ID or Submission reference.
    if admitted_reference is Some(_) || operation != "status" {
      let reference = match admitted_reference {
        Some(reference) => reference
        None => json_file(input_root, required(child, "ref-file"), 8192L)
      }
      guard wire_run_ref_shape(reference) &&
        reference is Object(fields) &&
        json_text(fields, "namespaceId") is Some(namespace_id) &&
        json_text(fields, "authorityScopeCid") is Some(requested_scope) &&
        json_text(fields, "runDefinitionCid") is Some(definition_cid) else {
        stop("LocalOriginalRunReferenceMismatch")
      }
      let selected = match configuration.adopted_sdk() {
        Some(adopted) =>
          capture.lookup_retained_sdk_run_in_original_read(
            adopted.policy,
            namespace_id,
            requested_scope,
            definition_cid,
          )
        None =>
          capture.lookup_retained_local_run_in_original_read(
            authority, namespace_id, requested_scope, definition_cid,
          )
      }
      let (original, revision) = match selected {
        Ok(value) => value
        Err(Journal(ForeignRun)) => return Err(@run_host.StatusForeignOriginal)
        Err(Journal(AuthorizationDenied)) =>
          return Err(@run_host.StatusAccessDenied)
        Err(issue) =>
          return Err(
            @run_host.StatusJournalFailure(@local_host.StatusAdoption(issue)),
          )
      }
      return Ok({
        original,
        reference,
        namespace_id,
        authority,
        revision: Some(revision),
        durability,
      })
    }
    let target = match admitted_checkpoint {
      Some(checkpoint) =>
        @local_host.ReadSubmissionReference(checkpoint.reference())
      None =>
        match optional(child, "run-id") {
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
              text_file(
                input_root,
                required(child, "submission-ref-file"),
                4096L,
              ),
            ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
            local_host_result(capture.check_current_in_original_read())
            |> ignore
            @local_host.ReadSubmissionReference(submitted)
          }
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
    if admitted_checkpoint is Some(checkpoint) {
      if original.request() != checkpoint.request() ||
        @publication.publication_contract_identity(original.definition()) !=
        checkpoint.run_definition_cid() {
        return Err(@run_host.StatusForeignOriginal)
      }
    } else if local_status_uses_reference_files(child) {
      ignore(local_require_same_run_reference(input_root, child, reference))
    }
    guard reference is Object(fields) &&
      json_text(fields, "namespaceId") is Some(namespace_id) else {
      stop("LocalOriginalRunUnavailable")
    }
    Ok({
      original,
      reference,
      namespace_id,
      authority,
      revision: None,
      durability,
    })
  } catch {
    ClientStop(message) => {
      command_failure.val = Some(message)
      Err(@run_host.StatusOriginalUnavailable)
    }
  }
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
  operation : String,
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
    match
      self.status_read_scope((_, capture) => {
        select_common_status_in_original_read(
          capture, configuration, input_root, operation, child, failure,
        )
      }) {
      Ok(value) => value
      Err(issue) => stop(local_common_status_failure(issue, failure.val))
    }
  }
  let output = try {
    let options = if operation == "wait" {
      match optional(child, "until") {
        None | Some("terminal") => ()
        Some(_) => stop("InvalidWaitCondition")
      }
      Some({ watch: true, final_only: false, timeout_ms: 30000L, })
    } else {
      local_status_watch_options(child)
    }
    if operation == "attach" {
      let selected = self.complete_observed_model(
        configuration,
        select(),
        input_root,
        operation,
        child,
      )
      guard selected.revision is Some(revision) else {
        stop("LocalOriginalRunUnavailable")
      }
      let reply = @run_host.client_run_admission(
        selected.namespace_id,
        @run_host.client_request_authority_scope_cid(
          selected.original.request(),
        ),
        @publication.publication_contract_identity(
          selected.original.definition(),
        ),
        revision,
        durability=selected.durability,
      ).unwrap_or_else(() => stop("LocalOriginalRunUnavailable"))
      encode_request_json(reply, 8192)
    } else if options is Some(options) {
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
          let observed = self.complete_observed_model(
            configuration, original, input_root, operation, child,
          )
          selected.val = Some(observed)
          let (sample, _) = self.common_status_sample(
            configuration,
            runtime,
            observed,
            by_reference=local_status_uses_reference_files(child),
          )
          sample
        },
        () => {
          selected.val
          .map(value => self.current_selected_status(value.authority))
          .unwrap_or(true)
        },
        display,
        wait_reply=operation == "wait",
        since=if operation == "wait" {
          native_wait_revision(child)
        } else {
          None
        },
      )
    } else {
      let selected = self.complete_observed_model(
        configuration,
        select(),
        input_root,
        operation,
        child,
      )
      let (sample, control) = self.common_status_sample(
        configuration,
        runtime,
        selected,
        by_reference=local_status_uses_reference_files(child),
      )
      local_render_saved_run_status(
        selected.reference,
        selected.original.reference(),
        sample.wire,
        sample.cancellation_requested,
        journal_only=sample.journal_only,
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
    Ok(authority.current_in_original_run_read(capture))
  })
  .unwrap_or(false)
}

///|
async fn LocalCommandPreparationOriginal::common_status_sample(
  self : Self,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  selected : LocalCommonStatusSelection,
  by_reference~ : Bool,
) -> (LocalStatusWatchSample, Int64) raise ClientStop {
  let command_failure : Ref[String?] = Ref(None)
  let store : Ref[@local_store.Store?] = Ref(None)
  let journal_only = Ref(false)
  let completed = @local_host.native_local_status_saved_run(
    selected.namespace_id,
    {
      read: receive => {
        self.status_read_scope((_, capture) => {
          receive(capture, selected.authority, selected.original)
        })
      },
      write: write => {
        self.status_read_scope((_, capture) => {
          guard selected.authority.belongs_to_original_run_read(capture) else {
            return Err(@run_host.StatusForeignOriginal)
          }
          write(capture).map_err(@local_host.native_status_journal_write_issue)
        })
      },
      observe: (project, sample) => {
        self.status_read_scope((host, capture) => {
          let observe = fn() -> Result[
            @run_host.ClientStatusObservation[
              @local_host.NativeClientStatusEvidence,
            ],
            LocalCommonStatusIssue,
          ] raise ClientStop {
            let prior = @local_host.native_saved_run_status_observation(
              local_host_result(
                capture.restore_status_original_in_original_read(
                  selected.authority,
                  selected.original,
                  sample.to_double(),
                ),
              ),
            )
            match prior {
              Ok(@local_host.RetainedStatus(value)) =>
                @local_host.native_status_retained_observation(value)
              Ok(@local_host.ReadPublishedStatus(value)) if by_reference => {
                journal_only.val = true
                @local_host.native_status_retained_observation(value)
              }
              Ok(@local_host.ReadModelTerminalStatus) if by_reference =>
                @local_host.native_status_retained_observation(
                  self.read_model_terminal_observation_state(
                    host,
                    capture,
                    configuration,
                    runtime,
                    selected.authority,
                    selected.original,
                    selected.namespace_id,
                  ),
                )
              Err(issue) if by_reference =>
                Err(
                  @run_host.StatusObservationFailure(
                    @local_host.StatusSavedState(issue),
                  ),
                )
              _ => {
                let open = self.run_observation is Some(observation) &&
                  observation.store is Some(_)
                if prior is Ok(@local_host.ReadPublishedStatus(value)) && !open {
                  let managed = local_host_result(
                    capture.managed_root_path_in_original_read(),
                  ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
                  if !self.reserve_publication_entrance_in_read(
                      managed,
                      allow_journal_status=true,
                    ) {
                    journal_only.val = true
                    return @local_host.native_status_retained_observation(value)
                  }
                }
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
                project(
                  capture,
                  selected.authority,
                  selected.original,
                  actual,
                  operation,
                )
              }
            }
          }
          observe() catch {
            ClientStop(message) => {
              command_failure.val = Some(message)
              return Err(@run_host.StatusOriginalUnavailable)
            }
          }
        })
      },
      store: () => store.val,
      current: () => true,
      now: () => @env.now().to_double(),
      fund: (retained, working) => {
        self
        .status_read_scope((_, _) => {
          Ok(self.prepare_host_metadata(retained, working) is Ok(_))
        })
        .unwrap_or(false)
      },
    },
  )
  let (wire, prior) = match completed {
    Ok(value) => value
    Err(issue) => stop(local_common_status_failure(issue, command_failure.val))
  }
  (
    {
      wire: if journal_only.val {
        local_status_unverified_results(wire)
      } else {
        wire
      },
      original_checkpoint: prior.is_original_checkpoint(),
      cancellation_requested: prior.cancellation_requested(),
      journal_only: journal_only.val,
    },
    prior.control_revision(),
  )
}
