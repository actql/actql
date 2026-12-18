///|
#export_name("clientInstalledLocalCancellation")
pub fn client_installed_local_cancellation(
  lease : InstalledLocalSdkLease,
  wire : String,
  record : Bool,
) -> Result[String, String] {
  guard lease.connection.is_open() && lease.original.journal is Some(journal) else {
    return Err("ClientConnectionDenied")
  }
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
  let request : @installed_host.NativeRetainedCancellationRequest = {
    namespace_id: reference.namespace_id,
    scope: reference.scope,
    definition_cid: reference.definition_cid,
    cancel_id,
    expected_revision: revision.to_int(),
    attempt_id: attempt,
  }
  journal
  .with_original_read(_ => {
    journal
    .bind_adopted_sdk_run_policy_in_original_read()
    .bind(policy => {
      journal.retained_cancellation_in_original_read(
        policy.subjects(),
        AdoptedCancellationRun(policy),
        request,
        () => {
          guard policy.sdk_publication_store() is Some(store) else {
            return Err(@installed_host.CustodyLost)
          }
          Ok((store.store_authority_cid, store.store_record_bytes))
        },
        _ => Ok(()),
        (identity, result) => {
          @installed_host.retained_cancellation_reply(request, identity, result)
        },
        issue => issue,
      )
    })
  })
  .bind(value => value)
  .map_err(installed_local_submission_lookup_issue)
}
