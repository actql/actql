///|
#export_name("clientInstalledLocalCancellation")
pub fn client_installed_local_cancellation(
  lease : InstalledLocalSdkLease,
  wire : String,
  record : Bool,
) -> Result[String, String] {
  guard lease.connection.is_open() && lease.original.journal is Some(_) else {
    return Err("ClientConnectionDenied")
  }
  parse_installed_local_cancellation(wire, record).bind(request => {
    lease.original
    .with_installed_source_control_read(journal => {
      journal.retained_adopted_cancellation_in_original_read(request)
    })
    .bind(value => value)
    .map_err(installed_retained_cancellation_issue)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsCancellation")
pub fn client_installed_configured_https_cancellation(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  record : Bool,
) -> Result[String, String] {
  guard original.configured_https_scope is Some(_) else {
    return Err("ClientConnectionDenied")
  }
  parse_installed_local_cancellation(wire, record).bind(request => {
    original
    .with_installed_source_control_read(journal => {
      journal.retained_configured_https_cancellation_in_original_read(
        principal, current_account, request,
      )
    })
    .bind(value => value)
    .map_err(issue => {
      match issue {
        Journal(AuthorizationDenied) => "ClientCancellationDenied"
        _ => installed_retained_cancellation_issue(issue)
      }
    })
  })
}

///|
fn installed_retained_cancellation_issue(
  issue : @installed_host.NativeLocalAdoptionIssue,
) -> String {
  match issue {
    Journal(ChangedIntent | CancellationOperation(ChangedIntent)) =>
      "ClientCancellationIntentConflict"
    Journal(ForeignRun) => "ClientConnectionDenied"
    _ => installed_local_submission_lookup_issue(issue)
  }
}

///|
fn parse_installed_local_cancellation(
  wire : String,
  record : Bool,
) -> Result[@installed_host.NativeRetainedCancellationRequest, String] {
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidCancellationRef")
  }
  guard installed_local_run_ref(parsed) is Some(reference) &&
    parsed is Object(fields) &&
    fields.get("cancelId") is Some(String(cancel_id)) &&
    fields.get("expectedRevision") is Some(Number(revision, ..)) &&
    revision >= 0.0 &&
    revision <= 2147483647.0 &&
    revision.to_int().to_double() == revision else {
    return Err("InvalidCancellationRef")
  }
  let attempt = if record {
    guard fields.get("attemptRef") is Some(Object(invocation)) &&
      invocation.get("operation") is Some(String("cancel")) &&
      invocation.get("attemptId") is Some(String(attempt)) else {
      return Err("InvalidOperationAttemptReference")
    }
    Some(attempt)
  } else {
    None
  }
  Ok({
    namespace_id: reference.namespace_id,
    scope: reference.scope,
    definition_cid: reference.definition_cid,
    cancel_id,
    expected_revision: revision.to_int(),
    attempt_id: attempt,
  })
}

///|
#export_name("clientInstalledLocalCancelRequest")
pub fn client_installed_local_cancel_request(
  lease : InstalledLocalSdkLease,
  request_id : String,
) -> Result[String, String] {
  guard lease.connection.is_open() else { return Err("ClientConnectionDenied") }
  installed_cancel_request(lease.original, request_id, None)
}

///|
#export_name("clientInstalledConfiguredHttpsCancelRequest")
pub fn client_installed_configured_https_cancel_request(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  request_id : String,
) -> Result[String, String] {
  guard original.configured_https_scope is Some(_) else {
    return Err("ClientConnectionDenied")
  }
  installed_cancel_request(
    original,
    request_id,
    Some((principal, current_account)),
  )
}

///|
fn installed_cancel_request(
  original : InstalledLocalRuntime,
  request_id : String,
  subject : (String, () -> Bytes?)?,
) -> Result[String, String] {
  original
  .with_installed_source_control_read(journal => {
    journal.cancel_installed_request_in_original_read(request_id, subject)
  })
  .bind(value => value)
  .map_err(issue => {
    match issue {
      @installed_host.Journal(AuthorizationDenied) | ForeignAccount =>
        "ClientRequestCancellationDenied"
      _ => "ClientRequestCancellationUnavailable"
    }
  })
  .bind(value => {
    guard value is Some(wire) else { return Err("ClientRequestNotFound") }
    Ok(wire)
  })
}
