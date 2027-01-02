///|
// A query refusal is not absence. Only a completed original return permits an
// unknown observation; a pending physical scope remains a command failure.
fn run_availability_query_issue(
  issue : @publication_store.NativePublicationStoreIssue,
) -> Result[@publication.ResultAvailabilityReason, NativeClientRunJournalIssue] {
  match issue {
    @publication_store.OperationRouting(_, _)
    | @publication_store.Database(
      @sqlite.OperationRoutingBefore(_)
      | @sqlite.OperationRoutingAfter(_, _),
    )
    | @publication_store.OperationCleanup(_, _)
    | @publication_store.CleanupPending
    | @publication_store.ReaderBusy
    | @publication_store.Closed => Err(PublicationObservation(issue))
    @publication_store.MalformedClock | @publication_store.ClockRegression =>
      Ok(@publication.ClockUncertain)
    _ => Ok(@publication.StoreQueryFailed)
  }
}

///|
fn observe_run_result_availability(
  journal : NativeClientRunJournal,
  original : NativeClientOriginalRunSelection,
  manifest : @publication.PublicationContract,
  store : @publication_store.Store,
  namespace_id : String,
  write : NativeClientBorrowedJournalWrite,
  policy_originals : String?,
  name : String,
  observed_at : String,
  observed_clocks : Array[(String, String)],
) -> Result[@publication.ResultAvailability, NativeClientRunJournalIssue] {
  let (retention, clock, trusted_at) = match
    store.observe_original_result_status(
      write.rows,
      namespace_id,
      original.scope,
      @publication.publication_contract_identity(original.definition),
      name,
      observed_at,
      {
        wire_bytes: @host.CLIENT_RESULT_METADATA_BYTES,
        nodes: 8192,
        depth: 64,
      },
      resolved => {
        if @publication.publication_contract_identity(resolved.result_manifest) !=
          @publication.publication_contract_identity(manifest) {
          return Err(NativeClientRunJournalIssue::CustodyLost)
        }
        journal
        .select_publication_policy(
          policy_originals,
          OriginalRequest,
          resolved.read.effective_data_policy_cid,
        )
        .map(_ => ())
      },
    ) {
    Ok(Ok(Some(value))) => value
    Ok(Ok(None)) =>
      return Ok({
        name,
        state: @publication.Unavailable,
        reason: @publication.NotPublished,
      })
    Ok(Err(PublicationPolicy(@checked.MissingDependency))) =>
      return Ok({
        name,
        state: @publication.Unavailable,
        reason: @publication.PolicyUnavailable,
      })
    Ok(Err(issue)) => return Err(issue)
    Err(issue) =>
      return run_availability_query_issue(issue).map(reason => {
        name,
        state: @publication.Unknown,
        reason,
      })
  }
  observed_clocks.push((clock, trusted_at))
  let retention = match
    @publication.result_read_availability(manifest, name, retention, trusted_at) {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(DeliveryIssuance(issue)))
  }
  match retention {
    "available" =>
      Ok({
        name,
        state: @publication.Available,
        reason: @publication.ConfirmedPresent,
      })
    "retention_expired" | "delete_due" =>
      // A retention endpoint is not an observation that deletion occurred.
      Ok({
        name,
        state: @publication.Unavailable,
        reason: @publication.RetentionExpired,
      })
    _ => Err(CustodyLost)
  }
}

///|
fn run_observation_store_binding(
  store : @publication_store.Store,
  namespace_id : String,
) -> Result[String, NativeClientRunJournalIssue] {
  let (authority, device, inode) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  installed_publication_binding(namespace_id, authority, device, inode)
}

///|
priv struct NativeLocalAvailabilitySnapshot {
  prior : NativeClientSavedRunState
  publication_binding : String?
  policy_originals : String?
}

///|
fn NativeLocalHostConnection::observe_original_run_availability(
  self : NativeLocalHostConnection,
  capture : NativeLocalJournalCapture,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  operation : NativeLocalStoreOperation,
  observed_at : String,
  queries : NativeLocalJournalReadQueries,
  write : NativeClientBorrowedJournalWrite,
  observed_clocks : Array[(String, String)],
) -> Result[
  Result[
    (
      NativeClientSavedRunState,
      (@publication.PublicationContract, String, String)?,
    ),
    NativeClientSavedRunStateIssue,
  ],
  NativeLocalAdoptionIssue,
] {
  if namespace_id.is_empty() ||
    !physical_equal(operation.receiver.capture, capture) ||
    !(operation.receiver.domain is StoreRunObservationDomain) {
    return Ok(Err(Journal(ForeignRun)))
  }
  let bridge = match operation.sqlite_original() {
    Ok(value) => value
    Err(_) => return Ok(Err(Journal(CustodyLost)))
  }
  if !store.matches_original_operation(bridge) {
    return Ok(Err(Journal(ForeignRun)))
  }
  let operations = queries.operation_access()
  let reads = operations.reads
  // Observe the same retained Run and Result binding in a single SQLite Read.
  // Authenticating its saved identity does not advance the submission clock.
  let snapshot : Result[
    Result[NativeLocalAvailabilitySnapshot, NativeClientSavedRunStateIssue],
    NativeLocalAdoptionIssue,
  ] = queries.with_original_journal_snapshot(reads, () => {
    if !authority.current_for(self.journal, original.request) {
      return Ok(Err(Journal(AuthorizationDenied)))
    }
    let selected = self.journal
      .read_selected_saved_run_locked(self.epoch, original, reads)
      .bind(pair => {
        let (submission, run) = pair
        if @publication.publication_contract_identity(run.definition) !=
          @publication.publication_contract_identity(original.definition) {
          return Err(ForeignRun)
        }
        authority
        .restore_saved_run_in_snapshot(
          submission,
          run,
          operations,
          Some((store, namespace_id, operation)),
          ObserveSavedStart,
        )
        .map(result => (result, run))
      })
    match selected {
      Err(issue) if issue.requires_transaction_reconciliation() =>
        Err(Journal(issue))
      Err(issue) => Ok(Err(Journal(issue)))
      Ok(((None, true), _)) => Ok(Err(ModelProofRequired))
      Ok(((None, false), _)) => Ok(Err(Unavailable))
      Ok(((Some(prior), _), run)) => {
        if prior.original is Some(state) &&
          state.original_manifest() is Some(_) &&
          run.run_observation_originals is None {
          return Ok(Err(Journal(CustodyLost)))
        }
        Ok(
          Ok({
            prior,
            publication_binding: run.publication_binding,
            policy_originals: run.publication_policy_originals,
          }),
        )
      }
    }
  })
  snapshot.map(selected => {
    selected.bind(value => {
      self.project_original_run_availability(
        authority, original, store, namespace_id, observed_at, write, value, observed_clocks,
      )
    })
  })
}

///|
fn NativeLocalHostConnection::project_original_run_availability(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  observed_at : String,
  write : NativeClientBorrowedJournalWrite,
  snapshot : NativeLocalAvailabilitySnapshot,
  observed_clocks : Array[(String, String)],
) -> Result[
  (
    NativeClientSavedRunState,
    (@publication.PublicationContract, String, String)?,
  ),
  NativeClientSavedRunStateIssue,
] {
  let { prior, publication_binding, policy_originals, } = snapshot
  // A pending Checkpoint has no published Result Manifest to observe.
  guard prior.original is Some(prior_original) &&
    prior_original.original_manifest() is Some(manifest) else {
    return Ok((prior, None))
  }
  let binding = match run_observation_store_binding(store, namespace_id) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  if publication_binding != Some(binding) {
    return Err(Journal(ForeignRun))
  }
  let names = match @publication.manifest_result_names(manifest) {
    Ok(value) => value
    Err(issue) =>
      return Err(Journal(PublicationObservation(DeliveryIssuance(issue))))
  }
  let observations = []
  for name in names {
    match
      observe_run_result_availability(
        self.journal,
        original,
        manifest,
        store,
        namespace_id,
        write,
        policy_originals,
        name,
        observed_at,
        observed_clocks,
      ) {
      Ok(value) => observations.push(value)
      Err(issue) => return Err(Journal(issue))
    }
  }
  if !authority.current_for(self.journal, original.request) {
    return Err(Journal(AuthorizationDenied))
  }
  let run_id = match @publication.run_definition_run_id(original.definition) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  let wire = match
    @publication.issue_succeeded_run_state(
      run_id,
      observed_at,
      names,
      observations,
      names.map(_ => observed_at),
      65536,
      8192,
      64,
    ) {
    Ok(value) => value
    Err(_) => return Err(Journal(CustodyLost))
  }
  Ok((prior, Some((manifest, wire, binding))))
}
