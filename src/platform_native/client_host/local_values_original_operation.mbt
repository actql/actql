///|
// Fixed Native Work routing, never a public callback/Allow factory. Its result
// records retain their actual Read-domain aliases until Work/caller retirement;
// a scope exchange does not free those aliases or acknowledge their domains.
priv enum NativeLocalWorkSourceOriginal {
  SourceFree
  ResidentSourceRefs(Array[String])
  RegisteredEffectSources(Array[NativeLocalEffectSiteSource])
  RegisteredEffectKeyedSource(NativeLocalSiteReadMetadata)
  ManagedRelationFiles(
    @local.ClientInstalledManagedRun,
    Array[NativeRelationFileQuerySource],
    NativeLocalSiteKeyedPlan?,
  )
  ManagedWholeRelationFiles(
    @local.ClientInstalledManagedRun,
    Array[NativeRelationFileWholeSource],
    NativeLocalSiteKeyedPlan?,
  )
}

///|
priv enum NativeLocalWorkSourceRefusal {
  AccountDenied(@authorization.DenyReason?)
  DelegationUnavailable
  OtherDenied
}

///|
type NativeLocalSourceReadCheck = (
  @authorization.AccessTuple,
  NativeLocalSiteSourceAuthority?,
) -> Result[Unit, NativeLocalWorkSourceRefusal]

///|
priv enum NativeLocalSourceReadGrant {
  NoSourceReadGrant
  ImmediateSourceReadGrant(
    @host.ClientRequestIdentity,
    @host.ClientSourceDelegationOriginal,
  )
  SignedSourceReadGrant(NativeLocalSignedSourceReadGrant)
}

///|
priv struct NativeLocalSignedSourceReadGrant {
  occurrence : @host.ClientEffectSourceReadOccurrence
  permit : @host.ClientEffectReadPermit
  owner : NativeLocalTargetReadClaim
}

///|
fn NativeLocalSourceReadGrant::immediate_account_current(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
) -> Bool {
  match self {
    ImmediateSourceReadGrant(_, original) => original.current_account(account)
    NoSourceReadGrant | SignedSourceReadGrant(_) => true
  }
}

///|
priv struct NativeLocalValuesOriginalAccess {
  operation : NativeLocalStoreOperation
  host : NativeLocalHostConnection
  principal : String
  connection : String
  request : @host.ClientRequestIdentity
  configured_https : NativeLocalPolicyAuthority?
  source_read_grant : NativeLocalSourceReadGrant
  mut primary : NativeClientValuesWorkIssue?
}

///|
fn values_original_issue(
  access : NativeLocalValuesOriginalAccess?,
  fallback : NativeClientValuesWorkIssue,
) -> NativeClientValuesWorkIssue {
  match access {
    Some(original) => original.primary.unwrap_or(fallback)
    None => fallback
  }
}

///|
fn NativeLocalValuesOriginalAccess::retain(
  self : NativeLocalValuesOriginalAccess,
  issue : NativeClientValuesWorkIssue,
) -> NativeClientValuesWorkIssue {
  if self.primary is None {
    self.primary = Some(issue)
  }
  self.primary.unwrap()
}

///|
fn NativeLocalValuesOriginalAccess::routing_issue(
  self : NativeLocalValuesOriginalAccess,
  issue : @sqlite.NativeSqliteIssue,
) -> NativeLocalStoreOperationIssue {
  let receiver = self.operation.receiver
  let original = receiver.primary.unwrap_or(StoreOperationSqlite(issue))
  receiver.refuse(original) |> ignore
  original
}

///|
fn NativeLocalValuesOriginalAccess::matches_original_read_flight(
  self : Self,
  original : NativeLocalJournalOriginalResources,
  bridge : @sqlite.NativeStoreOperationOriginal,
) -> Bool {
  let receiver = self.operation.receiver
  match original.store_operation {
    Some(active) =>
      physical_equal(active, receiver) &&
      receiver.phase == StoreRouteRead &&
      bridge.pending_scope() is Ok(true)
    None =>
      receiver.phase == StoreRouteIdle && bridge.pending_scope() is Ok(false)
  }
}

///|
// Only these closed Work operations call this helper. The C flight excludes
// reentry; current predicates inside this operation use the direct same-Read
// material below instead of attempting another flight or borrowing Allow.
fn[T] NativeLocalValuesOriginalAccess::in_original_read(
  self : Self,
  call : (
    NativeClientJournalOperationAccess,
    () -> Result[Unit, NativeClientValuesWorkIssue],
  ) -> Result[T, NativeClientValuesWorkIssue],
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
  metadata~ : NativeLocalSiteReadMetadata? = None,
) -> Result[T, NativeClientValuesWorkIssue] {
  guard self.operation.receiver.domain is StoreBusinessDomain(execution) else {
    return Err(self.retain(OriginalOperation(None, StoreOperationUnavailable)))
  }
  guard self.operation.bridge is Some(bridge) &&
    self.operation.receiver.ready &&
    !self.operation.receiver.closed &&
    !self.operation.receiver.closing else {
    return Err(self.retain(OriginalOperation(None, StoreOperationUnavailable)))
  }
  let (_, original) = match
    self.operation.receiver.originals(self.operation.receiver.library, false) {
    Ok(value) => value
    Err(issue) => return Err(self.retain(OriginalOperation(None, issue)))
  }
  // Publication predicates can run inside this same Store's Read flight or
  // the original Journal fence. Borrow only that actual entered Read. They
  // neither open a second flight nor acknowledge the caller's return.
  let borrowed = if original.host.observe_local_host_consuming_read_scope(
      original.pair,
      original.read,
    )
    is Ok(@arena.ReadEntered) {
    if !self.matches_original_read_flight(original, bridge) ||
      !(original.active_phase is Some(@arena.HostRead)) ||
      !(original.host.observe_domain_retained_execution_scope(execution)
      is Ok(@resources.RetainedReadUnentered)) {
      return Err(
        self.retain(OriginalOperation(None, StoreOperationUnavailable)),
      )
    }
    true
  } else {
    false
  }
  if !borrowed {
    match bridge.enter_store() {
      Err(issue) =>
        return Err(
          self.retain(OriginalOperation(None, self.routing_issue(issue))),
        )
      Ok(_) => ()
    }
  }
  // Publish the actual Work result before a later original Read/current/leave
  // can fail. A committed claim remains one-shot even if that return is lost.
  let output : Ref[Result[T, NativeClientValuesWorkIssue]?] = Ref(None)
  let captured = self.operation.receiver.capture
  let current = captured.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    if !physical_equal(host, self.host) {
      return Err(CustodyLost)
    }
    let direct_current = () => {
      let outcome = match metadata {
        None => Ok(())
        Some(original) =>
          self.authorize_metadata_in_original_read(
            original, captured, host, material,
          )
      }
      if outcome is Err(SourceAccountDenied) {
        return outcome
      }
      match
        self.work_authorization_in_original_read(
          source, captured, host, material,
        ) {
        Ok(_) => outcome
        Err(AccountDenied(_)) => Err(SourceAccountDenied)
        Err(DelegationUnavailable) => Err(SourceDelegationUnavailable)
        Err(OtherDenied) => Err(AuthorizationDenied)
      }
    }

    // The existing Journal operations invoke current before their read or
    // write. A committed claim remains visible even when Read return fails.
    let result : Result[T, NativeClientValuesWorkIssue] = match
      call(operations, direct_current) {
      Err(Journal(AuthorizationDenied) | Start(AuthorizationDenied)) =>
        Err(AuthorizationDenied)
      result => result
    }
    output.val = Some(result)
    match result {
      Err(Journal(issue) | Start(Journal(issue))) if issue.requires_transaction_reconciliation() =>
        Err(Journal(issue))
      _ => Ok(())
    }
  })
  let body : Result[T, NativeClientValuesWorkIssue] = match
    (current, output.val) {
    (Err(issue), value) =>
      Err(
        OriginalOperation(
          match value {
            Some(Err(primary)) => Some(primary)
            _ => None
          },
          StoreOperationCapture(issue),
        ),
      )
    (Ok(_), Some(value)) => value
    (Ok(_), None) => Err(OriginalOperation(None, StoreOperationUnavailable))
  }
  let after = if borrowed { Ok(()) } else { bridge.leave_store() }
  let result = match after {
    Ok(_) => body
    Err(issue) =>
      Err(
        OriginalOperation(
          match body {
            Err(primary) => Some(primary)
            Ok(_) => None
          },
          self.routing_issue(issue),
        ),
      )
  }
  match result {
    Err(issue) => Err(self.retain(issue))
    Ok(value) => Ok(value)
  }
}

///|
fn NativeLocalValuesOriginalAccess::authorize_metadata_in_original_read(
  self : Self,
  metadata : NativeLocalSiteReadMetadata,
  capture : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : NativeLocalAdoptionMaterial,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  let tuple : @authorization.AccessTuple = {
    principal: self.principal,
    connection: metadata.authority.connection,
    resource: metadata.resource,
    operation: "read",
  }
  guard metadata.authority.account is Some(site) else {
    return Err(AuthorizationDenied)
  }
  let (account, current) = match self.configured_https {
    Some(authority) => {
      guard physical_equal(authority.host, host) &&
        authority.configured_https_write_account() is Some(current) else {
        return Err(AuthorizationDenied)
      }
      (current, capture.evaluate_read_account(current, tuple))
    }
    None =>
      match capture.operation_account(host, material, tuple) {
        Ok(outcome) => (material.account, outcome)
        Err(_) => return Err(AuthorizationDenied)
      }
  }
  let site = capture.evaluate_read_account(site, tuple)
  authorize_http_source_metadata(
    site,
    project_site_read_outcome(account, Some(metadata.authority), current, () =>
      site),
  )
}

///|
// Selection can extend the generated read policy for its declared Site only.
// A changed Account or a matching denial/delegation keeps its current decision.
fn project_site_read_outcome(
  current : @authorization.AdmittedAccountConfiguration,
  authority : NativeLocalSiteSourceAuthority?,
  outcome : @authorization.AccountOutcome,
  evaluate_site : () -> @authorization.AccountOutcome,
) -> @authorization.AccountOutcome {
  if outcome is @authorization.Deny(NoMatch) &&
    authority is Some(site) &&
    site.standard_account is Some(standard) &&
    standard.original_cid == current.configuration_cid() {
    evaluate_site()
  } else {
    outcome
  }
}

///|
fn NativeLocalJournalCapture::site_read_outcome(
  self : Self,
  current : @authorization.AdmittedAccountConfiguration,
  authority : NativeLocalSiteSourceAuthority?,
  tuple : @authorization.AccessTuple,
  outcome : @authorization.AccountOutcome,
) -> @authorization.AccountOutcome {
  project_site_read_outcome(current, authority, outcome, () => {
    match authority.bind(site => site.account) {
      Some(account) => self.evaluate_read_account(account, tuple)
      None => outcome
    }
  })
}

///|
fn authorize_http_source_metadata(
  site : @authorization.AccountOutcome,
  current : @authorization.AccountOutcome,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  match (site, current) {
    (@authorization.Allow(_), @authorization.Allow(_)) => Ok(())
    (@authorization.Deny(_), _) | (_, @authorization.Deny(_)) =>
      Err(SourceAccountDenied)
    _ => Err(SourceDelegationUnavailable)
  }
}

///|
// A Compute boundary must own its original entered Compute, with no Store
// flight pending. Publication's direct Read operations have a separate scope.
fn NativeLocalValuesOriginalAccess::require_execution_scope(
  self : NativeLocalValuesOriginalAccess,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  if self.primary is Some(issue) {
    return Err(issue)
  }
  let receiver = self.operation.receiver
  if self.host.journal.fenced ||
    self.host.closed ||
    self.host.database_closed ||
    self.host.session_closed ||
    receiver.primary is Some(_) ||
    !receiver.ready ||
    receiver.closing ||
    receiver.closed {
    return Err(self.retain(AuthorizationDenied))
  }
  guard receiver.domain is StoreBusinessDomain(execution) &&
    self.operation.bridge is Some(bridge) else {
    return Err(self.retain(OriginalOperation(None, StoreOperationUnavailable)))
  }
  let (host, original) = match receiver.originals(receiver.library, false) {
    Ok(value) => value
    Err(issue) => return Err(self.retain(OriginalOperation(None, issue)))
  }
  if !physical_equal(host, self.host) ||
    original.active_phase is Some(_) ||
    original.store_operation is Some(_) ||
    receiver.phase != StoreRouteIdle {
    return Err(
      self.retain(OriginalOperation(None, StoreOperationForeignOriginal)),
    )
  }
  match bridge.pending_scope() {
    Ok(false) => ()
    Ok(true) =>
      return Err(
        self.retain(OriginalOperation(None, StoreOperationUnavailable)),
      )
    Err(issue) =>
      return Err(
        self.retain(OriginalOperation(None, self.routing_issue(issue))),
      )
  }
  match
    original.host.observe_local_host_consuming_read_scope(
      original.pair,
      original.read,
    ) {
    Ok(@arena.ReadUnentered) => ()
    Ok(_) =>
      return Err(
        self.retain(OriginalOperation(None, StoreOperationUnavailable)),
      )
    Err(issue) =>
      return Err(
        self.retain(OriginalOperation(None, StoreOperationResources(issue))),
      )
  }
  match original.host.observe_domain_retained_execution_scope(execution) {
    Ok(@resources.RetainedReadEntered) => Ok(())
    Ok(_) =>
      Err(self.retain(OriginalOperation(None, StoreOperationUnavailable)))
    Err(issue) =>
      Err(self.retain(OriginalOperation(None, StoreOperationExecution(issue))))
  }
}

///|
fn NativeLocalValuesOriginalAccess::current(
  self : NativeLocalValuesOriginalAccess,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
) -> Bool {
  self.in_original_read((_operations, current) => current(), source~) is Ok(_)
}

///|
fn NativeLocalValuesOriginalAccess::lookup(
  self : NativeLocalValuesOriginalAccess,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
) -> Result[NativeClientRunLookup, NativeClientValuesWorkIssue] {
  self.in_original_read(
    (operations, current) => {
      current().bind(_ => {
        self.host.journal
        .lookup_with_reads(self.request, true, reads=Some(operations.reads))
        .map_err(issue => Journal(issue))
      })
    },
    source~,
  )
}

///|
fn NativeClientSourceWorkIssue::values_start_issue(
  self : Self,
) -> NativeClientValuesWorkIssue {
  match self {
    OriginalOperation(issue) => issue
    _ => Start(self)
  }
}

///|
fn NativeClientValuesWorkIssue::journal_authorization_issue(
  self : Self,
  fallback : NativeClientRunJournalIssue,
) -> NativeClientRunJournalIssue {
  match self {
    SourceAccountDenied => SourceAccountDenied
    _ => fallback
  }
}

///|
fn NativeClientRunJournalIssue::values_authorization_issue(
  self : Self,
) -> NativeClientValuesWorkIssue {
  match self {
    SourceAccountDenied => SourceAccountDenied
    _ => Journal(self)
  }
}

///|
fn NativeLocalValuesOriginalAccess::claim(
  self : NativeLocalValuesOriginalAccess,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
) -> Result[NativeClientWorkFirstStart, NativeClientValuesWorkIssue] {
  self.in_original_read(
    (operations, current) => {
      claim_native_client_retained_work_first_start_with_operations(
        self.host.journal,
        self.request,
        () => current().map_err(issue => OriginalOperation(issue)),
        operations~,
      ).map_err(issue => issue.values_start_issue())
    },
    source~,
  )
}

///|
fn NativeLocalValuesOriginalAccess::require_start_current(
  self : NativeLocalValuesOriginalAccess,
  start : NativeClientWorkFirstStart,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
  observe_fresh_run~ : Bool = false,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  self.with_start_current(start, () => (), source~, observe_fresh_run~)
}

///|
fn[T] NativeLocalValuesOriginalAccess::with_start_current(
  self : Self,
  start : NativeClientWorkFirstStart,
  use_read : () -> T,
  source~ : NativeLocalWorkSourceOriginal,
  observe_fresh_run~ : Bool,
) -> Result[T, NativeClientValuesWorkIssue] {
  self.in_original_read(
    (operations, current) => {
      start
      .require_current_with_authorization(
        self.host.journal,
        self.request,
        () => current().map_err(issue => OriginalOperation(issue)),
        reads=Some(operations.reads),
        observe_fresh_run~,
      )
      .map_err(issue => issue.values_start_issue())
      .map(_ => use_read())
    },
    source~,
  )
}

///|
/// Reuse the same Store binding and recorded claim as the resumed Model Work.
/// This closed Read does not write another first-start or renew a claim.
fn NativeLocalValuesOriginalAccess::admit_resumed_model_values_start(
  self : Self,
  owner : NativeModelCompletionOwner,
  store : @publication_store.Store,
  namespace_id : String,
  clock : () -> String,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
  project_selection~ : String? = None,
) -> Result[NativeResumedValuesStart, NativeClientValuesWorkIssue] {
  guard !(owner is CheckpointOwner(claim) && !claim.permits_entry) &&
    @host.client_request_identity_relation(self.request, owner.request()) ==
    @host.SameRequest &&
    self.operation.sqlite_original() is Ok(original) &&
    store.matches_original_operation(original) else {
    return Err(Start(NeedsOriginalReconciliation))
  }
  self.in_original_read(
    (operations, current) => {
      if project_selection is Some(selected) &&
        !self.host.project_origin_is_current(selected, operations.reads) {
        return Err(AuthorizationDenied)
      }
      let at = clock()
      let capture = self.operation.receiver.capture
      capture
      .prepare_model_entry_construction(Some(4096), nodes=8, depth=2)
      .map_err(issue => {
        NativeClientValuesWorkIssue::OriginalOperation(
          None,
          StoreOperationCapture(issue),
        )
      })
      .bind(_ => {
        run_observation_store_binding(store, namespace_id).map_err(issue => {
          NativeClientValuesWorkIssue::Journal(issue)
        })
      })
      .bind(binding => {
        self.host.journal
        .require_resumed_model_work_run(
          owner,
          binding,
          operations.reads,
          fallback => {
            current().map_err(issue => {
              issue.journal_authorization_issue(fallback)
            })
          },
          at,
        )
        .map_err(issue => issue.values_authorization_issue())
        .map(
          // Work uses the checked Request that built its plan. The separately
          // read claim still owns Journal authorization and continuation.
          _ => {
            journal: self.host.journal,
            request: self.request,
            owner,
            binding,
            clock,
          },
        )
      })
    },
    source~,
  )
}

///|
fn NativeLocalValuesOriginalAccess::require_resumed_values_current(
  self : Self,
  start : NativeResumedValuesStart,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  self.in_original_read(
    (operations, current) => {
      let at = (start.clock)()
      self.host.journal
      .require_resumed_model_work_run(
        start.owner,
        start.binding,
        operations.reads,
        fallback => {
          current().map_err(issue => issue.journal_authorization_issue(fallback))
        },
        at,
      )
      .map_err(issue => issue.values_authorization_issue())
    },
    source~,
  )
}

///|
fn NativeLocalValuesOriginalAccess::require_work_current(
  self : Self,
  start : NativeValuesWorkStart,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
  observe_fresh_run~ : Bool = false,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  match start {
    FirstValuesStart(start) =>
      self.require_start_current(start, source~, observe_fresh_run~)
    ResumedTargetReadValuesStart(_) => Err(Configuration)
    ResumedModelValuesStart(start) =>
      self.require_resumed_values_current(start, source~)
  }
}

///|
fn values_original_current(
  access : NativeLocalValuesOriginalAccess?,
  start : NativeValuesWorkStart,
  current : () -> Bool,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  match (access, start) {
    (Some(original), start) => original.require_work_current(start)
    (None, ResumedModelValuesStart(_) | ResumedTargetReadValuesStart(_)) =>
      Err(Configuration)
    (None, FirstValuesStart(start)) =>
      start
      .require_current(start.journal, start.request, current)
      .map_err(issue => Start(issue))
  }
}

///|
/// The trusted coordinator has admitted the same business installation before
/// durable Submission/Run work. Borrow its actual entered execution Ledger;
/// neither a caller Ledger nor a static preparation allowance selects this path.
pub async fn NativeLocalHostConnection::open_original_values_work(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  requirements : @local.ClientLocalRequirements,
  model_content~ : (
    NativeLocalModelReadOwnership,
    Array[NativeClientMockModelWork],
    NativeLocalPublisherBinding,
    (NativeLocalValuesPublicationStage) -> Unit,
  )?,
  managed~ : @local.ClientInstalledManagedRun? = None,
  publisher~ : NativeLocalPublisherBinding? = None,
  debug_start~ : NativeLocalDebugStart? = None,
  decision_store~ : @publication_store.Store? = None,
  scheduled_model~ : @local.LocalScheduledModelDriver? = None,
  resumed_model~ : (NativeModelCompletionOwner, String, () -> String)? = None,
  observe_task~ : ((Int32, Double?) -> Unit)? = None,
  schedule_clock~ : () -> Double = () => 0.0,
  yield_turn~ : async () -> Bool noraise = () => true,
  retain_opened~ : ((
    Result[NativeClientValuesWork, NativeClientValuesWorkFailure],
  ) -> Unit)? = None,
) -> Result[NativeClientValuesWork, NativeClientValuesWorkFailure]? noraise {
  guard requirements.finalization_round_limit(prepared) is Some(rounds) else {
    return None
  }
  let opened = self.open_original_values_work_with_rounds(
    operation,
    principal,
    connection,
    request,
    prepared,
    compiled,
    definition,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    rounds,
    requirements~,
    model_content~,
    managed~,
    publisher~,
    debug_start~,
    decision_store~,
    scheduled_model~,
    resumed_model~,
    observe_task~,
    schedule_clock~,
    yield_turn~,
  )
  if retain_opened is Some(retain) {
    retain(opened)
  }
  Some(opened)
}

///|
async fn NativeLocalHostConnection::open_original_values_work_with_rounds(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  max_finalization_rounds : Int32,
  requirements~ : @local.ClientLocalRequirements,
  model_content~ : (
    NativeLocalModelReadOwnership,
    Array[NativeClientMockModelWork],
    NativeLocalPublisherBinding,
    (NativeLocalValuesPublicationStage) -> Unit,
  )?,
  managed~ : @local.ClientInstalledManagedRun? = None,
  publisher~ : NativeLocalPublisherBinding? = None,
  debug_start~ : NativeLocalDebugStart? = None,
  decision_store~ : @publication_store.Store? = None,
  scheduled_model~ : @local.LocalScheduledModelDriver? = None,
  resumed_model~ : (NativeModelCompletionOwner, String, () -> String)? = None,
  observe_task~ : ((Int32, Double?) -> Unit)? = None,
  schedule_clock~ : () -> Double = () => 0.0,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[NativeClientValuesWork, NativeClientValuesWorkFailure] noraise {
  let receiver = operation.receiver
  guard receiver.domain is StoreBusinessDomain(execution) else {
    return Err(
      local_values_work_failure(
        OriginalOperation(None, StoreOperationUnavailable),
      ),
    )
  }
  if !receiver.ready || receiver.closing || receiver.closed {
    return Err(
      local_values_work_failure(
        OriginalOperation(None, StoreOperationUnavailable),
      ),
    )
  }
  let (host, original) = match receiver.originals(receiver.library, false) {
    Err(issue) =>
      return Err(local_values_work_failure(OriginalOperation(None, issue)))
    Ok(value) => value
  }
  if !physical_equal(self, host) ||
    !(original.host.observe_domain_retained_execution_scope(execution)
    is Ok(@resources.RetainedReadEntered)) {
    return Err(
      local_values_work_failure(
        OriginalOperation(None, StoreOperationForeignOriginal),
      ),
    )
  }
  let ledger = match
    original.host.borrow_domain_retained_execution_ledger(execution) {
    Err(issue) =>
      return Err(
        local_values_work_failure(
          OriginalOperation(None, StoreOperationExecution(issue)),
        ),
      )
    Ok(value) => value
  }
  guard configured_https_work_publisher_authority(operation, request, publisher)
    is Ok(configured_https) else {
    return Err(local_values_work_failure(AuthorizationDenied))
  }
  let access : NativeLocalValuesOriginalAccess = {
    operation,
    host,
    principal,
    connection,
    request,
    configured_https,
    source_read_grant: NoSourceReadGrant,
    primary: None,
  }
  let prepared = prepare_native_client_local_values_work(
    self.journal,
    request,
    prepared,
    compiled,
    definition,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    16,
    max_finalization_rounds,
    () => access.current(),
    backing=ledger,
    model_content=model_content.map(value => (value.0, value.2, value.3)),
    original_access=Some(access),
    requirements~,
    managed~,
    debug_start~,
    decision_store~,
    scheduled_model~,
    resumed_model~,
  )
  match prepared {
    Ok(original_tasks) => {
      let progress : Result[
        (@local.LocalValuesExecution, Array[(Int32, Double)]),
        (@local.LocalValuesExecutionFailure, NativeClientMockModelIssue?),
      ] = @local.drive_scheduled_local_tasks(
        original_tasks.tasks,
        task => {
          guard model_content is Some((reads, works, _, _)) else {
            return Ok(())
          }
          guard reads.model_index_for_task(task) is Ok(selected) else {
            return Err(ForeignOriginal)
          }
          guard selected is Some(index) else { return Ok(()) }
          guard works.get(index) is Some(work) else {
            return Err(ForeignOriginal)
          }
          if !work.requires_model_output_dependencies() {
            return Ok(())
          }
          let original = original_tasks.work
          let dag = original.run
          let mut covered = 0L
          work.stage_model_output_dependencies(
            operation,
            works,
            reads.completions(),
            _ => None,
            dag,
            original_tasks.tasks.borrow_original_predecessors(dag),
            decision_store,
            capacity => original.fund_model_content(capacity) is Ok(_),
            capacity => {
              let requested = @execution.execution_capacity_execution_bytes(
                capacity,
              )
              if requested <= covered {
                return original.require_current() is Ok(_)
              }
              guard @execution.execution_capacity(0L, requested - covered)
                is Some(delta) &&
                original.fund_model_content(delta) is Ok(_) else {
                return false
              }
              covered = requested
              true
            },
          )
        },
        after_commit=debug_start.map(driver => {
          async fn(_) noraise { driver.after_commit() }
        }),
        schedule_clock,
        yield_turn,
        observe_task~,
      )
      let opened = original_tasks.finish(
        progress.map(value => value.0).map_err(issue => issue.0),
      )
      if opened is Err(failure) &&
        progress is Err((_, Some(Egress(reason)))) &&
        native_model_egress_refusal(reason) is Some(refusal) &&
        failure.task is Some(task) &&
        model_content is Some((reads, _, _, _)) &&
        reads.model_index_for_task(task) is Ok(Some(index)) &&
        reads.graphs().get(index) is Some(graph) {
        let (_, stage, step) = @host.client_infer_occurrence_coordinates(
          graph.occurrence,
        )
        return Err({
          ..failure,
          issue: Execution(
            ModelDispatchRefused(InputEgressRejected(refusal, stage~, step~)),
          ),
        })
      }
      opened
    }
    Err(failure) => {
      // Keep the same routing receiver even when no Compute owner was opened.
      // Work cleanup never acknowledges the separate operation/Store/Host ACKs.
      failure.original_access = Some(access)
      Err(failure)
    }
  }
}

///|
fn values_original_cleanup_entered(
  access : NativeLocalValuesOriginalAccess?,
) -> Bool {
  match access {
    None => true
    Some(value) => value.cleanup_entered()
  }
}

///|
fn NativeLocalValuesOriginalAccess::cleanup_entered(
  self : NativeLocalValuesOriginalAccess,
) -> Bool {
  let receiver = self.operation.receiver
  guard receiver.domain is StoreBusinessDomain(execution) else { return false }
  guard receiver.original is Some(original) else { return false }
  let entered = match
    original.host.observe_domain_retained_execution_scope(execution) {
    Ok(scope) => Ok(scope)
    // Cleanup has a separate original/current port once normal current is
    // retired. Neither an observation failure nor Unentered is a close ACK.
    Err(_) =>
      original.host.observe_domain_retained_execution_cleanup_scope(execution)
  }
  entered is Ok(@resources.RetainedReadEntered)
}

///|
fn NativeLocalValuesOriginalAccess::retry_carrier_cleanup_in_original_read(
  self : Self,
  cleanup : () -> Bool,
) -> Bool {
  let operation = self.operation
  let receiver = operation.receiver
  guard receiver.domain is StoreBusinessDomain(execution) &&
    receiver.original is Some(original) else {
    return false
  }
  let was_entered = match
    original.host.observe_domain_retained_execution_scope(execution) {
    Ok(@resources.RetainedReadEntered) => true
    Ok(@resources.RetainedReadUnentered) => false
    Err(_) => return false
  }
  if was_entered &&
    original.host.leave_domain_retained_execution(execution) is Err(_) {
    return false
  }
  let returned = receiver.capture.with_original_read(_ => {
    if operation.enter_business_from_original_read() is Err(_) {
      return false
    }
    let cleaned = cleanup()
    operation.return_business_to_original_read() is Ok(_) && cleaned
  })
  guard returned is Ok(cleaned) else { return false }
  if was_entered &&
    original.host.enter_domain_retained_execution(execution) is Err(_) {
    return false
  }
  cleaned
}

///|
fn values_unstarted_failure(
  run : @strategy.CapturedDAG,
  access : NativeLocalValuesOriginalAccess?,
  issue : NativeClientValuesWorkIssue,
) -> NativeClientValuesWorkFailure {
  if access is None {
    stop_unstarted_values_setup(run)
    return local_values_work_failure(issue)
  }
  // A failed Read return may have left Compute suspended. Keep this original
  // setup before retrying cleanup in its actual execution/cleanup scope.
  local_values_work_failure(
    issue,
    cleanup=() => {
      stop_unstarted_values_setup(run)
      true
    },
    original_access=access,
    requires_execution_scope=true,
  )
}

///|
fn configured_https_work_publisher_authority(
  operation : NativeLocalStoreOperation,
  request : @host.ClientRequestIdentity,
  publisher : NativeLocalPublisherBinding?,
) -> Result[NativeLocalPolicyAuthority?, Unit] {
  match publisher {
    Some(selected) if selected.authority.purpose
      is WriteConfiguredHttps(_, _, _) => {
      guard selected.operation is Some(original) &&
        physical_equal(operation, original) &&
        @host.client_request_identity_relation(request, selected.request)
        is SameRequest else {
        return Err(())
      }
      Ok(Some(selected.authority))
    }
    _ => Ok(None)
  }
}

///|
fn NativeLocalValuesOriginalAccess::work_authorization_in_original_read(
  self : Self,
  source : NativeLocalWorkSourceOriginal,
  capture : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : NativeLocalAdoptionMaterial,
  require_local_submit~ : Bool = true,
) -> Result[Unit, NativeLocalWorkSourceRefusal] {
  let scope = @host.client_request_authority_scope_cid(self.request)
  let delegated = self.source_read_grant
  if self.configured_https is Some(authority) {
    guard physical_equal(authority.host, host) && authority.scope == scope else {
      return Err(OtherDenied)
    }
    return authority.configured_https_source_authorization(
      source, capture, delegated,
    )
  }
  if require_local_submit &&
    !(capture.original_submit_allowed(
      host,
      material,
      self.principal,
      self.connection,
      scope,
    )
    is Ok(true)) {
    return Err(OtherDenied)
  }
  if !delegated.immediate_account_current(material.account) {
    return Err(DelegationUnavailable)
  }
  authorize_native_local_work_source(self.principal, self.connection, source, (
    tuple,
    site,
  ) => {
    match capture.operation_account(host, material, tuple) {
      Ok(outcome) =>
        capture.work_source_read_authorization(
          material.account,
          self.connection,
          tuple,
          capture.site_read_outcome(material.account, site, tuple, outcome),
          delegated,
        )
      Err(_) => Err(OtherDenied)
    }
  })
}

///|
/// One current Account supplies both the retained realization decision and
/// the selected Source decisions. Credential grants and uses stay at the Site.
fn NativeLocalPolicyAuthority::configured_https_source_authorization(
  self : Self,
  source : NativeLocalWorkSourceOriginal,
  capture : NativeLocalJournalCapture,
  delegated : NativeLocalSourceReadGrant,
) -> Result[Unit, NativeLocalWorkSourceRefusal] {
  self.with_configured_source_checks(capture, delegated, check => {
    authorize_native_local_work_source(
      self.principal,
      self.connection,
      source,
      check,
    )
  })
}

///|
/// Lend the checks for one visit of the selected inputs in this Read. The
/// publication visit must obtain its own current Account and check again.
fn NativeLocalPolicyAuthority::with_configured_source_checks(
  self : Self,
  capture : NativeLocalJournalCapture,
  delegated : NativeLocalSourceReadGrant,
  visit : (NativeLocalSourceReadCheck) -> Result[
    Unit,
    NativeLocalWorkSourceRefusal,
  ],
) -> Result[Unit, NativeLocalWorkSourceRefusal] {
  guard self.configured_https_write_account() is Some(account) else {
    return Err(OtherDenied)
  }
  if !delegated.immediate_account_current(account) {
    return Err(DelegationUnavailable)
  }
  visit((tuple, site) => {
    capture.work_source_read_authorization(
      account,
      self.connection,
      tuple,
      capture.site_read_outcome(
        account,
        site,
        tuple,
        capture.evaluate_read_account(account, tuple),
      ),
      delegated,
    )
  })
}

///|
fn NativeLocalJournalCapture::work_source_read_authorization(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  host_connection : String,
  tuple : @authorization.AccessTuple,
  outcome : @authorization.AccountOutcome,
  delegated : NativeLocalSourceReadGrant,
) -> Result[Unit, NativeLocalWorkSourceRefusal] {
  match outcome {
    @authorization.Allow(_) => Ok(())
    @authorization.Delegate(_) => {
      let allowed = match delegated {
        NoSourceReadGrant => false
        ImmediateSourceReadGrant(request, original) =>
          original.permits_current_read(request, account, tuple, source_ref => {
            self.installed_source_answering_authorities(
              tuple.principal,
              host_connection,
              source_ref,
            )
          })
        SignedSourceReadGrant(grant) => {
          let owner = grant.owner
          owner.entered &&
          owner.current_before_commit() &&
          @values.epoch_milliseconds_timestamp((owner.clock)()) is Some(at) &&
          grant.permit.current_for_source(grant.occurrence, account, tuple, at)
        }
      }
      if allowed {
        Ok(())
      } else {
        Err(DelegationUnavailable)
      }
    }
    @authorization.Deny(reason) => Err(AccountDenied(Some(reason)))
  }
}

///|
/// Inspect the entire checked read set before asking for any answer. An
/// explicit denial in either Account always wins over a delegated match.
fn NativeLocalJournalCapture::source_read_refusal(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  connection : String,
  source : NativeLocalManagedFileSources,
  collect? : (@authorization.AccessTuple, @authorization.AccountOutcome) -> Unit,
) -> String? {
  let authorized = source.authorize(principal, connection, (tuple, site) => {
    let current = self.evaluate_read_account(account, tuple)
    let outcome = self.site_read_outcome(account, site, tuple, current)
    if outcome is @authorization.Deny(reason) {
      return Err(AccountDenied(Some(reason)))
    }
    if native_local_site_source_read_denial(
        site.bind(original => original.account),
        tuple,
      )
      is Some(reason) {
      return Err(AccountDenied(Some(reason)))
    }
    if collect is Some(visit) {
      visit(tuple, outcome)
    } else if outcome is @authorization.Delegate(_) {
      return Err(DelegationUnavailable)
    }
    Ok(())
  })
  match authorized {
    Ok(_) => None
    Err(AccountDenied(Some(reason))) =>
      Some(@authorization.deny_reason_error_code(reason))
    Err(DelegationUnavailable) =>
      Some(@authorization.DELEGATION_UNAVAILABLE_CODE)
    Err(AccountDenied(None) | OtherDenied) =>
      Some(@authorization.ACCOUNT_DENIED_CODE)
  }
}

///|
// The prepared capture supplies the same Source read tuples used at first
// start. An admission denial can be recorded before any Run is accepted.
fn NativeLocalJournalCapture::original_source_read_refusal_before_admission(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  source : NativeLocalManagedFileSources,
) -> Result[String?, NativeLocalAdoptionIssue] {
  let refusal = account => {
    self.source_read_refusal(
      account,
      policy.principal,
      policy.connection,
      source,
    )
  }
  match policy.https_write {
    Some(write) =>
      match write.authority.configured_https_write_account() {
        Some(account) => Ok(refusal(account))
        None => Err(CustodyLost)
      }
    None =>
      self.with_current_adoption_material_in_original_read((_, material, _) => {
        Ok(refusal(material.account))
      })
  }
}

///|
fn native_local_site_source_read_denial(
  account : @authorization.AdmittedAccountConfiguration?,
  tuple : @authorization.AccessTuple,
) -> @authorization.DenyReason? {
  match
    account.map(original => @authorization.evaluate_account(original, tuple)) {
    Some(@authorization.Deny(reason)) => Some(reason)
    _ => None
  }
}

///|
/// The checked Plan supplies the Source tuple. The physical caller cannot
/// substitute a different resource or infer authority from a write decision.
fn authorize_native_local_work_source(
  principal : String,
  connection : String,
  source : NativeLocalWorkSourceOriginal,
  authorize : NativeLocalSourceReadCheck,
) -> Result[Unit, NativeLocalWorkSourceRefusal] {
  match source {
    SourceFree => Ok(())
    ResidentSourceRefs(sources) => {
      guard !sources.is_empty() else { return Err(OtherDenied) }
      for source_ref in sources {
        let decision = authorize(
          { principal, connection, resource: source_ref, operation: "read", },
          None,
        )
        if decision is Err(_) {
          return decision
        }
      }
      Ok(())
    }
    RegisteredEffectSources(sources) => {
      guard !sources.is_empty() else { return Err(OtherDenied) }
      for source in sources {
        let tuple : @authorization.AccessTuple = {
          principal,
          connection: source.profile.connection,
          resource: source.resource,
          operation: "read",
        }
        if native_local_site_source_read_denial(source.profile.account, tuple)
          is Some(_) {
          return Err(AccountDenied(None))
        }
        let decision = authorize(tuple, None)
        if decision is Err(_) {
          return decision
        }
      }
      Ok(())
    }
    RegisteredEffectKeyedSource(original) =>
      authorize(
        {
          principal,
          connection: original.authority.connection,
          resource: original.resource,
          operation: "read",
        },
        Some(original.authority),
      )
    ManagedRelationFiles(_, sources, keyed) =>
      NativeLocalManagedFileSources::Query(sources, keyed).authorize(
        principal, connection, authorize,
      )
    ManagedWholeRelationFiles(_, sources, keyed) =>
      NativeLocalManagedFileSources::WholeSet(sources, keyed).authorize(
        principal, connection, authorize,
      )
  }
}

///|
/// Ask about exactly the same checked physical reads during admission and Work.
fn NativeLocalManagedFileSources::authorize(
  self : Self,
  principal : String,
  connection : String,
  authorize : NativeLocalSourceReadCheck,
) -> Result[Unit, NativeLocalWorkSourceRefusal] {
  let whole = (source : NativeRelationFileWholeSource) => {
    let acquisition = @local.installed_whole_source_acquisition(source.capacity)
    let resource = @rows.row_input_acquisition_target_resource(acquisition)
    let selected = match source.authority {
      Some(original) => (original.connection, resource, Some(original))
      None => (connection, source.source_ref, None)
    }
    guard source.matches_original(acquisition) else { return None }
    Some(selected)
  }
  match self {
    Query(sources, _) => {
      guard !sources.is_empty() else { return Err(OtherDenied) }
      for source in sources {
        let (read_connection, resource, site_account) = match source.input {
          SupplyRows(input) => {
            guard whole(input) is Some(selected) else {
              return Err(OtherDenied)
            }
            selected
          }
          ReadRows(row) => {
            guard @rows.check_row_acquisition_original(
                row.acquisition,
                row.declaration,
                @rows.row_acquisition_requirement(row.acquisition),
              )
              is Ok(_) else {
              return Err(OtherDenied)
            }
            (
              row.authority.connection,
              @rows.row_query_acquisition_target_resource(row.acquisition),
              Some(row.authority),
            )
          }
          BorrowInput(selected) =>
            (
              connection,
              @planning.query_requirement_source(
                selected.original.requirement(),
              ).0,
              None,
            )
        }
        let decision = authorize(
          {
            principal,
            connection: read_connection,
            resource,
            operation: "read",
          },
          site_account,
        )
        if decision is Err(_) {
          return decision
        }
      }
    }
    WholeSet(sources, _) => {
      guard !sources.is_empty() else { return Err(OtherDenied) }
      for source in sources {
        guard whole(source) is Some((read_connection, resource, site_account)) else {
          return Err(OtherDenied)
        }
        let decision = authorize(
          {
            principal,
            connection: read_connection,
            resource,
            operation: "read",
          },
          site_account,
        )
        if decision is Err(_) {
          return decision
        }
      }
    }
  }
  if self.keyed_source() is Some(right) {
    authorize(
      {
        principal,
        connection: right.authority.connection,
        resource: right.resource,
        operation: "read",
      },
      Some(right.authority),
    )
  } else {
    Ok(())
  }
}
