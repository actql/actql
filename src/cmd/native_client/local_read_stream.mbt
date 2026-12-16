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
/// Read the existing SDK Product by the same full reference accepted by its
/// attach operation. The delivery attempt stays on the original Result owner.
async fn LocalCommandPreparationOriginal::execute_adopted_reference_read(
  self : Self,
  parent : String,
  runtime : LocalPackagedRuntime,
  input_root : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  let format = local_result_format(child)
  if format == "arrow" {
    stop("LocalArrowResultRequiresResultCommand")
  }
  let result_name = required(child, "result-name")
  let attempt_id = required(child, "attempt-id")
  let purpose = optional(child, "purpose")
  let max_output = optional(child, "max-output-bytes").map(text => {
    let value : Int64 = @string.from_str(text) catch {
      _ => stop("invalid integer option --max-output-bytes")
    }
    if value <= 0L {
      stop("invalid integer option --max-output-bytes")
    }
    value
  })
  guard result_name.length() <= 128 &&
    attempt_id.length() <= 256 &&
    !(purpose is Some(value) && value.length() > 256) &&
    !(max_output is Some(value) && value > 536870912L) else {
    stop("InvalidLocalReadSelection")
  }
  guard self.native_storage.publication_snapshot_bytes is Some(_) &&
    self.native_storage.journal_shared_wal_bytes > 0L else {
    stop("LocalPublicationOriginalStorageUnavailable")
  }
  let quote = local_host_metadata_price(
    local_host_metadata_units(9L, 42L, 5L, 2L * parent.length().to_int64()),
  )
  command_preparation_result(
    self.prepare_host_metadata(quote, quote),
    stage=Some("adopted-result-metadata"),
  )
  let roles = @run_host.client_local_product_sdk_settings()
  self.prepare_sdk_product_journal(parent, parent + "/source", roles, false)
  self.prepare_publication_entrance(parent)
  self.read_saved_stdout((_, capture) => {
    let reference = json_file(input_root, required(child, "ref-file"), 4096L)
    guard wire_run_ref_shape(reference) &&
      reference is Object(fields) &&
      json_text(fields, "namespaceId") is Some(namespace_id) &&
      json_text(fields, "authorityScopeCid") is Some(scope) &&
      json_text(fields, "runDefinitionCid") is Some(definition_cid) else {
      stop("LocalOriginalRunReferenceMismatch")
    }
    let adopted = self.adopted_result_settings(capture, roles, runtime)
    guard adopted.run.namespace_id == namespace_id else {
      stop("LocalOriginalRunReferenceMismatch")
    }
    let (principal, connection) = adopted.policy.subjects()
    let (original, _) = local_result_host_value(
      capture.lookup_retained_sdk_run_in_original_read(
        principal, connection, namespace_id, scope, definition_cid,
      ),
      "saved Run",
    )
    if optional(child, "submission-ref-file") is Some(path) {
      let supplied = @local_host.admit_native_client_submission_reference(
        text_file(input_root, path, 4096L),
      ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
      if @local_host.native_client_submission_reference_wire(supplied) !=
        @local_host.native_client_submission_reference_wire(
          original.reference(),
        ) {
        stop("LocalOriginalRunReferenceMismatch")
      }
    }
    guard self.host is Some(physical) &&
      self.pair is Some(pair) &&
      physical.borrow_local_host_sqlite(pair) is Ok(sqlite) &&
      self.business is Some(business) &&
      business.profile.kind is SavedResultRead &&
      business.operation is Some(operation) else {
      stop("LocalReadOriginalCustodyUnavailable")
    }
    let binding = local_requested_saved_read_binding(
      self,
      capture,
      adopted.policy,
      original,
      namespace_id,
      result_name,
    )
    let parameters = binding.disclosure_parameters() |> local_result_read_value
    if max_output is Some(limit) && limit > parameters.max_output_bytes {
      stop(local_read_issue(SelectionMismatch) + " attempt-id=" + attempt_id)
    }
    command_preparation_result(
      operation.activate().map_err(issue => CommandStoreOperation(issue)),
    )
    let store = self.open_business_store(
      sqlite,
      parent,
      adopted.run,
      adopted.managed,
    )
    {
      binding,
      run: original,
      store,
      namespace_id,
      request: {
        principal_id: principal,
        purpose: purpose.unwrap_or(parameters.purpose),
        result_name,
        attempt_id,
        format,
        chunk_bytes: 16384,
        max_output_bytes: max_output,
        limits: { wire_bytes: 65536, nodes: 8192, depth: 64, },
      },
      max_row_bytes: local_result_row_frame_limit(
        max_output.unwrap_or(parameters.max_output_bytes),
      ),
    }
  })
}

///|
fn local_requested_saved_read_binding(
  owner : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  policy : @local_host.NativeLocalRunPolicyBinding,
  original : @local_host.NativeClientOriginalRunSelection,
  namespace_id : String,
  result_name : String,
) -> @local_host.NativeLocalReadPolicyBinding raise ClientStop {
  match
    capture.bind_requested_original_result_read_in_original_read(
      policy,
      original,
      None,
      namespace_id,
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
}

///|
// Payload and metadata lookup remain separate operations. An existing attempt
// is never reopened, even after a lost start reply or uncertain sink ACK.
fn prepare_local_saved_read(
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
) -> LocalSavedResultRead raise ClientStop {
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
  let binding = local_requested_saved_read_binding(
    owner,
    capture,
    policy,
    original,
    selected.namespace_id,
    result_name,
  )
  let parameters = binding.disclosure_parameters() |> local_result_read_value
  if max_output > parameters.max_output_bytes {
    stop(local_read_issue(SelectionMismatch) + " attempt-id=" + attempt_id)
  }
  {
    binding,
    run: original,
    store,
    namespace_id: selected.namespace_id,
    request: {
      principal_id: settings.principal,
      purpose,
      result_name,
      attempt_id,
      format,
      chunk_bytes: 16384,
      max_output_bytes: Some(max_output),
      limits: { wire_bytes: 65536, nodes: 8192, depth: 64, },
    },
    max_row_bytes: local_result_row_frame_limit(max_output),
  }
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
) -> String raise ClientStop {
  let attempt_id = request.attempt_id
  guard retained.store is Some(actual) &&
    physical_equal(actual, store) &&
    retained.operation is Some(_) &&
    retained.store_root_operation is Some(_) &&
    (
      retained.result_binding is None ||
      (
        material is Some(_) &&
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
    prepare_first_delivery=if store.uses_combined_publication() {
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
  if prior is Some(_) {
    stop(
      "LocalReadAttemptAlreadyStarted attempt-id=" +
      attempt_id +
      " lookup=delivery-attempt",
    )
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
        let reason = match (store.uses_combined_publication(), issue) {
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
  let sink_result = native_local_stdout_sink(session, max_output)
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
      Ok(SinkComplete(_)) => break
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
  ""
}
