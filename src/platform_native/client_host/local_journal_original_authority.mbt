///|
// Same Read-owned fixed controls for the existing Effect Journal route. This
// admission runs BEFORE each new accessor/operation/callback bundle exists.
// Keep its full prefix through the row codec and the original Read's return.
// Each claim/fence/dispatch/receipt entry admits before its captured callback;
// neither a successful metadata lookup nor a returned lease pays this cost.
fn NativeLocalJournalCapture::retain_effect_journal_route_controls(
  self : NativeLocalJournalCapture,
  additional_controls~ : Int64 = 0L,
  optional_limit~ : Bool = false,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.closing && self.original_resources is Some(resources) else {
    return Err(OriginalResourceScopePending)
  }
  resources.retain_effect_journal_route_controls(
    additional_controls~,
    optional_limit~,
  )
}

///|
fn NativeLocalJournalOriginalResources::retain_effect_journal_route_controls(
  self : Self,
  additional_controls~ : Int64 = 0L,
  optional_limit~ : Bool = false,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.interrupted &&
    self.active_phase is Some(@arena.HostRead) &&
    additional_controls >= 0L else {
    return Err(OriginalResourceScopePending)
  }
  let controls = effect_journal_route_control_cost
  let controls = match
    @execution.checked_preparation_add_product(
      controls, additional_controls, 1L,
    ) {
    Some(total) => total
    None => return Err(ConfigurationLimit)
  }
  guard @execution.checked_preparation_add_product(
      self.metadata_retained(),
      controls,
      1L,
    )
    is Some(total) else {
    return Err(ConfigurationLimit)
  }
  // Existing non-grant Owner admission checks the unchanged Ledger policy
  // and acquires backing before any callback/bundle below is constructed.
  // Refusal keeps its original resource/cleanup issue and emits no commit.
  match
    self.host.prepare_domain_original_read_construction(
      self.read,
      total,
      total,
      controls,
      optional_limit~,
    ) {
    Ok(_) => self.retain_metadata_total(total)
    Err(issue) => return Err(OriginalResources(@arena.Read(issue)))
  }
  Ok(())
}

///|
fn NativeLocalJournalCapture::retire_original_adoption_observation(
  self : NativeLocalJournalCapture,
  journal : NativeClientRunJournal,
) -> Unit {
  self.clear_read_operation_facts()
  journal.admitted_adoption = None
}

///|
type NativeLocalAdoptionMaterial = @host.ClientLocalAdoptedHostMaterial[
  @sqlite.Database,
  NativeLocalAdoptionIssue,
]

///|
// Only the current captured Read may invoke this observation. The same
// physical Journal queries leave/reenter that Read around every SQLite call;
// snapshot facts may be reused only while the same original remains live.
// No candidate row, cached Allow or physical ACK replaces that original.
fn[T] NativeLocalJournalCapture::with_current_adoption_material_in_original_read(
  self : NativeLocalJournalCapture,
  operation : (
    NativeLocalHostConnection,
    NativeLocalAdoptionMaterial,
    NativeClientJournalOperationAccess,
  ) -> Result[T, NativeLocalAdoptionIssue],
  installation_written~ : Ref[Bool]? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries(
    (host, queries) => {
      self
      .current_original_adoption_material(host, queries)
      .bind(material => operation(host, material, queries.operation_access()))
    },
    installation_written~,
  )
}

///|
fn[T] NativeLocalJournalCapture::with_borrowed_journal_in_original_read(
  self : Self,
  unavailable : () -> Result[T, NativeLocalAdoptionIssue],
  operation : (
    NativeLocalHostConnection,
    NativeLocalAdoptionMaterial,
    NativeClientJournalOperationAccess,
    NativeClientBorrowedJournalWrite,
  ) -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  self.with_borrowed_journal_queries(unavailable, (
    host,
    material,
    queries,
    write,
  ) => operation(host, material, queries.operation_access(), write))
}

///|
fn[T] NativeLocalJournalCapture::with_borrowed_journal_queries(
  self : Self,
  unavailable : () -> Result[T, NativeLocalAdoptionIssue],
  operation : (
    NativeLocalHostConnection,
    NativeLocalAdoptionMaterial,
    NativeLocalJournalReadQueries,
    NativeClientBorrowedJournalWrite,
  ) -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  self.with_original_journal_entries(
    (host, queries) => {
      self
      .current_original_adoption_material(host, queries)
      .bind(_ => unavailable())
    },
    (host, queries, write) => {
      self
      .current_original_adoption_material(host, queries)
      .bind(material => operation(host, material, queries, write))
    },
  )
}

///|
fn NativeLocalJournalCapture::current_original_adoption_material(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
) -> Result[NativeLocalAdoptionMaterial, NativeLocalAdoptionIssue] {
  let admitted = if self.read_operation.may_reuse() &&
    self.read_material is Some(material) {
    self.check_original_read_lifetime().map(_ => material)
  } else {
    native_timing_count(33)
    host.bind_current_adoption_material(() => {
      host.current_adoption_material_with_reads(
        () => self.check_current_in_original_read(),
        reads=Some(queries.access()),
        snapshot_current=Some(() => {
          if self.read_operation.is_invalidated() {
            Err(OriginalResourceScopePending)
          } else {
            self.check_original_read_lifetime()
          }
        }),
      )
    })
  }
  admitted.map(material => {
    if self.read_operation.may_reuse() {
      self.read_material = Some(material)
    }
    material
  })
}

///|
type NativeJournalReadBody[T] = (
  NativeLocalHostConnection,
  NativeLocalJournalReadQueries,
) -> Result[T, NativeLocalAdoptionIssue]

///|
fn[T] NativeLocalJournalCapture::with_original_journal_queries(
  self : NativeLocalJournalCapture,
  operation : NativeJournalReadBody[T],
  installation_written~ : Ref[Bool]? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  self.with_original_journal_entries(
    operation,
    (host, queries, _) => operation(host, queries),
    installation_written~,
  )
}

///|
fn[T] NativeLocalJournalCapture::with_original_journal_loan(
  self : Self,
  operation : (
    NativeLocalHostConnection,
    NativeLocalJournalReadQueries,
    NativeClientBorrowedJournalWrite?,
  ) -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  self.with_original_journal_entries(
    (host, queries) => operation(host, queries, None),
    (host, queries, write) => operation(host, queries, Some(write)),
  )
}

///|
fn[T] NativeLocalJournalCapture::with_original_journal_entries(
  self : Self,
  independent : NativeJournalReadBody[T],
  borrowed : (
    NativeLocalHostConnection,
    NativeLocalJournalReadQueries,
    NativeClientBorrowedJournalWrite,
  ) -> Result[T, NativeLocalAdoptionIssue],
  installation_written~ : Ref[Bool]? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  if self.closing || self.read_operation_issue is Some(_) {
    return Err(
      self.read_operation_issue.unwrap_or(OriginalResourceScopePending),
    )
  }
  guard self.opening is JournalAcquired(host) &&
    self.original_resources is Some(original) &&
    !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) else {
    return Err(OriginalResourceScopePending)
  }
  if self.read_operation.is_invalidated() {
    return Err(OriginalResourceScopePending)
  }
  let (loan, finish) = match
    original.borrow_combined_journal_queries(host.database) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The public command entry admitted current originals. Retain that material
  // throughout this operation; a trusted query or phase exchange is not an
  // additional Account/configuration admission boundary.
  let queries : NativeLocalJournalReadQueries = {
    original,
    database: host.database,
    crypto: Some(host.epoch.crypto),
    stamp_original: None,
    write_host: Some(host),
    publication_read: loan.read_entry(host.database),
    stamped_write: None,
    failure: None,
    optional_placement: false,
    invalidate_snapshot: table => {
      match @host.client_journal_snapshot_invalidation(table) {
        @host.ReadFence => {
          self.clear_read_evidence_observations()
          self.retire_original_adoption_observation(host.journal)
          host.journal.invalidate_operation_run()
        }
        @host.ReadEvidenceRows => self.clear_read_evidence_observations()
        @host.EpochCustodyRow => host.epoch.invalidate_custody()
        @host.InstallationRows if installation_written is Some(written) =>
          // The explicit installer authenticates its other roles from the
          // same original Account before returning its closed transaction.
          written.val = true
        @host.InstallationRows | @host.AdoptionRow =>
          self.retire_original_adoption_observation(host.journal)
        @host.SubmissionRows => host.journal.invalidate_operation_submission()
        @host.RunRows => host.journal.invalidate_operation_run()
        @host.UnobservedRows => ()
      }
    },
  }
  original.journal_callbacks += 1
  let result = match loan {
    IndependentJournalRead => independent(host, queries)
    BorrowedJournalWrite(write) => borrowed(host, queries, write)
  }
  let returned = finish()
  if !original.finish_run_decode_callback(
      returned is Ok(_) &&
      queries.failure is None &&
      self.read_operation_issue is None &&
      !(result is Err(issue) && issue.requires_transaction_reconciliation()) &&
      !original.interrupted &&
      !host.journal.fenced,
      host.journal,
    ) &&
    queries.failure is None {
    queries.failure = Some(OriginalResourceScopePending)
  }
  let retire_installation_snapshot = installation_written is Some(written) &&
    written.val
  if retire_installation_snapshot {
    host.journal.admitted_adoption = None
  }
  if retire_installation_snapshot ||
    queries.failure is Some(_) ||
    returned is Err(_) ||
    self.read_operation_issue is Some(_) {
    self.clear_read_operation_facts()
  }
  let selected = match (queries.failure, self.read_operation_issue, result) {
    (
      Some(issue),
      _,
      Err(
        Epoch(JournalStepFailed(_, _))
        | Journal(JournalStepFailed(_, _) | Epoch(JournalStepFailed(_, _))),
      ),
    ) => {
      self.read_operation_issue = Some(issue)
      result
    }
    (Some(issue), _, _) => {
      self.read_operation_issue = Some(issue)
      Err(issue)
    }
    (None, Some(issue), _) => Err(issue)
    (None, None, result) => result
  }
  match returned {
    Ok(_) => selected
    Err(issue) => {
      if self.read_operation_issue is None {
        self.read_operation_issue = Some(issue)
      }
      match selected {
        Err(_) => selected
        Ok(_) => Err(issue)
      }
    }
  }
}

///|
fn NativeLocalJournalOriginalResources::bound_journal_route(
  self : Self,
  database : @sqlite.Database,
) -> NativeLocalStoreOperation? {
  match self.combined_store_operation {
    Some(route) if route.bridge is Some(bridge) &&
      database.matches_original_store_operation(bridge) => Some(route)
    _ => None
  }
}

///|
fn NativeLocalJournalOriginalResources::is_active_combined_read(
  self : Self,
  route : NativeLocalStoreOperation,
) -> Bool {
  self.store_operation is Some(active) &&
  physical_equal(active, route.receiver) &&
  active.phase == StoreRouteRead &&
  !active.cleanup &&
  active.ready
}

///|
fn NativeLocalJournalOriginalResources::has_combined_journal_read(
  self : Self,
  database : @sqlite.Database,
  route : NativeLocalStoreOperation,
) -> Bool {
  self.is_active_combined_read(route) &&
  (if database.uses_pinned_local_journal() {
    route.bridge is Some(bridge) &&
    database.matches_original_store_operation(bridge)
  } else {
    journal_database_matches_store_receiver_ffi(database, route.receiver)
  })
}

///|
// Pinned operations use the shared Read phase. The Native provider also owns
// a C flight that can be returned or reentered while the bridge stays bound.
fn NativeLocalStoreOperation::native_journal_read_flight_current(
  self : Self,
  database : @sqlite.Database,
) -> Bool {
  database.uses_pinned_local_journal() ||
  journal_database_matches_store_receiver_ffi(database, self.receiver)
}

///|
fn NativeLocalJournalOriginalResources::borrow_combined_journal_queries(
  self : Self,
  database : @sqlite.Database,
) -> Result[
  (NativeClientJournalLoan, () -> Result[Unit, NativeLocalAdoptionIssue]),
  NativeLocalAdoptionIssue,
] {
  let standalone = () => Ok((IndependentJournalRead, () => Ok(())))
  guard self.bound_journal_route(database) is Some(route) else {
    return standalone()
  }
  if self.store_operation is Some(_) {
    guard self.is_active_combined_read(route) &&
      route.native_journal_read_flight_current(database) else {
      return Err(OriginalResourceScopePending)
    }
    return standalone()
  }
  route
  .begin_captured_journal_read()
  .map_err(journal_store_operation_issue)
  .map(write => {
    (
      BorrowedJournalWrite({ rows: write, publication_confirmation: None, }),
      () => {
        route
        .finish_captured_journal_read()
        .map_err(journal_store_operation_issue)
      },
    )
  })
}

///|
fn journal_store_operation_issue(
  issue : NativeLocalStoreOperationIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    StoreOperationCapture(issue) => issue
    StoreOperationResources(issue) => OriginalResources(issue)
    StoreOperationSqlite(issue) => Physical(issue)
    StoreOperationUnavailable
    | StoreOperationForeignOriginal
    | StoreOperationExecution(_) => OriginalResourceScopePending
  }
}

///|
// Join the accepted request to the current submit authority before allowing
// the caller to claim or observe its original physical start.
fn[T] NativeLocalJournalCapture::with_local_effect_start_authority(
  self : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  principal : String,
  connection : String,
  owner_current : () -> Bool,
  source : (String, String)?,
  operation : (
    NativeClientRunJournal,
    NativeLocalJournalReadQueries,
    () -> Bool,
  ) -> Result[T, NativeLocalAdoptionIssue],
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let scope = @host.client_request_authority_scope_cid(request)
    let tuple : @authorization.AccessTuple? = source.map(pair => {
      principal,
      connection: pair.0,
      resource: pair.1,
      operation: "read",
    })
    let current = () => {
      if !owner_current() {
        return false
      }
      if https_write is Some(write) {
        return write.matches_original_read(self, principal, connection, scope) &&
          write.authority.configured_https_write_account() is Some(account) &&
          (match tuple {
            None => true
            Some(source) =>
              self.evaluate_read_account(account, source)
              is @authorization.Allow(_)
          })
      }
      self.original_submit_allowed(host, material, principal, connection, scope)
      is Ok(true) &&
      (match tuple {
        None => true
        Some(source) =>
          self.operation_account(host, material, source)
          is Ok(@authorization.Allow(_))
      })
    }
    operation(host.journal, queries, current)
  })
}

///|
/// Claim the original accepted Effect start. Retain its proof while the
/// captured Read still owns the original Journal operation.
pub fn NativeLocalJournalCapture::claim_effect_start_in_original_read(
  self : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  principal : String,
  connection : String,
  owner_current : () -> Bool,
  retain : (NativeClientWorkFirstStart) -> Unit,
  sources : NativeFirstStartSources,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[
  Result[NativeClientWorkFirstStart, NativeClientSourceWorkIssue],
  NativeLocalAdoptionIssue,
] {
  self.with_local_effect_start_authority(
    request,
    principal,
    connection,
    owner_current,
    None,
    (journal, queries, current) => {
      let operations = queries.operation_access()
      let original = claim_native_client_retained_work_first_start_with_operations(
        journal,
        request,
        () => native_source_work_authorization(current()),
        sources,
        operations~,
      )
      Ok(
        original.map(start => {
          retain(start)
          start
        }),
      )
    },
    https_write~,
  )
}

///|
/// Reobserve the first-start proof before using already captured inputs.
pub fn NativeLocalJournalCapture::require_effect_start_in_original_read(
  self : NativeLocalJournalCapture,
  first : NativeClientWorkFirstStart,
  request : @host.ClientRequestIdentity,
  principal : String,
  connection : String,
  owner_current : () -> Bool,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Result[Unit, NativeClientSourceWorkIssue], NativeLocalAdoptionIssue] {
  self.with_local_effect_start_authority(
    request,
    principal,
    connection,
    owner_current,
    None,
    (journal, queries, current) => {
      let operations = queries.operation_access()
      Ok(
        first.require_current(
          journal,
          request,
          current,
          reads=Some(operations.reads),
        ),
      )
    },
    https_write~,
  )
}

///|
/// Recheck the exact claim and Source grant before a physical step.
pub fn NativeLocalJournalCapture::require_effect_source_in_original_read(
  self : NativeLocalJournalCapture,
  first : NativeClientWorkFirstStart,
  request : @host.ClientRequestIdentity,
  principal : String,
  control_connection : String,
  source_connection : String,
  resource : String,
  owner_current : () -> Bool,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Result[Unit, NativeClientSourceWorkIssue], NativeLocalAdoptionIssue] {
  self.with_local_effect_start_authority(
    request,
    principal,
    control_connection,
    owner_current,
    Some((source_connection, resource)),
    (journal, queries, current) => {
      let operations = queries.operation_access()
      Ok(
        first.require_current(
          journal,
          request,
          current,
          reads=Some(operations.reads),
        ),
      )
    },
    https_write~,
  )
}

///|
/// The Model continuation proves the Run. The current Account independently
/// authorizes the Source under the same Read as the first-start path.
fn NativeLocalJournalCapture::require_recovered_effect_source_in_original_read(
  self : Self,
  owner : NativeModelCompletionOwner,
  principal : String,
  control_connection : String,
  source_connection : String,
  resource : String,
  clock : () -> String,
  owner_current : () -> Bool,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.with_local_effect_start_authority(
    owner.request(),
    principal,
    control_connection,
    owner_current,
    Some((source_connection, resource)),
    (journal, queries, current) => {
      let operations = queries.operation_access()
      guard current() else { return Err(Journal(AuthorizationDenied)) }
      owner
      .require_effect_progress(journal, operations.reads, clock())
      .map(_ => ())
    },
    https_write~,
  )
}

///|
fn NativeModelCompletionOwner::require_effect_progress(
  self : Self,
  journal : NativeClientRunJournal,
  reads : NativeClientJournalReadAccess,
  at : String,
) -> Result[NativeClientRunRecord, NativeLocalAdoptionIssue] {
  match journal.retained(self.request(), reads=Some(reads)) {
    Ok(Some(run)) if self.permits_effect_progress(run, at) => Ok(run)
    Ok(_) => Err(Journal(AuthorizationDenied))
    Err(issue) => Err(Journal(issue))
  }
}

///|
/// The same adopted configuration/caller scope under the original Read. This
/// observes identity only; it issues no Submission, execution supply or grant.
pub fn NativeLocalJournalCapture::authority_scope_cid_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
) -> Result[String, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    _operations,
  ) => self.operation_scope(host, material, principal, connection))
}

///|
/// Observe the same started work between chunks of an admitted operation.
/// The caller already checked Account access. This only checks the original
/// request, Run identity, and cancellation in the existing Journal Read.
pub fn NativeLocalJournalCapture::require_effect_work_progress_in_original_read(
  self : NativeLocalJournalCapture,
  first : NativeClientWorkFirstStart,
  request : @host.ClientRequestIdentity,
  owner_current : () -> Bool,
) -> Result[Result[Unit, NativeClientSourceWorkIssue], NativeLocalAdoptionIssue] {
  match self.check_original_read_lifetime() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.with_original_journal_queries((host, queries) => {
    Ok(
      first.require_current(
        host.journal,
        request,
        owner_current,
        reads=Some(queries.access()),
      ),
    )
  })
}

///|
/// Repeat the existing Account Owner decision against current original
/// adoption material. Neither a scope CID nor this observation funds work.
pub fn NativeLocalJournalCapture::authorize_in_original_read(
  self : NativeLocalJournalCapture,
  request : @authorization.AccessTuple,
) -> Result[@authorization.AccountOutcome, NativeLocalAdoptionIssue] {
  native_timing_count(23)
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    _operations,
  ) => self.operation_account(host, material, request))
}

///|
/// Issue through the existing epoch Owner only under this capture's same
/// current Read/SQL exchange. The original Account is consulted here, never a
/// caller Boolean. The command must separately acquire its complete business
/// supplier before invoking this durable clock operation.
pub fn NativeLocalJournalCapture::issue_epoch_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  now : Double,
) -> Result[NativeClientSubmissionEpoch, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    let allowed = match
      self.original_submit_allowed(
        host, material, principal, connection, expected_scope,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    host.epoch
    .issue_epoch_with_operations(expected_scope, allowed, now, operations~)
    .map_err(issue => Epoch(issue))
  })
}

///|
/// The authenticated HTTPS connection can request a Submission reference.
/// This reference carries no permission to submit a named realization.
pub fn NativeLocalJournalCapture::issue_configured_https_epoch_in_original_read(
  self : Self,
  authenticated_principal : String,
  current_account_wire : Bytes,
  now : Double,
) -> Result[(String, NativeClientSubmissionEpoch), NativeLocalAdoptionIssue] {
  let (owned, (_, _, scope), _) = match
    self.observe_configured_https_subject(
      authenticated_principal, current_account_wire,
    ) {
    Ok(value) => value
    Err(issue) => return Err(https_run_read_issue(issue))
  }
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    guard physical_equal(host, owned) else { return Err(CustodyLost) }
    host.epoch
    .issue_epoch_with_operations(scope, true, now, operations~)
    .map(epoch => (scope, epoch))
    .map_err(issue => Epoch(issue))
  })
}

///|
/// The Local submission stays bound to its original scope and current Submit
/// authority. Concrete callers check the lifetime of any physical inputs
/// through their existing owners before entering this common boundary.
pub fn NativeLocalJournalCapture::local_submission_current_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  scope : String,
) -> Bool {
  self.authority_scope_cid_in_original_read(principal, connection)
  is Ok(current) &&
  current == scope &&
  self.authorize_in_original_read({
    principal,
    connection,
    resource: "run",
    operation: "submit",
  })
  is Ok(Allow(_))
}

///|
fn NativeLocalJournalCapture::original_submit_allowed(
  self : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : NativeLocalAdoptionMaterial,
  principal : String,
  connection : String,
  expected_scope : String,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  if https_write is Some(write) {
    return Ok(write.current(self, principal, connection, expected_scope))
  }
  self.original_run_operation_allowed(
    host, material, principal, connection, expected_scope, "submit",
  )
}

///|
// The original Account Owner evaluates the selected actual operation. Shared
// scope/current plumbing does not create a cached Allow or another authority.
fn NativeLocalJournalCapture::original_run_operation_allowed(
  self : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : NativeLocalAdoptionMaterial,
  principal : String,
  connection : String,
  expected_scope : String,
  operation : String,
  observed_run~ : String? = None,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  // These immutable originals determine identity, never Allow. The material
  // was joined to this Host immediately before this closed operation. Account
  // evaluation below still observes that same material before and after its
  // actual decision, including after the digest and before protected SQL.
  let current_scope = match
    self.operation_scope(host, material, principal, connection) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if current_scope != expected_scope {
    return Err(Epoch(ScopeMismatch))
  }
  if operation == "read" &&
    observed_run is Some(subject) &&
    self.read_transfer is Some(_) {
    return self.observed_run_allowed(
      host, material, principal, connection, subject, expected_scope,
    )
  }
  match
    self.operation_account(host, material, {
      principal,
      connection,
      resource: "run",
      operation,
    }) {
    Ok(Allow(_)) => Ok(true)
    Ok(_) => Ok(false)
    Err(issue) => Err(issue)
  }
}

///|
/// Save the exact retained intent through the original Journal transaction.
/// This neither supplies execution nor replaces an uncertain prior admission.
pub fn NativeLocalJournalCapture::record_submitted_intent_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  reference : NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  now : Double,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
  restart~ : (NativeClientSubmissionReference, String)? = None,
  initial_problem~ : @host.ClientNodeSubmissionInitialProblem? = None,
  preparing_attempt~ : (String, String)? = None,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    let allowed = match
      self.original_submit_allowed(
        host,
        material,
        principal,
        connection,
        expected_scope,
        https_write~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    host.journal
    .record_submitted_intent_with_operations(
      host.epoch,
      reference,
      intent,
      expected_scope,
      allowed,
      now,
      operations~,
      restart=restart.map(pair => (pair.0, principal, pair.1)),
      initial_problem~,
      preparing_attempt~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// Borrow the already opened original handles only under this captured Read.
/// Their presence grants no permission and does not select unscoped SQL.
pub fn NativeLocalJournalCapture::submission_originals_in_original_read(
  self : NativeLocalJournalCapture,
) -> Result[
  (NativeClientRunJournal, NativeClientEpochAuthority),
  NativeLocalAdoptionIssue,
] {
  match self.check_current_in_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.opening is JournalAcquired(host) &&
    self.original_resources is Some(_) else {
    return Err(OriginalResourceScopePending)
  }
  if !physical_equal(host.database, host.journal.database) ||
    !physical_equal(host.database, host.epoch.database) {
    return Err(CustodyLost)
  }
  Ok((host.journal, host.epoch))
}

///|
/// Admit the same original checked Run through its existing transaction and
/// epoch/intent custody under this captured Read. No compilation, dispatch,
/// replacement Run or caller authorization flag is manufactured here.
pub fn NativeLocalJournalCapture::accept_submitted_run_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  now : Double,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    let allowed = match
      self.original_submit_allowed(
        host, material, principal, connection, expected_scope,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    host.journal
    .accept_submitted_run_with_operations(
      host.epoch,
      reference,
      preparation,
      request,
      compiled,
      definition,
      expected_scope,
      allowed,
      now,
      operations~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
// A fixed higher signing wrapper overlaps the existing Read routing bundle.
// This is a real same-Read Owner admission, never an allowance or permission.
fn NativeLocalJournalCapture::retain_initial_signing_journal_controls(
  self : NativeLocalJournalCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.closing && self.original_resources is Some(resources) else {
    return Err(OriginalResourceScopePending)
  }
  resources.retain_initial_signing_journal_controls()
}

///|
fn NativeLocalJournalOriginalResources::retain_initial_signing_journal_controls(
  self : Self,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  // Closed additional overlap: two wrapper/work closures and their captured
  // originals, one typed outcome Ref and its Result/Some/return handoffs
  // (at most 12 headers, 40 references, 16 words); the finite signing ->
  // storage/append -> custody -> validation stack adds at most twelve
  // read/operation option frames and joins (12/24/16). No payload copies,
  // growing collections or per-row retained wrapper are admitted here.
  let additional_controls = @execution.preparation_representation_cost({
    record_headers: 24L,
    reference_slots: 64L,
    scalar_words: 32L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  self.retain_effect_journal_route_controls(additional_controls~)
}

///|
// Charge fixed newly retained routing controls, not a larger allowance:
// two Read accessor bundles (34 headers/86 references), the operation
// bundle (14/38), queries plus invalidator and selected Crypto (2/7), and callback/options/
// Results/temporary handoffs (15/33 plus sixteen scalar words). The
// scoped optional-placement policy adds one scalar to the queries. Each
// accessor closure includes its code and original receiver reference.
// Keep this prefix in SAME Read metadata so the subsequent row codec
// pays its simultaneous overlap; a temporary peak would omit that sum.
let effect_journal_route_control_cost : Int64 = @execution.preparation_representation_cost({
    record_headers: 65L,
    reference_slots: 164L,
    scalar_words: 17L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()
