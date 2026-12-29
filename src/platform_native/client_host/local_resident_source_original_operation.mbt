///|
/// One installed Source original and the physical binding made from it. SDK
/// adoption uses the original; Work selection uses the same installed pair.
priv struct NativeLocalCooperativeResidentSourceInstallation {
  original : NativeLocalRuntimeSourceOriginal
  source : @resident.ResidentSourceConfiguration
  engine : @native_engine.RegisteredNativeSourceEngine
}

///|
fn native_local_source_installation_problem(
  issue : @resources.LedgerIssue,
) -> (String, String)? {
  match issue {
    AttemptLimit | HoldingLimit | RetentionLimit | ExecutionLimit =>
      Some(("ACTQL_E_EXECUTION_LIMIT", "implementation_limit"))
    _ => None
  }
}

///|
/// A resident acquisition needs read authority before its cost can be
/// considered. Physical execution also needs current authority at its claim.
fn NativeLocalJournalCapture::source_refs_allowed_before_selection(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  allow_source_delegation~ : Bool = false,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  guard @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) else {
    return Err(CustodyLost)
  }
  let sources : Array[String] = []
  let seen : Set[String] = Set([])
  for index in 0..<@host.client_direct_acquisition_occurrence_count(occurrences) {
    guard @host.client_direct_acquisition_occurrence_subject(occurrences, index)
      is Some(subject) &&
      @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
      return Err(CustodyLost)
    }
    if !seen.contains(facts.source_ref) {
      seen.insert(facts.source_ref)
      sources.push(facts.source_ref)
    }
  }
  let allowed = (source_ref : String, outcome : @authorization.AccountOutcome) => {
    match outcome {
      @authorization.Allow(_) => true
      @authorization.Delegate(_) =>
        allow_source_delegation &&
        self.installed_source_answering_authorities(
          policy.principal,
          policy.connection,
          source_ref,
        )
        is Some(_)
      _ => false
    }
  }
  if policy.https_write is Some(write) {
    guard write.authority.configured_https_write_account() is Some(account) else {
      return Err(CustodyLost)
    }
    return Ok(
      authorize_native_local_work_source(
        policy.principal,
        policy.connection,
        ResidentSourceRefs(sources),
        (tuple, _) => {
          if allowed(tuple.resource, self.evaluate_read_account(account, tuple)) {
            Ok(())
          } else {
            Err(OtherDenied)
          }
        },
      )
      is Ok(_),
    )
  }
  self.with_current_adoption_material_in_original_read((host, material, _) => {
    for source in sources {
      match
        self.operation_account(host, material, {
          principal: policy.principal,
          connection: policy.connection,
          resource: source,
          operation: "read",
        }) {
        Ok(outcome) if allowed(source, outcome) => ()
        Ok(_) => return Ok(false)
        Err(issue) => return Err(issue)
      }
    }
    Ok(true)
  })
}
