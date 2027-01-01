///|
// This finite product profile uses the actual explicit selection; no directory
// discovery, default profile fabrication or replacement of adopted originals.
fn local_run_policy_binding(
  original : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
) -> @local_host.NativeLocalRunPolicyBinding raise ClientStop {
  if configuration.adopted_sdk() is Some(adopted) {
    return adopted.policy
  }
  let settings = configuration.settings
  guard settings.run_policy_profile_file is Some(profile) &&
    settings.read_file is Some(read) &&
    settings.run_file is Some(run) else {
    stop("LocalRunPolicyOriginalUnavailable")
  }
  local_business_policy_result(
    original,
    capture.bind_run_policy_profile_for_submission_in_original_read(
      settings.principal,
      settings.connection,
      profile,
      read,
      run,
    ),
  ).unwrap_or_else(() => stop("LocalRunPolicyOriginalUnavailable"))
}

///|
// Preserve a combined actual Read/transaction failure on the same command
// carrier. A lost COMMIT reply cannot become a replacement Policy or Run.
fn[T] local_business_policy_result(
  original : LocalCommandPreparationOriginal,
  result : Result[T, @local_host.NativeLocalAdoptionIssue],
) -> Result[T, @local_host.NativeClientRunJournalIssue] raise ClientStop {
  match result {
    Ok(value) => Ok(value)
    Err(@local_host.Journal(issue)) => {
      local_report_submission_failure(@local_host.Journal(issue))
      Err(issue)
    }
    Err(issue) => {
      local_report_submission_failure(issue)
      original.retain_primary(CommandAdoption(issue))
      match issue {
        @local_host.InstallationReadTransactionFailure(_, journal) if journal.requires_transaction_reconciliation() =>
          Err(journal)
        _ => stop("LocalRunPolicyOriginalUnavailable")
      }
    }
  }
}
