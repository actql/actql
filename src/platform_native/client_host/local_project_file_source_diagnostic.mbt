///|
// A test-only physical sink receives closed labels and scalar usage after
// a refusal. It gets no path, row, request body, credentials or Read.
fn record_project_file_source_failure(
  acquisition : @host.ClientKeyedAcquisition,
  request : @host.ClientKeyedRequest,
  ledger : @resources.Ledger,
  phase : String,
  kind : () -> String,
) -> Unit {
  if !project_file_source_failure_enabled() {
    return
  }
  let now = native_file_monotonic_now()
  let subject = @checked.source_execution_subject(
    @host.client_keyed_acquisition_check(acquisition),
  )
  let (task, step) = match
    @host.client_keyed_acquisition_coordinates(acquisition) {
    Some((_, task, step)) => (Json(task), Json(step))
    None => (Json::null(), Json::null())
  }
  let limits = @resources.ledger_limits(ledger)
  let usage = @resources.ledger_usage(ledger)
  let record : Json = {
    "diagnostic": "project_file_source_failure",
    "stage": subject.stage,
    "task": task,
    "source_input": subject.input,
    "join_step": step,
    "phase": phase,
    "kind": kind(),
    "monotonic_ms": now.to_string(),
    "lookup": @host.client_keyed_request_refusal_budget(request, now),
    "ledger_remaining": {
      "planning_work": Int32::max(0, limits.planning_work - usage.planning_work),
      "attempts": Int64::max(
        0L,
        limits.attempts.to_int64() -
        usage.attempts.to_int64() -
        usage.reserved_attempts.to_int64(),
      ).to_string(),
      "holdings": Int32::max(0, limits.holdings - usage.holdings),
      "transfer_bytes": Int64::max(
        0L,
        limits.transfer_bytes -
        usage.transferred_bytes -
        usage.uncertain_transfer_bytes -
        usage.reserved_transfer_bytes,
      ).to_string(),
      "retained_bytes": Int64::max(
        0L,
        limits.retained_bytes -
        usage.held_bytes -
        usage.reserved_retention_bytes,
      ).to_string(),
      "execution_bytes": Int64::max(
        0L,
        limits.execution_bytes - usage.reserved_execution_bytes,
      ).to_string(),
    },
  }
  emit_project_file_source_failure(record.stringify())
}

///|
fn NativeLocalSiteKeyedRequest::record_project_file_failure(
  self : Self,
  phase : String,
  kind : () -> String,
) -> Unit {
  record_project_file_source_failure(
    self.acquisition,
    self.request,
    self.ledger,
    phase,
    kind,
  )
}

///|
fn[T, E] NativeLocalSiteKeyedRequest::observe_project_file_failure(
  self : Self,
  phase : String,
  result : Result[T, E],
  kind : (E) -> String,
) -> Result[T, E] {
  if result is Err(issue) {
    self.record_project_file_failure(phase, () => kind(issue))
  }
  result
}

///|
fn project_file_lookup_failure_kind(
  issue : @host.ClientKeyedRequestIssue,
) -> String {
  match issue {
    LookupLimit(name) =>
      match name {
        "duration_ms"
        | "work"
        | "missing_policy"
        | "network_attempts"
        | "request_bytes_per_attempt"
        | "total_request_bytes"
        | "total_response_wire_bytes"
        | "total_response_decoded_bytes" => "LookupLimit(" + name + ")"
        _ => "LookupLimit"
      }
    Physical(limit) => "Physical(" + @debug.to_string(limit) + ")"
    ForeignLeft => "ForeignLeft"
    InvalidObservation => "InvalidObservation"
    LookupIncomplete => "LookupIncomplete"
    Assembly(_) => "Assembly"
    _ => "KeyedRequestIssue"
  }
}

///|
fn project_file_row_failure_kind(issue : @rows.RowHostIssue) -> String {
  match issue {
    Physical(limit) => "Physical(" + @debug.to_string(limit) + ")"
    PhysicalCapacity(_) => "PhysicalCapacity"
    ForeignDeclaration => "ForeignDeclaration"
    InvalidState => "InvalidState"
    Attempt(_) => "Attempt"
    Source(_) => "Source"
    SourceEvidence(_) => "SourceEvidence"
    Evidence(_) => "Evidence"
    _ => "RowHostIssue"
  }
}

///|
fn project_file_read_failure_kind(
  issue : NativeLocalSourceReadFailure,
) -> String {
  match issue {
    FileContentStoreCapacity => "FileContentStoreCapacity"
    FileReadLimit(limit) => "FileReadLimit(" + @debug.to_string(limit) + ")"
    FileCapacity(_) => "FileCapacity"
    FileFilesystem(issue) =>
      "FileFilesystem(" + project_file_filesystem_failure_kind(issue) + ")"
    AccountDenied => "AccountDenied"
    SourceUnavailable => "SourceUnavailable"
    _ => "SourceReadFailure"
  }
}

///|
fn project_file_filesystem_failure_kind(
  issue : @filesystem.NativeFilesystemIssue,
) -> String {
  match issue {
    RootOpen(_) => "Filesystem(RootOpen)"
    Read(_) => "Filesystem(Read)"
    Lock(_) => "Filesystem(Lock)"
    GenerationMismatch => "Filesystem(GenerationMismatch)"
    InvalidReadSize => "Filesystem(InvalidReadSize)"
    IncompleteRead => "Filesystem(IncompleteRead)"
    ReaderClosed => "Filesystem(ReaderClosed)"
    CapacityExceeded => "Filesystem(CapacityExceeded)"
    _ => "Filesystem"
  }
}

///|
fn project_file_adoption_failure_kind(
  issue : NativeLocalAdoptionIssue,
) -> String {
  match issue {
    Filesystem(failure) => project_file_filesystem_failure_kind(failure)
    ReadAcquisitionFailure(_) => "ReadAcquisitionFailure"
    ReadPending(_, failure) =>
      "ReadPending(" + project_file_filesystem_failure_kind(failure) + ")"
    _ => "OriginalReadRefused"
  }
}

///|
fn project_file_authorization_failure_kind(
  issue : NativeClientValuesWorkIssue,
) -> String {
  match issue {
    SourceAccountDenied => "SourceAccountDenied"
    AuthorizationDenied => "AuthorizationDenied"
    SourceDelegationUnavailable => "SourceDelegationUnavailable"
    OriginalOperation(Some(nested), _) =>
      "OriginalOperation(" +
      project_file_authorization_failure_kind(nested) +
      ")"
    OriginalOperation(None, _) => "OriginalOperation"
    Start(NeedsOriginalReconciliation) => "Start(NeedsOriginalReconciliation)"
    Start(Journal(Physical(@sqlite.Collision))) =>
      "Start(Journal(Physical(Collision)))"
    Start(Journal(Physical(@sqlite.Busy))) => "Start(Journal(Physical(Busy)))"
    Start(Journal(_)) => "Start(Journal)"
    Journal(Physical(@sqlite.Collision)) => "Journal(Physical(Collision))"
    Journal(Physical(@sqlite.Busy)) => "Journal(Physical(Busy))"
    Journal(_) => "Journal"
    _ => "ValuesWorkIssue"
  }
}

///|
fn project_file_current_failure_kind(
  issue : NativeClientSourceWorkIssue,
) -> String {
  match issue {
    OriginalOperation(nested) =>
      "OriginalOperation(" +
      project_file_authorization_failure_kind(nested) +
      ")"
    AuthorizationDenied => "AuthorizationDenied"
    NeedsOriginalReconciliation => "NeedsOriginalReconciliation"
    OriginalRunNotCurrent => "OriginalRunNotCurrent"
    Journal(Physical(@sqlite.Collision)) => "Journal(Physical(Collision))"
    Journal(Physical(@sqlite.Busy)) => "Journal(Physical(Busy))"
    Journal(_) => "Journal"
    _ => "SourceWorkIssue"
  }
}
