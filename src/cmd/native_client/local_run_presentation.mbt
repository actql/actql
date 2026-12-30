///|
// Output options are presentation metadata over one original Run, not another
// Program, submission, File grant, receipt kind or retry instruction.
fn local_run_presentation_requested(child : @argparse.Matches) -> Bool {
  ["output", "deliver", "receipt"].any(name => child.values.contains(name))
}

///|
priv enum LocalRunReply {
  RunHuman
  HeldRequest
  RunRenderedHuman
  RunJson
  AwaitingFailure(String)
  RunDeliveryJson(LocalResultDeliveryReply, String)
}

///|
// Only the public state DATA crosses command cleanup. The saved Run and its
// Manifest stay in the original Store/Journal lifetime.
priv struct LocalStoppedRunReply {
  // Only a published Run can supply the separate File delivery binding.
  delivery_run_id : String?
  wire : String
}

///|
fn LocalCommandPreparationOriginal::local_held_request_reply(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  record : @local_host.NativeClientSubmittedIntentRecord,
) -> String raise ClientStop {
  guard host.journal_durability() is Some(durability) &&
    record.held_request(durability~) is Some(held) else {
    stop("LocalSubmissionAcceptanceUnknown")
  }
  self.run_reply = Some(HeldRequest)
  encode_request_json(held, 4096)
}

///|
fn local_run_reply_after_cleanup(
  format : LocalRunReply?,
  before : String,
  stopped : LocalStoppedRunReply?,
) -> String raise ClientStop {
  match (format, stopped) {
    (Some(RunDeliveryJson(report, correlation)), _) =>
      report.render(stopped~) catch {
        ClientStop(issue) => stop(issue + correlation)
      }
    // A state alone cannot reproduce the authorized, already rendered Preview.
    (Some(RunRenderedHuman), Some(run)) if local_waiting_effect_checkpoint(
        run.wire,
      )
      is Some(_) => before
    (Some(RunHuman | RunRenderedHuman), Some(run)) =>
      local_human_run_reply(run.wire)
    (Some(RunHuman), None) => local_human_run_reply(before)
    (Some(RunJson), Some(run)) => run.wire
    _ => before
  }
}

///|
fn local_run_presentation_result(
  child : @argparse.Matches,
  delivery : LocalResultDeliverySelection,
  original : String,
) -> (@argparse.Matches, String) raise ClientStop {
  let root = @decode.open_object(local_input_cursor(original)).unwrap_or_else(() => {
    stop("LocalOriginalRunStateUnavailable")
  })
  let id = run_text(root, "run_id")
  let correlation = " originalRunId=" +
    encode_request_json(Json::string(id), 8192) +
    " (observe this Run; do not repeat the Program submission)"
  if !@publication.run_wait_ready_until(
      original,
      None,
      @publication.Final,
      65536,
      8192,
      64,
    ).unwrap_or_else(() => {
      stop("LocalOriginalRunStateUnavailable" + correlation)
    }) {
    stop("LocalRunResultDeliveryNotReady" + correlation)
  }
  let arguments = ["result"]
  if delivery.json {
    arguments.push("--json")
  }
  if child.values.contains("deliver") {
    for file in delivery.files {
      arguments.push("--deliver")
      arguments.push(
        file.result_name.unwrap() + "=" + file.format + ":" + file.path,
      )
    }
  } else {
    arguments.push("--format")
    arguments.push("jsonl")
    arguments.push("--output")
    arguments.push(delivery.files[0].path)
  }
  arguments.push("--")
  arguments.push(id)
  let selected = command().parse(argv=arguments[:], env=Map([])) catch {
    _ => stop("LocalRunResultSelectionUnavailable" + correlation)
  }
  (selected.subcommand.unwrap().1, correlation)
}

///|
priv struct LocalCommandFilePresentation {
  settings : LocalHostSettings
  request : LocalResultDeliverySelection
  prepared : LocalSavedFilesPreparation
  response : String
  correlation : String
}

///|
priv enum LocalCommandPresentation {
  PresentedCommand(String)
  PresentSavedFiles(LocalCommandFilePresentation)
}

///|
fn LocalCommandPresentation::map_response(
  self : Self,
  display : (String) -> String raise ClientStop,
) -> Self raise ClientStop {
  match self {
    PresentedCommand(wire) => PresentedCommand(display(wire))
    PresentSavedFiles(files) =>
      PresentSavedFiles({ ..files, response: display(files.response), })
  }
}

///|
fn LocalCommandResultOriginal::file_presentation(
  original : Self,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  request : LocalResultDeliverySelection,
  response : String,
  correlation : String,
) -> LocalCommandPresentation raise ClientStop {
  guard original.owner.business is Some(business) &&
    business.result_binding is None else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  PresentSavedFiles({
    settings,
    request,
    prepared: original.prepare_saved_files(business, settings, crypto, request),
    response,
    correlation,
  })
}

///|
async fn LocalCommandPreparationOriginal::present_command(
  self : Self,
  prepare : async (
    @local_host.NativeLocalHostConnection,
    @local_host.NativeLocalJournalCapture,
  ) -> LocalCommandPresentation raise ClientStop,
) -> String raise ClientStop {
  native_timing_begin(27)
  defer native_timing_end(27)
  self.with_saved_result_preparation(
    (host, capture) => {
      let presentation = prepare(host, capture)
      if presentation is PresentedCommand(body) {
        self.reply_outcome = Some(Ok(body))
      }
      presentation
    },
    (capture, presentation) => {
      if self.run_reply is Some(AwaitingFailure(message)) {
        self.run_reply = None
        let stopped = Ref(None)
        command_preparation_result(
          self.close_business_children(
            Some(run => stopped.val = run.returned_unpublished()),
          ),
        )
        guard stopped.val is Some(saved) else { stop(message) }
        return local_saved_run_reply(saved)
      }
      match presentation {
        PresentedCommand(body) => body
        PresentSavedFiles(files) =>
          try {
            match
              self.present_saved_files(
                capture,
                files.prepared,
                files.settings,
                files.request,
              ) {
              None => files.response
              Some(report) => {
                self.run_reply = Some(
                  RunDeliveryJson(
                    report.copy_to_command_control(),
                    command_control_copy_text(files.correlation),
                  ),
                )
                ""
              }
            }
          } catch {
            ClientStop(issue) => stop(issue + files.correlation)
          }
      }
    },
  )
}

///|
// Submit once, then use the actual same publication and independent current
// RunRead/Result File admissions. An export failure never replays the Program.
async fn LocalCommandPreparationOriginal::execute_original_run_presentation(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  sqlite : @local_sqlite.Library,
  configuration_name : String,
  runtime : LocalPackagedRuntime,
  child : @argparse.Matches,
  selection : LocalCommandBusinessPreparation,
) -> LocalCommandPresentation raise ClientStop {
  let directory = @env.current_dir().unwrap_or_else(() => {
    stop("ProjectConfigurationDirectoryUnavailable")
  })
  let delivery = local_result_delivery_selection(
    child,
    directory,
    run_presentation=true,
  )
  let original = local_submission_start(
    host,
    settings,
    crypto,
    sqlite,
    selection.environment,
    child,
    selection,
  )
  if self.run_reply is Some(HeldRequest | AwaitingFailure(_)) ||
    command_run_completion.val is FailedRun(_) ||
    !local_run_presentation_requested(child) {
    return PresentedCommand(original)
  }
  let root = @decode.open_object(local_input_cursor(original)).unwrap_or_else(() => {
    stop("LocalOriginalRunStateUnavailable")
  })
  let correlation = " originalRunId=" +
    encode_request_json(Json::string(run_text(root, "run_id")), 8192) +
    " (observe this Run; do not repeat the Program submission)"
  try {
    if delivery.receipt is Some(path) {
      guard self.business is Some(business) &&
        business.run_receipt_original is Some(FreshRunReceipt(observed)) else {
        stop("LocalRunReceiptOriginalUnavailable")
      }
      let location = local_result_file_location(path)
      let receipt = observed
        .original_run_receipt_for_export(
          path,
          location.parent_path,
          location.directory_name,
        )
        .unwrap_or_else(() => stop("LocalRunReceiptReadUnavailable"))
      // This is the already issued run_receipt contract, never a Result
      // delivery receipt or a freshly reconstructed reference/outcome object.
      local_write_result_receipt(
        path,
        @publication.publication_contract_json(receipt),
        () => local_generation_cid(crypto),
      )
      let current = observed
        .original_run_receipt_for_export(
          path,
          location.parent_path,
          location.directory_name,
        )
        .unwrap_or_else(() => stop("LocalRunReceiptReadUnavailable"))
      if @publication.publication_contract_identity(current) !=
        @publication.publication_contract_identity(receipt) {
        stop("LocalRunReceiptOriginalChanged")
      }
    }
    if delivery.files.is_empty() {
      return PresentedCommand(original)
    }
    let (result, _) = local_run_presentation_result(child, delivery, original)
    let selected = self.prepare_original_result(
      host,
      capture,
      settings,
      configuration_name,
      runtime,
      sqlite,
      result,
      publication=Some(selection),
      adopted=selection.configuration.adopted_sdk(),
      preparation=SelectForSavedRead,
    )
    selected.file_presentation(
      settings,
      crypto,
      { ..delivery, receipt: None, },
      original,
      correlation,
    )
  } catch {
    ClientStop(issue) => stop(issue + correlation)
  }
}

///|
// Deliver only from the retained Run and current independent read originals.
// This is not another Program preparation, publication or execution attempt.
fn LocalCommandPreparationOriginal::present_retained_run(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  crypto : @local_crypto.Library,
  child : @argparse.Matches,
  retained : @local_host.NativeClientSavedRunStateSelection,
) -> LocalCommandPresentation raise ClientStop {
  let original = local_saved_run_reply(retained.state())
  if command_run_completion.val is FailedRun(_) ||
    !local_run_presentation_requested(child) {
    return PresentedCommand(original)
  }
  let directory = @env.current_dir().unwrap_or_else(() => {
    stop("ProjectConfigurationDirectoryUnavailable")
  })
  let delivery = local_result_delivery_selection(
    child,
    directory,
    run_presentation=true,
  )
  let root = @decode.open_object(local_input_cursor(original)).unwrap_or_else(() => {
    stop("LocalOriginalRunStateUnavailable")
  })
  let correlation = " originalRunId=" +
    encode_request_json(Json::string(run_text(root, "run_id")), 8192) +
    " (observe this Run; do not repeat the Program submission)"
  try {
    command_preparation_result(self.prepare_saved_result_operation(capture))
    let physical = self.host.unwrap_or_else(() => {
      stop("LocalReadOriginalCustodyUnavailable")
    })
    let pair = self.pair.unwrap_or_else(() => {
      stop("LocalReadOriginalCustodyUnavailable")
    })
    let sqlite = physical
      .borrow_local_host_sqlite(pair)
      .unwrap_or_else(() => stop("LocalReadOriginalCustodyUnavailable"))
    if delivery.receipt is Some(path) {
      self.export_retained_run_receipt(
        host, capture, configuration, runtime, sqlite, crypto, retained, path,
      )
    }
    if delivery.files.is_empty() {
      return PresentedCommand(original)
    }
    let (result, _) = local_run_presentation_result(child, delivery, original)
    let selected = self.prepare_original_result(
      host,
      capture,
      configuration.settings,
      configuration.configuration_name,
      runtime,
      sqlite,
      result,
      configuration=Some(configuration),
      retained=Some(retained),
      adopted=configuration.adopted_sdk(),
      preparation=SelectForSavedRead,
    )
    selected.file_presentation(
      configuration.settings,
      crypto,
      { ..delivery, receipt: None, },
      original,
      correlation,
    )
  } catch {
    ClientStop(issue) => stop(issue + correlation)
  }
}

///|
// Both installation profiles submit and observe through the same Run caller.
async fn LocalCommandPreparationOriginal::execute_selected_run(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  crypto : @local_crypto.Library,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
) -> LocalCommandPresentation raise ClientStop {
  let settings = configuration.settings
  let preflight = self.local_explicit_submission_preflight(
    host, capture, configuration, crypto, input_root, operation, child,
  )
  let preflight = match preflight {
    FreshSubmissionInput => {
      ignore(self.reserve_publication_entrance_in_read(settings.state_parent))
      preflight
    }
    ExplicitSubmissionInput(selection, intent, scope) => {
      ignore(self.reserve_publication_entrance_in_read(settings.state_parent))
      local_host_result(
        capture.check_original_submission_account_in_original_read(),
      )
      if !local_run_operation_allowed(
          host,
          settings,
          crypto,
          scope,
          "submit",
          capture=Some(capture),
        ) {
        stop("LocalSubmissionAuthorizationDenied")
      }
      self.select_explicit_submission(
        host,
        capture,
        configuration,
        crypto,
        selection,
        intent,
        scope,
        optional(child, "request-name"),
      )
    }
    RetainedSubmissionRun(_, Some(_)) => {
      ignore(
        self.reserve_publication_entrance_in_read(
          settings.state_parent,
          allow_journal_status=true,
        ),
      )
      preflight
    }
    RetainedSubmissionRun(reply, None) if !(reply.state().owner_observation()
      is Some({ physical_stop_confirmed: true, .. })) => {
      // An active writer keeps its existing exclusive recovery boundary.
      ignore(self.reserve_publication_entrance_in_read(settings.state_parent))
      preflight
    }
    // A stopped or held original can return its authorized Journal state.
    _ => preflight
  }
  let (preflight, selection) = self.prepare_initial_business_submission(
    host, capture, configuration, runtime, crypto, input_root, operation, child,
    preflight,
  )
  let json = child.flags.get("json").unwrap_or(false)
  if preflight is RetainedPreparation(wire) {
    return PresentedCommand(wire)
  }
  if preflight is RetainedSubmissionRun(reply, model_recovery) {
    let reply = if self.publication_entrance is Some(_) &&
      model_recovery is Some(recovery) {
      let original = reply.original()
      self.run_original_model_resume(
        host,
        capture,
        configuration,
        InitialModelReplay(original, recovery),
        input_root,
        operation,
        child,
      )
      |> ignore
      local_public_run_state_selection(
        host,
        settings,
        crypto,
        original.reference(),
        capture=Some(capture),
      )
    } else {
      reply
    }
    let result = self.present_retained_run(
      host, capture, configuration, runtime, crypto, child, reply,
    )
    return if json {
      result
    } else {
      result.map_response(wire => {
        let rendered = self.display_saved_waiting_run(
          capture, configuration, wire,
        )
        self.run_reply = Some(RunRenderedHuman)
        rendered
      })
    }
  }
  guard selection is Some(selection) else {
    stop("LocalSubmissionAcceptanceUnknown")
  }
  guard self.host is Some(physical) && self.pair is Some(pair) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let sqlite = physical
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable"))
  let result = self.execute_original_run_presentation(
    host,
    capture,
    settings,
    crypto,
    sqlite,
    configuration.configuration_name,
    runtime,
    child,
    selection,
  )
  if json || self.run_reply is Some(HeldRequest | AwaitingFailure(_)) {
    result
  } else {
    result.map_response(wire => self.prepare_human_run_reply(settings, wire))
  }
}
