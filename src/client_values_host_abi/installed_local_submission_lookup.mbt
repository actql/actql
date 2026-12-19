///|
fn installed_local_submission_lookup_issue(
  issue : @installed_host.NativeLocalAdoptionIssue,
) -> String {
  match issue {
    Journal(
      AuthorizationDenied
      | Epoch(AuthorizationDenied | ScopeMismatch | Unverifiable),
    ) => "ClientConnectionDenied"
    _ => "ClientHostFailure"
  }
}

///|
fn installed_local_submission_lookup_projection(
  journal : @installed_host.NativeLocalJournalCapture,
  ref_json : Json,
  observed : @installed_host.NativeClientSubmittedIntentLookup,
  namespace_id : String,
  scope : String,
  read : () -> Result[
    @installed_host.NativeLocalPolicyAuthority,
    @installed_host.NativeLocalRunReadAdmissionIssue,
  ],
) -> Result[Json, String] {
  guard observed is Submitted(record) else {
    guard @host.client_submission_lookup_problem_code(None) is Some(code) else {
      return Err("ClientHostFailure")
    }
    return Ok({
      "kind": "unresolvable",
      "submissionRef": ref_json,
      "problem": { "code": code },
    })
  }
  let intent = @installed_host.native_client_submitted_intent(record)
  let outcome = match
    @installed_host.native_local_submission_record_phase(record) {
    AlreadyAdmitted(admission) => {
      let authority = match read() {
        Ok(value) => value
        Err(RunReadDenied) => return Err("ClientConnectionDenied")
        Err(RunReadScope(issue)) =>
          return Err(installed_local_submission_lookup_issue(issue))
        Err(RunReadUnavailable) => return Err("ClientHostFailure")
      }
      guard authority.run_read_scope() == scope &&
        authority.belongs_to_original_run_read(journal) else {
        return Err("ClientConnectionDenied")
      }
      // The Native Submission reader has already validated this stored
      // admission and its original Run in the selected Journal.
      installed_local_ready_outcome(
        admission,
        @installed_host.native_client_submitted_intent_reference(record),
        intent,
        namespace_id,
        scope,
      ).map_err(_ => "ClientHostFailure")
    }
    AwaitingAdmission =>
      Ok({
        "kind": "preparing",
        "submissionRef": ref_json,
        "intentCid": @host.client_submitted_intent_cid(intent),
      })
    PreparationRefused =>
      installed_local_preparation_failed_outcome(record, ref_json)
  }
  outcome.bind(reply => {
    guard @installed_host.native_client_submitted_restart_history(record)
      is Some((prior, acknowledgement)) else {
      return Ok(reply)
    }
    guard reply is Object(fields) else { return Err("ClientHostFailure") }
    let previous = @json.parse(prior) catch {
      _ => return Err("ClientHostFailure")
    }
    fields["unresolvedHistory"] = {
      "submissionRef": previous,
      "acknowledgement": acknowledgement,
    }
    Ok(reply)
  })
}

///|
fn installed_local_preparation_failed_outcome(
  record : @installed_host.NativeClientSubmittedIntentRecord,
  ref_json : Json,
) -> Result[Json, String] {
  // A first-row refusal needs its separate attempt proof for disclosure.
  guard @installed_host.native_client_submitted_intent_revision(record) > 0L &&
    @installed_host.native_client_submitted_preparation_problem(record)
    is Some(problem) else {
    return Err("ClientHostFailure")
  }
  Ok(
    installed_local_preparation_problem_outcome(
      ref_json,
      @installed_host.native_client_submitted_intent(record),
      problem,
    ),
  )
}

///|
fn installed_local_preparation_problem_outcome(
  reference : Json,
  intent : @host.ClientSubmittedIntent,
  problem : (String, String),
) -> Json {
  let (code, classification) = @host.client_submission_problem_without_report(
    problem.0,
    problem.1,
  )
  {
    "kind": "preparation_failed",
    "submissionRef": reference,
    "intentCid": @host.client_submitted_intent_cid(intent),
    "problem": { "code": code, "classification": classification },
  }
}

///|
#export_name("clientInstalledLocalLookupSubmission")
pub fn client_installed_local_lookup_submission(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : Double,
) -> Result[String, String] {
  guard lease.connection.is_open() else { return Err("ClientConnectionDenied") }
  lookup_installed_submission(lease.original, AdoptedLocal, wire, now)
}

///|
#export_name("clientInstalledConfiguredHttpsLookupSubmission")
pub fn client_installed_configured_https_lookup_submission(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  installed_realization : String,
  current_account : () -> Bytes?,
  wire : String,
  now : Double,
) -> Result[String, String] {
  guard original.configured_https_scope is Some(_) else {
    return Err("ClientConnectionDenied")
  }
  lookup_installed_submission(
    original,
    ConfiguredHttps(
      authenticated_principal, installed_realization, current_account,
    ),
    wire,
    now,
  )
}

///|
fn lookup_installed_submission(
  original : InstalledLocalRuntime,
  authority : InstalledLocalSubmitAuthority,
  wire : String,
  now : Double,
) -> Result[String, String] {
  guard original.journal is Some(journal) && original.submission is None else {
    return Err("ClientConnectionDenied")
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidSubmissionRef")
  }
  guard parsed is Object(request) &&
    request.get("submissionRef") is Some(ref_json) &&
    @installed_host.admit_native_client_submission_reference(
      ref_json.stringify(),
    )
    is Ok(reference) else {
    return Err("InvalidSubmissionRef")
  }
  journal
  .with_original_read(_ => {
    let policy = match installed_local_submit_policy(journal, authority) {
      Ok(value) => value
      Err(
        Journal(issue)
        | ConfiguredHttpsWrite(ConfiguredHttpsWriteAdoption(issue)),
      ) => return Err(installed_local_submission_lookup_issue(issue))
      Err(
        ConfiguredHttpsWrite(
          ConfiguredHttpsWriteDenied
          | ConfiguredHttpsWriteDecision(_),
        ),
      ) => return Err("ClientConnectionDenied")
      Err(_) => return Err("ClientHostFailure")
    }
    guard policy.sdk_publication_store() is Some(installation) else {
      return Err("ClientHostFailure")
    }
    let (principal, connection) = policy.subjects()
    let https_write = policy.configured_https_write()
    let scope = match
      https_write
      .map(selected => Ok(selected.0))
      .unwrap_or_else(() => {
        journal.authority_scope_cid_in_original_read(principal, connection)
      }) {
      Ok(value) => value
      Err(issue) => return Err(installed_local_submission_lookup_issue(issue))
    }
    journal
    .lookup_submitted_intent_in_original_read(
      principal,
      connection,
      scope,
      reference,
      now,
      https_write=https_write.map(selected => selected.1),
    )
    .map_err(installed_local_submission_lookup_issue)
    .bind(observed => {
      installed_local_submission_lookup_projection(
        journal,
        ref_json,
        observed,
        installation.namespace_id,
        scope,
        () => {
          match authority {
            AdoptedLocal =>
              journal.admit_run_read_in_original_read(principal, connection)
            ConfiguredHttps(authenticated, _, account) =>
              match account() {
                Some(current) =>
                  journal.admit_configured_https_run_read_in_original_read(
                    authenticated, current,
                  )
                None => Err(RunReadDenied)
              }
          }
        },
      ).map(reply => reply.stringify())
    })
  })
  .map_err(installed_local_submission_lookup_issue)
  .bind(reply => reply)
}
