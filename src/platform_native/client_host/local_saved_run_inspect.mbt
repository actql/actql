///|
/// Read the state and its prepared and authorization originals together.
/// This operation only observes the Journal and returns no control grant.
pub fn NativeLocalJournalCapture::inspect_saved_run_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  limits : (Int32, Int32, Int32),
  model_store~ : (@publication_store.Store, String, NativeLocalStoreOperation)? = None,
) -> Result[
  Result[String, NativeClientSavedRunStateIssue],
  NativeLocalAdoptionIssue,
] {
  guard authority.belongs_to_original_run_read(self) &&
    original.scope == authority.scope else {
    return Err(CustodyLost)
  }
  self.with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    let reads = operations.reads
    let observe = (reconcile, candidate) => {
      queries.with_original_journal_snapshot(reads, () => {
        let inspected = host.journal
          .read_selected_saved_run_locked(host.epoch, original, reads)
          .map_err(issue => NativeClientSavedRunStateIssue::Journal(issue))
          .bind(pair => {
            let (submission, run) = pair
            let unobserved = run.unobserved_compute_start(submission)
            candidate(unobserved)
            native_saved_run_inspect(original, run, limits, () => {
              authority.restore_saved_run_in_snapshot(
                submission,
                run,
                operations,
                model_store,
                reconcile_unobserved_start=reconcile && unobserved,
              )
            })
          })
        Ok(inspected)
      })
    }
    // The Model evidence route already owns a Store loan. An ordinary Read
    // can instead use the same original writer entrance as status.
    match model_store {
      None => self.with_saved_run_start_observation(authority, observe)
      Some(_) => observe(false, _ => ())
    }
  })
}

///|
fn native_saved_run_inspect(
  selected : NativeClientOriginalRunSelection,
  run : NativeClientRunRecord,
  limits : (Int32, Int32, Int32),
  restore : () -> Result[
    (NativeClientSavedRunState?, Bool),
    NativeClientRunJournalIssue,
  ],
) -> Result[String, NativeClientSavedRunStateIssue] {
  let definition = @publication.publication_contract_identity(run.definition)
  guard definition ==
    @publication.publication_contract_identity(selected.definition) &&
    @publication.publication_contract_run_definition_scope(run.definition)
    is Some(run_namespace) else {
    return Err(Journal(ForeignRun))
  }
  guard run.run_observation_originals is Some(wire) &&
    run.observation_original is Some(retained) else {
    return Err(Unavailable)
  }
  guard retained.matches(
    wire,
    run.definition,
    Some(@host.client_request_program_cid(run.request)),
  ) else {
    return Err(Journal(CustodyLost))
  }
  let observed = match restore() {
    Ok((Some(value), _)) => value
    Ok((None, true)) => return Err(ModelProofRequired)
    Ok((None, false)) => return Err(Unavailable)
    Err(issue) => return Err(Journal(issue))
  }
  let state = observed.wire()
  let state = if observed.has_published_manifest() {
    guard @host.client_status_journal_only_wire(state) is Some(projected) else {
      return Err(Journal(Encoding))
    }
    projected
  } else {
    state
  }
  let reference : Json = {
    "namespaceId": run_namespace,
    "authorityScopeCid": selected.scope,
    "runDefinitionCid": definition,
  }
  let revision = observed.control_revision()
  guard revision >= 0L && revision <= 2147483647L else {
    return Err(Unavailable)
  }
  // The Run row provides control revision and cancellation. Without a
  // recorded control observation we have no confirmation of a physical stop.
  let control : @publication.RunControlFacts = {
    revision: revision.to_int(),
    cancellation_requested: observed.cancellation_requested(),
    physically_unstarted: false,
    pre_dispatch_failure_confirmed: false,
    physical_close_confirmed: false,
  }
  @publication.project_retained_interactive_run_view(
    run.definition,
    retained.observation.prepared(),
    retained.observation.authorization(),
    reference.stringify(),
    state,
    control,
    limits.0,
    limits.1,
    limits.2,
    static_plan_installed=true,
  ).map_err(issue => {
    match issue {
      RunStateVersionUnsupported => Unavailable
      _ => Journal(Encoding)
    }
  })
}
