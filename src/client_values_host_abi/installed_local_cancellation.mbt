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
  if record && lease.original.saved_runs_only() {
    return Err("LocalSourceOriginalUnavailable")
  }
  parse_installed_local_cancellation(wire, record).bind(request => {
    let reply = lease.original.with_installed_cancellation_read((
      journal,
      retain_review,
    ) => {
      journal.retained_adopted_cancellation_in_original_read(
        request,
        retain_review~,
      )
    })
    installed_retained_cancellation_reply(request, reply)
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
    let reply = original.with_installed_cancellation_read((
      journal,
      retain_review,
    ) => {
      journal.retained_configured_https_cancellation_in_original_read(
        principal,
        current_account,
        request,
        retain_review~,
      )
    })
    installed_retained_cancellation_reply(request, reply)
  })
}

///|
fn installed_retained_cancellation_reply(
  request : @installed_host.NativeRetainedCancellationRequest,
  reply : Result[String, @installed_host.NativeLocalAdoptionIssue],
) -> Result[String, String] {
  match reply {
    Err(Journal(AuthorizationDenied)) => {
      if request.attempt_id is Some(attempt) &&
        @host.client_cancellation_authorization_refusal_wire(
          request.namespace_id,
          request.scope,
          request.definition_cid,
          request.cancel_id,
          request.expected_revision,
          attempt,
        )
        is Some(wire) {
        return Ok(wire)
      }
      Err("ClientCancellationDenied")
    }
    other => other.map_err(installed_retained_cancellation_issue)
  }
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
  if lease.original.saved_runs_only() {
    return Err("LocalSourceOriginalUnavailable")
  }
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
  .with_installed_cancellation_read((journal, retain_review) => {
    journal.cancel_installed_request_in_original_read(
      request_id,
      subject,
      retain_review~,
    )
  })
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

///|
fn[T] InstalledLocalRuntime::with_installed_cancellation_read(
  self : Self,
  cancel : (
    @installed_host.NativeLocalJournalCapture,
    (
      @installed_host.NativeCancelledEffectReview,
      @client.ClientLocalRunInstallationData,
    ) -> Unit,
  ) -> Result[T, @installed_host.NativeLocalAdoptionIssue],
) -> Result[T, @installed_host.NativeLocalAdoptionIssue] {
  let retirement = Ref(None)
  let reply = self
    .with_installed_source_control_read(journal => {
      cancel(journal, (review, installation) => {
        retirement.val = Some((review, installation))
      })
    })
    .bind(value => value)
  // The cancellation reply is already durable. Cleanup must not suspend an
  // active Store owner or replace an acknowledged cancellation outcome.
  if reply is Ok(_) &&
    retirement.val is Some((review, installation)) &&
    self.saved_read is None &&
    self.checkpoint_answer is None &&
    self.submissions.is_empty() &&
    self.journal is Some(journal) &&
    self.runtime is Some(runtime) {
    let read = self.own_saved_read(None)
    let retired = journal
      .with_original_read(_ => {
        read.publication_store
        .open(runtime, journal, installation, self.root_primitives)
        .map_err(issue => Submission(issue))
        .bind(store => {
          review
          .retire_in_original_read(journal, store)
          .map_err(issue => Adoption(issue))
        })
      })
      .map_err(issue => Adoption(issue))
      .bind(value => value)
    // A close refusal leaves the same saved Read in the existing close path.
    let _ = self.return_saved_read(read, retired)
  }
  reply
}
