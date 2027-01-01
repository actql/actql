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
fn local_require_values_policy_originals(
  original : LocalCommandBusinessPreparation,
  retained : Result[
    @local_host.NativeClientRunRecord,
    @local_host.NativeLocalAdoptionIssue,
  ],
) -> Unit raise ClientStop {
  let retained = local_business_policy_result(original.original, retained)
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
