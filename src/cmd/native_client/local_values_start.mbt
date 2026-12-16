///|
// Preserve the original pre-Start refusal for an empty publication allowance.
// This validates configuration only; the live work supplies all plan bounds.
fn local_values_publication_payload_limit(
  run : LocalRunInstallation,
) -> Int32 raise ClientStop {
  let bytes = run.result_payload_bytes.to_int()
  if bytes < 1 {
    stop("LocalValuesPublicationLimit")
  }
  bytes
}

///|
// A source-free Run retains its installed Result Policy before its first-start
// claim, whether or not a separate read installation is enabled. Missing
// originals on an already started Run are not backfilled by this caller.
fn local_retain_values_policy_originals(
  original : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  request : @run_host.ClientRequestIdentity,
  prepared : @run_host.PreparedClientProgram,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  admitted_current~ : Bool = false,
) -> Unit raise ClientStop {
  let retained = if admitted_current {
    original.capture
    .retain_admitted_values_policy_in_original_read(
      settings.principal,
      settings.connection,
      original.scope,
      request,
      prepared,
      compiled,
      definition,
    )
    .unwrap_or_else(() => stop("LocalSubmissionAuthorizationDenied"))
  } else {
    original.capture.retain_publication_policy_in_original_read(
      settings.principal,
      settings.connection,
      request,
      prepared,
      compiled,
      definition,
    )
  }
  local_require_values_policy_originals(original, retained)
}

///|
fn local_require_values_policy_originals(
  original : LocalCommandBusinessPreparation,
  retained : Result[
    @local_host.NativeClientRunRecord,
    @local_host.NativeLocalAdoptionIssue,
  ],
) -> Unit raise ClientStop {
  let retained = local_business_policy_result(original, retained)
  match retained {
    Ok(_) => ()
    Err(PublicationPolicy(@checked.MissingDependency)) =>
      stop("LocalResultPolicyOriginalsMissing")
    Err(PublicationPolicy(@checked.BudgetExceeded) | CapacityExceeded) =>
      stop("LocalResultPolicyOriginalsLimit")
    Err(AuthorizationDenied) => stop("LocalResultPolicyAuthorityDenied")
    Err(Fenced) => stop("LocalResultPolicyOriginalsFenced")
    Err(CustodyLost | PublicationPolicy(@checked.ForeignBody)) =>
      stop("LocalResultPolicyOriginalsCustodyLost")
    Err(_) => stop("LocalResultPolicyOriginalsUnavailable")
  }
}
