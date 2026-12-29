///|
priv struct LocalSavedResultRead {
  binding : @local_host.NativeLocalReadPolicyBinding
  result_policy : @local_host.NativeLocalRunPolicyBinding?
  run : @local_host.NativeClientOriginalRunSelection
  store : @local_store.Store
  namespace_id : String
  request : @run_host.ClientSavedResultReadRequest
  geometry : @local_host.NativeLocalResultDeliveryGeometry
}

///|
priv enum LocalSavedResultCause {
  NativeSavedResult(@local_host.NativeSavedResultCause)
  SavedResultScope(@local_host.NativeLocalAdoptionIssue)
  SavedResultStdout
}

///|
type LocalSavedResultIssue = @run_host.ClientSavedResultReadIssue[
  LocalSavedResultCause,
]

///|
type LocalSavedResultCompletion = @publication.ResultDeliveryCompletion[
  @publication.PublicationContract,
]

///|
async fn LocalCommandPreparationOriginal::read_saved_stdout(
  self : Self,
  prepare : (
    @local_host.NativeLocalHostConnection,
    @local_host.NativeLocalJournalCapture,
  ) -> LocalSavedResultRead raise ClientStop,
) -> String raise ClientStop {
  self.with_saved_result_preparation(
    (host, capture) => prepare(host, capture),
    (capture, selected) => {
      let sink : @run_host.ClientSavedResultSink[LocalSavedResultCause] = {
        write: bytes => {
          match write_native_result_stdout(bytes) {
            SinkChunkConfirmed => Ok(())
            SinkChunkFailed(prefix, tail) =>
              Err(
                (
                  SavedResultStdout,
                  @publication.InvokedOfferFailed(prefix, Some(tail)),
                ),
              )
          }
        },
        finish: () => {
          if flush_stdout_ffi() {
            Ok(())
          } else {
            Err(SavedResultStdout)
          }
        },
      }
      let (completion, _) = self.deliver_saved_result(capture, selected, sink)
      let reply = match completion {
        Ok(reply) => reply
        Err(issue) =>
          stop(self.saved_result_diagnostic(capture, selected, issue))
      }
      if reply.origin is ConfirmedDelivery {
        stop(
          "LocalReadAttemptAlreadyStarted attempt-id=" +
          selected.request.attempt_id +
          " lookup=delivery-attempt",
        )
      }
      ""
    },
  )
}

///|
async fn[T] LocalCommandPreparationOriginal::with_saved_result_preparation(
  self : Self,
  prepare : async (
    @local_host.NativeLocalHostConnection,
    @local_host.NativeLocalJournalCapture,
  ) -> T raise ClientStop,
  present : async (@local_host.NativeLocalJournalCapture, T) -> String raise ClientStop,
) -> String raise ClientStop {
  let output = self.with_command_preparation_read(prepare, present)
  self.reply_outcome = Some(Ok(output))
  output
}

///|
// The outer command retains its reply until both preparation and presentation
// have finished. A completion followed by a status Read is only preparation.
async fn[T, U] LocalCommandPreparationOriginal::with_command_preparation_read(
  self : Self,
  prepare : async (
    @local_host.NativeLocalHostConnection,
    @local_host.NativeLocalJournalCapture,
  ) -> T raise ClientStop,
  present : async (@local_host.NativeLocalJournalCapture, T) -> U raise ClientStop,
) -> U raise ClientStop {
  let output = try {
    guard self.command_journal() is Some(capture) else {
      stop("LocalReadOriginalCustodyUnavailable")
    }
    guard capture.lend_original_read_metadata() is Some(metadata) else {
      stop("LocalReadOriginalCustodyUnavailable")
    }
    defer ignore(capture.return_original_read_metadata(metadata))
    let selected = capture.with_original_read_async(
      host => {
        self.journal_read_open = true
        defer self.finish_command_journal_read_frame()
        Ok(prepare(host, capture)) catch {
          ClientStop(message) => {
            self.reply_outcome = Some(Err(message))
            Err(message)
          }
        }
      },
      retained_metadata=metadata,
    )
    let selected = match selected {
      Ok(Ok(selected)) => selected
      Ok(Err(message)) => stop(message)
      Err(issue) => {
        let primary = match capture.original_failure() {
          Some(original) =>
            CommandJournal(@local_host.JournalAdoption(original.issue()))
          None => CommandAdoption(issue)
        }
        self.retain_primary(primary)
        command_preparation_result(
          Err(
            command_preparation_read_return_issue(self.reply_outcome, primary),
          ),
        )
      }
    }
    present(capture, selected)
  } catch {
    ClientStop(message) => {
      self.retain_primary(
        CommandApplication(command_control_copy_text(message)),
      )
      stop(message)
    }
  }
  output
}

///|
fn LocalCommandResultOriginal::select_saved_result(
  self : Self,
  principal : String,
  format : String,
  select_attempt : (String) -> String raise ClientStop,
  selected~ : (@local_host.NativeLocalReadPolicyBinding, String)? = None,
) -> LocalSavedResultRead raise ClientStop {
  let (binding, name) = selected.unwrap_or((self.binding, self.result_name))
  let (request, geometry) = binding.saved_result_delivery_request(
      principal, name, select_attempt, format,
    )
    |> local_result_read_value
  {
    binding,
    result_policy: Some(self.policy),
    run: self.original,
    store: self.store,
    namespace_id: self.namespace_id,
    request,
    geometry,
  }
}

///|
async fn LocalCommandPreparationOriginal::deliver_saved_result(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  selected : LocalSavedResultRead,
  sink : @run_host.ClientSavedResultSink[LocalSavedResultCause],
  file~ : (String, String, String)? = None,
) -> (Result[LocalSavedResultCompletion, LocalSavedResultIssue], String?) noraise {
  let artifact = Ref(None)
  let request = selected.request
  let scope_failure = issue => {
    @run_host.SavedResultStorageFailure(SavedResultScope(issue))
  }
  let (journal, material) = @local_host.bind_native_saved_result_ports(
    selected.store,
    request,
    selected.geometry,
    at => {
      self
      .with_command_journal_read(
        capture,
        (_, _) => {
          selected.binding.read_saved_result_in_original_read(
            selected.run,
            selected.store,
            selected.namespace_id,
            request,
            at,
            cause => NativeSavedResult(cause),
            file~,
          )
        },
        resume_result=Some(selected.binding),
      )
      .map_err(scope_failure)
      .bind(observed => {
        artifact.val = observed.artifact_cid
        observed.reply
      })
    },
    write => {
      self
      .with_command_journal_read(
        capture,
        (_, current) => write(current),
        resume_result=Some(selected.binding),
      )
      .map_err(scope_failure)
      .bind(reply => reply.map_err(scope_failure))
    },
    () => Ok(()),
    cause => NativeSavedResult(cause),
  )
  let clock : @run_host.ClientSavedResultClock[LocalSavedResultCause] = {
    read: () => Ok(local_utc_now()),
  }
  let initial = @run_host.client_read_saved_result(
    request,
    journal,
    material,
    sink,
    clock,
    () => false,
  )
  let reply = @run_host.finish_client_saved_result_read(initial)
  (reply, artifact.val)
}

///|
fn LocalCommandResultOriginal::select_saved_file(
  self : Self,
  binding : @local_host.NativeLocalReadPolicyBinding,
  name : String,
  destination : LocalResultFileSelection,
  principal : String,
) -> LocalSavedResultRead raise ClientStop {
  self.select_saved_result(
    principal,
    destination.format,
    purpose => {
      local_result_file_attempt(
        self.original.request(),
        self.namespace_id,
        @publication.publication_contract_identity(self.original.definition()),
        principal,
        purpose,
        name,
        destination,
      )
    },
    selected=Some((binding, name)),
  )
}

///|
priv struct LocalSavedFilesPreparation {
  business : LocalCommandBusinessOriginal
  original : LocalCommandResultOriginal
  first : LocalSavedResultRead
  locations : Array[LocalProductLocation]
  receipt_export : (String, String)?
}

///|
fn LocalCommandResultOriginal::prepare_saved_files(
  original : Self,
  business : LocalCommandBusinessOriginal,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  delivery : LocalResultDeliverySelection,
) -> LocalSavedFilesPreparation raise ClientStop {
  let binding = original.binding
  let locations = delivery.files.map(destination => {
    let location = local_result_file_location(destination.path)
    binding.require_external_file_output_location(
      destination.path,
      location.parent_path,
      location.directory_name,
    )
    |> local_result_read_value
    location
  })
  let receipt = delivery.receipt.map(path => {
    let target = local_result_file_location(path)
    binding.require_external_file_output_location(
      path,
      target.parent_path,
      target.directory_name,
    )
    |> local_result_read_value
    (path, local_generation_cid(crypto))
  })
  let first = original.select_saved_file(
    binding,
    original.result_name,
    delivery.files[0],
    settings.principal,
  )
  business.result_binding = Some(binding)
  { business, original, first, locations, receipt_export: receipt, }
}

///|
async fn LocalCommandPreparationOriginal::present_saved_files(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  prepared : LocalSavedFilesPreparation,
  settings : LocalHostSettings,
  delivery : LocalResultDeliverySelection,
) -> LocalResultDeliveryReply? raise ClientStop {
  let { business, original, first, locations, receipt_export, } = prepared
  let reports : Array[Json] = []
  let receipts : Array[String] = []
  let count = delivery.files.length()
  let run_id = @publication.run_definition_run_id(
    original.original.definition(),
  ).unwrap_or_else(() => stop("LocalOriginalRunStateUnavailable"))
  let mut failure = None
  let mut report_from_preparation = false
  for index in 0..<count {
    let destination = delivery.files[index]
    let location = locations[index]
    let name = destination.result_name.unwrap_or(original.result_name)
    let selection = if index == 0 {
      Ok(first)
    } else {
      self
      .with_command_journal_read(
        capture,
        (_, current) => {
          try {
            let binding = current.bind_requested_original_result_read_in_original_read(
                original.policy,
                original.original,
                None,
                original.namespace_id,
                name,
                @env.now().to_double(),
                (r, e) => {
                  match self.prepare_host_metadata(r, e) {
                    Ok(_) => true
                    Err(issue) => {
                      self.retain_primary(issue)
                      false
                    }
                  }
                },
                file_configuration=Some("file-read.json"),
              )
              |> local_result_read_value
            let selected = original.select_saved_file(
              binding,
              name,
              destination,
              settings.principal,
            )
            business.result_binding = Some(binding)
            Ok(selected)
          } catch {
            ClientStop(issue) => Err(issue)
          }
        },
        resume_result=Some(original.binding),
      )
      .map_err(local_host_issue)
      .bind(value => value)
    }
    let (attempt_id, artifact, outcome) = match selection {
      Err(issue) => ("", None, Err(issue))
      Ok(selected) => {
        let attempt_id = selected.request.attempt_id
        let sink = selected.binding.saved_result_file_sink(issue => {
          NativeSavedResult(SavedResultNativeBinding(issue))
        })
        let (completion, artifact) = self.deliver_saved_result(
          capture,
          selected,
          sink,
          file=Some(
            (destination.path, location.parent_path, location.directory_name),
          ),
        )
        let outcome = match completion {
          Err(issue) => {
            report_from_preparation = report_from_preparation ||
              issue
              is (SavedResultCommitUnknown(_, _, _)
              | SavedResultCompletionUnrecorded(
                SavedResultCommitUnknown(_, _, _),
                _,
                _,
              )
              | SavedResultFailureUnrecorded(
                _,
                SavedResultCommitUnknown(_, _, _),
                _,
              ))
            Err(self.saved_result_diagnostic(capture, selected, issue))
          }
          Ok(value) => {
            // Observation can settle the delivery without reopening this Journal.
            report_from_preparation = report_from_preparation ||
              value.origin is RecoveredDeliveryCommit
            selected.binding
            .verify_saved_result_file(value)
            .map_err(local_read_issue)
            .map(wire => {
              if receipt_export is Some(_) {
                receipts.push(wire)
              }
              value.receipt
            })
          }
        }
        (attempt_id, artifact, outcome)
      }
    }
    if business.close_result_children_after_return() is Err(issue) {
      let pending = "LocalResultCleanupPending: " +
        command_preparation_cleanup_kind(issue)
      stop(
        match outcome {
          Ok(_) => pending
          Err(primary) => primary + "; cleanup=" + pending
        },
      )
    }
    if delivery.json {
      reports.push(
        local_result_delivery_report(
          run_id, index, destination, name, artifact, attempt_id, outcome,
        ),
      )
    }
    if outcome is Err(issue) {
      failure = Some(issue)
      break
    }
  }
  if receipt_export is Some((path, generation)) &&
    (count > 1 || !receipts.is_empty()) {
    let exported = try {
      let wire = if count == 1 {
        receipts[0]
      } else {
        @run_host.client_result_delivery_receipt_file(receipts, count).unwrap_or_else(() => {
            stop("LocalResultReceiptUnavailable")
          },
        )
      }
      local_write_result_receipt(path, wire, () => generation)
      Ok(())
    } catch {
      ClientStop(issue) => Err(issue)
    }
    if exported is Err(issue) {
      stop(
        match failure {
          None => issue
          Some(primary) => primary + "; receipt-export=" + issue
        },
      )
    }
  }
  if !delivery.json {
    if failure is Some(issue) {
      stop(issue)
    }
    return None
  }
  let saved = if report_from_preparation {
    original.report_state.unwrap_or_else(() => {
      stop("LocalOriginalRunStateUnavailable")
    })
  } else {
    match
      self.with_command_journal_read(
        capture,
        (_, current) => {
          Ok(
            local_result_delivery_run_state(
              current,
              settings,
              original.original,
            ),
          ) catch {
            ClientStop(issue) => Err(issue)
          }
        },
        resume_result=Some(original.binding),
      ) {
      Ok(Ok(state)) => state
      Ok(Err(issue)) => stop(issue)
      Err(issue) => stop(local_host_issue(issue))
    }
  }
  let pending = failure is Some(_)
  command_result_delivery_failed.val = pending
  Some({
    run_id,
    state: local_result_delivery_state_json(saved.wire()),
    reports,
    pending,
  })
}

///|
async fn LocalCommandPreparationOriginal::read_saved_files(
  self : Self,
  prepare : (
    @local_host.NativeLocalHostConnection,
    @local_host.NativeLocalJournalCapture,
  ) -> LocalCommandResultOriginal raise ClientStop,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  delivery : LocalResultDeliverySelection,
) -> String raise ClientStop {
  guard self.business is Some(business) && business.result_binding is None else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  self.with_saved_result_preparation(
    (host, capture) => {
      prepare(host, capture).prepare_saved_files(
        business, settings, crypto, delivery,
      )
    },
    (capture, prepared) => {
      match self.present_saved_files(capture, prepared, settings, delivery) {
        None => ""
        Some(reply) => reply.render()
      }
    },
  )
}

///|
fn LocalCommandPreparationOriginal::saved_result_diagnostic(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  selected : LocalSavedResultRead,
  issue : LocalSavedResultIssue,
) -> String {
  let diagnostic = match issue {
    SavedResultUnavailable => return local_saved_result_issue(issue)
    SavedResultAccessDenied
    | SavedResultStorageFailure(
      NativeSavedResult(
        SavedResultNativeStore(@local_store.SelectedResultMissing),
      ),
    ) => {
      // Only a current Run authority may distinguish absence from denial.
      // The refusal stays in force unless the original committed inventory
      // proves the name absent. This lookup never grants a Result read.
      if selected.result_policy is Some(policy) {
        let (principal, connection) = policy.subjects()
        let inventory = self.with_command_journal_read(
          capture,
          (_, current) => {
            current.lookup_original_result_names_json_in_original_read(
              principal,
              connection,
              selected.run,
              selected.store,
              selected.namespace_id,
            )
          },
          resume_result=Some(selected.binding),
        )
        if inventory is Ok(Ok(Ok(Some(names)))) {
          let undeclared = try {
            ignore(local_result_name(names, Some(selected.request.result_name)))
            false
          } catch {
            ClientStop(message) => message == "LocalResultNotDeclared"
          }
          if undeclared {
            return "LocalResultNotDeclared"
          }
        }
      }
      "ResultAccessDenied"
    }
    _ => local_saved_result_issue(issue)
  }
  diagnostic +
  " attempt-id=" +
  selected.request.attempt_id +
  " lookup=delivery-attempt"
}

///|
fn local_saved_result_issue(issue : LocalSavedResultIssue) -> String {
  match issue {
    SavedResultInvalidChunkBound => "InvalidLocalReadSelection"
    SavedResultUnavailable => "LocalResultPublicationUnavailable"
    SavedResultAccessDenied
    | SavedResultStorageFailure(SavedResultScope(AccountChangedInPlace)) =>
      "ResultAccessDenied"
    SavedResultAttemptUnresolved | SavedResultAttemptClosed =>
      "LocalReadAttemptAlreadyStarted"
    SavedResultOriginalMismatch | SavedResultAttemptMismatch =>
      "LocalReadOriginalMismatch"
    SavedResultCommitUnknown(SavedResultStartWrite, _, _) =>
      "LocalReadStartUnknown"
    SavedResultCommitUnknown(SavedResultTerminalWrite, _, _) =>
      "LocalReadConfirmationUnknown"
    SavedResultStorageFailure(SavedResultScope(issue)) =>
      local_host_issue(issue)
    SavedResultStorageFailure(
      NativeSavedResult(SavedResultNativeBinding(issue)),
    ) => local_read_issue(issue)
    SavedResultStorageFailure(_) => "LocalReadStartRefused"
    SavedResultGrantUseFailure(_) | SavedResultProgressFailure(_) =>
      "LocalReadCapacityExceeded"
    SavedResultMaterialReturnFailure(_, _) => "LocalReadSessionCleanupPending"
    SavedResultFailureUnrecorded(_, _, _) => "LocalReadFailureRecordUnavailable"
    SavedResultMaterialFailure(NativeSavedResult(SavedResultNativeStore(issue))) =>
      "LocalReadPreparationRefused cause=" +
      command_preparation_cleanup_cause(CommandBusinessStore(issue))
    SavedResultMaterialFailure(_)
    | SavedResultCancelled
    | SavedResultSinkWriteFailure(_)
    | SavedResultSinkFinishFailure(_) => "LocalReadInterrupted"
    SavedResultClockFailure(_)
    | SavedResultCompletionUnrecorded(_, _, _)
    | SavedResultExecutionFailure(_)
    | SavedResultIssuanceFailure(_) => "LocalReadConfirmationUnknown"
  }
}
