///|
fn local_read_issue(issue : @local_host.NativeLocalReadBindingIssue) -> String {
  match issue {
    MaterialUnavailable => "LocalResultMaterialUnavailable"
    FileOutputUnavailable => "LocalResultFileOutputUnavailable"
    FileOutput(_) => "LocalResultFileOutputFailed"
    Adoption(issue) => local_host_issue(issue)
    OriginalRead(primary, _) =>
      "LocalReadOriginalReturnPending" +
      (match primary {
        Some(issue) => " original=" + local_read_issue(issue)
        None => ""
      })
    Journal(CustodyLost) => "LocalReadCustodyLost"
    Journal(issue) if issue.requires_transaction_reconciliation() =>
      "LocalReadAdmissionUnknown"
    Journal(CapacityExceeded) => "LocalReadCapacityExceeded"
    Journal(ForeignRun) => "LocalReadOriginalMismatch"
    AuthorizationDenied | Journal(AuthorizationDenied) =>
      "LocalReadAuthorizationDenied"
    Disabled => "LocalReadDisabled"
    PolicyExpired => "LocalReadPolicyExpired"
    PolicyNotSelected => "LocalReadPolicyNotSelected"
    SelectionMismatch => "LocalReadSelectionMismatch"
    InvalidObservationTime => "LocalReadInvalidObservationTime"
    _ => "LocalReadRefused"
  }
}

///|
fn local_same_read_request(
  left : @local_result.NativeResultAccessRequest,
  right : @local_result.NativeResultAccessRequest,
) -> Bool {
  left.namespace_id == right.namespace_id &&
  left.authority_scope_cid == right.authority_scope_cid &&
  left.run_definition_cid == right.run_definition_cid &&
  left.principal_id == right.principal_id &&
  left.purpose == right.purpose &&
  left.result_name == right.result_name &&
  left.format == right.format &&
  left.attempt_id == right.attempt_id
}

///|
// A row cannot exceed the selected total output ceiling. Native Store funds
// the actual verified-payload-bounded backing from the SAME original Read
// before frame/serializer construction. Physical chunks remain independent;
// this DATA projection issues no grant or resource.
fn local_result_row_frame_limit(max_output : Int64) -> Int32 {
  Int64::min(max_output, 2147483647L).to_int()
}

///|
// Payload and metadata lookup remain separate operations. An existing attempt
// is never reopened, even after a lost start reply or uncertain sink ACK.
fn local_result_stream(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  sqlite : @local_sqlite.Library,
  input_root : String,
  child : @argparse.Matches,
  prepared~ : (
    LocalCommandPreparationOriginal,
    LocalCommandConfiguration,
    @local_host.NativeLocalJournalCapture,
  ),
) -> String raise ClientStop {
  let file = settings.read_file.unwrap_or_else(() => {
    stop("LocalReadPolicyOriginalNotSelected")
  })
  let (owner, configuration, capture) = prepared
  let scope = local_host_result(
    capture.authority_scope_cid_in_original_read(
      settings.principal,
      settings.connection,
    ),
  )
  let result_name = required(child, "result-name")
  let purpose = required(child, "purpose")
  let format = required(child, "format")
  let attempt_id = required(child, "attempt-id")
  let max_output : Int64 = @string.from_str(required(child, "max-output-bytes")) catch {
    _ => stop("invalid integer option --max-output-bytes")
  }
  if max_output <= 0L {
    stop("invalid integer option --max-output-bytes")
  }
  if result_name.length() > 128 ||
    purpose.length() > 256 ||
    attempt_id.length() > 256 ||
    max_output > 536870912 ||
    !(format == "jsonl" || format == "json" || format == "csv") {
    stop("InvalidLocalReadSelection")
  }
  guard owner.business is Some(business) &&
    business.profile.kind == SavedResultRead &&
    physical_equal(configuration.settings, settings) &&
    owner.native_storage.publication_snapshot_bytes is Some(_) else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  let authority = capture
    .admit_run_read_in_original_read(settings.principal, settings.connection)
    .unwrap_or_else(() => stop("LocalOriginalRunAuthorizationDenied"))
  if authority.run_read_scope() != scope {
    stop("LocalOriginalRunAuthorizationDenied")
  }
  let run_current = () => authority.current_in_original_run_read(capture)
  let current = () => {
    run_current() &&
    local_named_result_read_allowed(capture, settings, result_name)
  }
  let (selected, original) = local_captured_read_run_with_original(
    capture,
    settings,
    input_root,
    child,
    scope,
    run_current,
    (selected, original) => (selected, original),
    authority=Some(authority),
  )
  local_selected_result_stream(
    host~,
    settings~,
    sqlite~,
    file~,
    scope~,
    selected~,
    purpose~,
    result_name~,
    format~,
    attempt_id~,
    max_output~,
    current~,
    run_current~,
    retained=(owner, configuration, capture, original),
  )
}

///|
// Keep the original selected Run and current callback together; callers do not
// replace the admission, delivery history or exact-handle cleanup below.
fn local_selected_result_stream(
  host~ : @local_host.NativeLocalHostConnection,
  settings~ : LocalHostSettings,
  sqlite~ : @local_sqlite.Library,
  file~ : String,
  scope~ : String,
  selected~ : LocalOriginalRunSelection,
  purpose~ : String,
  result_name~ : String,
  format~ : String,
  attempt_id~ : String,
  max_output~ : Int64,
  current~ : () -> Bool,
  run_current~ : () -> Bool,
  retained~ : (
    LocalCommandPreparationOriginal,
    LocalCommandConfiguration,
    @local_host.NativeLocalJournalCapture,
    @local_host.NativeClientOriginalRunSelection,
  ),
) -> String raise ClientStop {
  let (owner, configuration, capture, original) = retained
  let profile = settings.run_policy_profile_file.unwrap_or_else(() => {
    stop("LocalRunPolicyOriginalUnavailable")
  })
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
  let policy = local_result_host_value(
    capture.bind_run_policy_profile_in_original_read(
      settings.principal,
      settings.connection,
      profile,
      file,
      run_file,
    ),
    "Run policy",
  )
  // This is still a Run observation. The committed Result below is
  // needed to bind the finite selection before checking its Account role.
  if !run_current() {
    stop("LocalReadAuthorizationDenied")
  }
  let store = owner.open_captured_reference_store(
    host,
    capture,
    configuration,
    sqlite,
    selected.namespace_id,
    stream_delivery=true,
  )
  let binding = match
    capture.bind_requested_original_result_read_in_original_read(
      policy,
      original,
      store,
      selected.namespace_id,
      result_name,
      @env.now().to_double(),
      (r, e) => {
        match owner.prepare_host_metadata(r, e) {
          Ok(_) => true
          Err(issue) => {
            owner.retain_primary(issue)
            false
          }
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => stop(local_read_issue(issue))
  }
  let request : @local_result.NativeResultAccessRequest = {
    namespace_id: selected.namespace_id,
    authority_scope_cid: scope,
    run_definition_cid: selected.run_definition_cid,
    principal_id: settings.principal,
    purpose,
    result_name,
    format,
    attempt_id,
  }
  let access_current = if binding.installed_original_result_read_selected() {
    () => {
      binding.authorize_selected_result_lookup(
        selected.request,
        request,
        local_utc_now(),
      )
      is Ok(_)
    }
  } else {
    current
  }
  local_admitted_result_stream(
    selected~,
    binding~,
    request~,
    max_output~,
    current=access_current,
    store~,
    retained=owner.business.unwrap(),
    captured_selection=original,
  )
}

///|
// The caller retains Store cleanup; this is the existing admission/delivery
// body, including lookup-first and the exact session/sink close sequence.
fn local_admitted_result_stream(
  selected~ : LocalOriginalRunSelection,
  binding~ : @local_host.NativeLocalReadPolicyBinding,
  request~ : @local_result.NativeResultAccessRequest,
  max_output~ : Int64,
  current~ : () -> Bool,
  store~ : @local_store.Store,
  retained~ : LocalCommandBusinessOriginal,
  captured_selection~ : @local_host.NativeClientOriginalRunSelection,
  material~ : @local_result.NativeResultMaterialReceiver? = None,
  file_destination~ : LocalResultFileSelection? = None,
) -> String raise ClientStop {
  let attempt_id = request.attempt_id
  guard retained.store is Some(actual) &&
    physical_equal(actual, store) &&
    retained.operation is Some(_) &&
    retained.store_root_operation is Some(_) &&
    (
      retained.result_binding is None ||
      (
        (material is Some(_) || file_destination is Some(_)) &&
        retained.result_binding is Some(prior) &&
        physical_equal(prior, binding)
      )
    ) &&
    retained.result_service is None &&
    retained.result_session is None &&
    retained.result_sink is None &&
    retained.result_refusal is None &&
    retained.result_cleanup_issue is None else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  let refusal : Ref[@local_host.NativeLocalReadBindingIssue?] = Ref(None)
  retained.result_binding = Some(binding)
  retained.result_refusal = Some(refusal)
  if file_destination is Some(destination) {
    guard material is None else { stop("LocalReadOriginalCustodyUnavailable") }
    let location = local_result_file_location(destination.path)
    match
      binding.open_file_output_parent(
        selected.request,
        store,
        request,
        local_utc_now(),
        destination.path,
        location.parent_path,
        location.directory_name,
      ) {
      Ok(_) => ()
      Err(issue) => stop(local_read_issue(issue))
    }
  }
  let authority = @local_result.install_native_result_access_authority(
    queried => {
      if !local_same_read_request(queried, request) {
        return false
      }
      match
        binding.authorize_read_request(
          selected.request,
          queried,
          local_utc_now(),
          max_output_bytes=Some(max_output),
        ) {
        Ok(_) => true
        Err(issue) => {
          if refusal.val is None {
            refusal.val = Some(issue)
          }
          false
        }
      }
    },
    facts => {
      if !local_same_read_request(facts.request, request) {
        return None
      }
      match binding.admit_read(selected.request, store, facts) {
        Ok(value) => {
          // An explicit sink limit can be smaller, never larger than the
          // adopted ceiling. The original grant's identity is unchanged.
          if max_output > value.max_bytes {
            if refusal.val is None {
              refusal.val = Some(@local_host.SelectionMismatch)
            }
            return None
          }
          Some(value)
        }
        Err(issue) => {
          if refusal.val is None {
            refusal.val = Some(issue)
          }
          None
        }
      }
    },
    delivery => {
      if !local_same_read_request(delivery.request, request) {
        return false
      }
      if material is None {
        return true
      }
      match
        binding.authorize_table_output_at_start(
          selected.request,
          delivery.request,
          delivery.observed_at,
        ) {
        Ok(_) => true
        Err(issue) => {
          if refusal.val is None {
            refusal.val = Some(issue)
          }
          false
        }
      }
    },
    authorize_lookup=Some(queried => {
      queried.namespace_id == request.namespace_id &&
      queried.authority_scope_cid == request.authority_scope_cid &&
      queried.run_definition_cid == request.run_definition_cid &&
      queried.principal_id == request.principal_id &&
      queried.purpose == request.purpose &&
      queried.result_name == request.result_name &&
      queried.attempt_id == attempt_id &&
      current()
    }),
    prepare_first_delivery=if store.uses_stamped_publication_reads() {
      Some(facts => {
        if !local_same_read_request(facts.request, request) {
          return None
        }
        match
          binding.prepare_publication_read_admission(
            selected.request,
            store,
            facts,
          ) {
          Ok((value, evidence)) if max_output <= value.max_bytes =>
            Some((value, evidence))
          Ok(_) => {
            if refusal.val is None {
              refusal.val = Some(@local_host.SelectionMismatch)
            }
            None
          }
          Err(issue) => {
            if refusal.val is None {
              refusal.val = Some(issue)
            }
            None
          }
        }
      })
    } else {
      None
    },
  )
  let service = @local_result.install_native_result_access_service(
    store,
    authority,
    local_utc_now,
    65536,
    8192,
    64,
    local_result_row_frame_limit(max_output),
    16384,
  ).unwrap_or_else(() => stop("LocalReadServiceUnavailable"))
  retained.result_service = Some(service)
  let prior = {
    native_timing_begin(24)
    defer native_timing_end(24)
    binding
    .lookup_submitted_result_delivery_in_original_read(
      captured_selection,
      service,
      request,
      local_utc_now(),
      @env.now().to_double(),
    )
    .unwrap_or_else(() => {
      stop("LocalReadHistoryUnknown attempt-id=" + attempt_id)
    })
  }
  if prior is Some(previous) {
    if file_destination is Some(_) {
      return binding.completed_file_receipt_in_original_read(
          captured_selection, request, previous,
        )
        |> local_result_read_value
    }
    stop(
      "LocalReadAttemptAlreadyStarted attempt-id=" +
      attempt_id +
      " lookup=delivery-attempt",
    )
  }
  if file_destination is Some(_) {
    match binding.create_file_output_writer(local_utc_now()) {
      Ok(_) => ()
      Err(issue) => stop(local_read_issue(issue) + " attempt-id=" + attempt_id)
    }
  }
  let session = {
    native_timing_begin(25)
    defer native_timing_end(25)
    match
      binding.resolve_submitted_result_in_original_read(
        captured_selection,
        service,
        request,
        local_utc_now(),
        @env.now().to_double(),
      ) {
      Ok(_) => ()
      Err(issue) => stop(local_read_issue(issue) + " attempt-id=" + attempt_id)
    }
    // The actual session is acquired outside the Journal callback and
    // retained immediately below, before sink construction or polling.
    match @local_result.open_native_result_access(service, request) {
      Ok(value) => value
      Err(issue) => {
        if refusal.val is Some(refused) {
          stop(local_read_issue(refused) + " attempt-id=" + attempt_id)
        }
        let reason = match (store.uses_stamped_publication_reads(), issue) {
          (_, @local_result.Store(@local_store.DeliveryReaderPreparation(cause))
          ) =>
            "LocalReadPreparationRefused cause=" +
            command_preparation_cleanup_cause(CommandBusinessStore(cause))
          (
            _,
            @local_result.Store(
              @local_store.OperationCleanup(
                Some(@local_store.DeliveryReaderPreparation(_)),
                _,
              ),
            ),
          ) => "LocalReadFailureRecordUnavailable"
          (true, @local_result.Store(@local_store.ExistingDeliveryAttempt)) =>
            "LocalReadAttemptAlreadyStarted"
          (true, @local_result.Store(@local_store.DeliveryLimit)) =>
            "LocalReadCapacityExceeded"
          (true, @local_result.Store(@local_store.DeliveryStartCommit(failure))) =>
            if failure.outcome is @local_sqlite.CommitNotApplied {
              "LocalReadStartRefused"
            } else {
              "LocalReadStartUnknown"
            }
          _ => "LocalReadStartUnknown"
        }
        stop(reason + " attempt-id=" + attempt_id + " lookup=delivery-attempt")
      }
    }
  }
  // Retain the acquired session before sink construction or another callback.
  retained.result_session = Some(session)
  if material is Some(receiver) {
    match receiver.attach(session) {
      Err(_) =>
        stop("LocalResultMaterialSessionUnavailable attempt-id=" + attempt_id)
      Ok(_) => ()
    }
    while true {
      match receiver.poll() {
        Ok(true) => break
        Ok(false) => ()
        Err(_) => {
          if refusal.val is Some(issue) {
            stop(local_read_issue(issue) + " attempt-id=" + attempt_id)
          }
          stop("LocalResultMaterialReadUnknown attempt-id=" + attempt_id)
        }
      }
    }
    // The table writes directly to the descriptor. Drain any earlier stdio bytes first.
    if !flush_stdout_ffi() {
      stop("LocalResultTableOutputUnknown attempt-id=" + attempt_id)
    }
    match receiver.write_table(local_result_row_frame_limit(max_output)) {
      Err(_) => stop("LocalResultTableOutputUnknown attempt-id=" + attempt_id)
      Ok(_) => ()
    }
    if receiver.close() is Err(_) {
      stop("LocalReadSessionCleanupPending attempt-id=" + attempt_id)
    }
    return ""
  }
  let sink_result = if file_destination is Some(_) {
    binding.install_file_result_sink(session, max_output).map_err(_ => ())
  } else {
    native_local_stdout_sink(session, max_output).map_err(_ => ())
  }
  let sink = match sink_result {
    Ok(value) => value
    Err(_) => {
      if session.close() is Err(_) {
        stop("LocalReadSessionCleanupPending attempt-id=" + attempt_id)
      }
      stop("LocalReadSinkUnavailable attempt-id=" + attempt_id)
    }
  }
  retained.result_sink = Some(sink)
  native_timing_begin(26)
  defer native_timing_end(26)
  let mut result : String? = None
  while true {
    match sink.poll() {
      Ok(SinkProgress) => ()
      Ok(SinkComplete(receipt)) => {
        if file_destination is Some(_) && receipt.recovered_commit is Some(_) {
          // File output still has its independent current Store/egress check.
          result = Some("LocalReadConfirmationUnknown")
        }
        break
      }
      Ok(SinkFailed(_, _)) => {
        result = Some("LocalReadInterrupted")
        break
      }
      Err(_) => {
        result = Some("LocalReadConfirmationUnknown")
        break
      }
    }
  }
  // Close this exact handle; no new read, repeated write or receipt retry.
  if sink.close() is Err(_) {
    stop("LocalReadSessionCleanupPending attempt-id=" + attempt_id)
  }
  if result is Some(reason) {
    if refusal.val is Some(issue) {
      stop(local_read_issue(issue) + " attempt-id=" + attempt_id)
    }
    stop(reason + " attempt-id=" + attempt_id + " lookup=delivery-attempt")
  }
  if file_destination is Some(_) {
    let lookup = match sink.lookup_completed_attempt() {
      Ok(Some(value)) => value
      _ => stop("LocalReadConfirmationUnknown attempt-id=" + attempt_id)
    }
    return binding.completed_file_receipt_in_original_read(
        captured_selection, request, lookup,
      )
      |> local_result_read_value
  }
  ""
}
