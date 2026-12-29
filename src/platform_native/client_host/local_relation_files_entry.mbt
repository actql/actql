///|
/// Immutable Host locator/provider DATA for one actual checked Query slot.
/// The original Plan/acquisition and current Account remain the authorities.
pub struct NativeRelationFileQuerySource {
  priv input : NativeQueryInput
}

///|
priv enum NativeQueryInput {
  ReadRows(NativePreparedRow)
  SupplyRows(NativeRelationFileWholeSource)
  BorrowInput(NativeBorrowedQuery)
}

///|
priv struct NativePreparedRow {
  source_ref : String
  authority : NativeLocalSiteSourceAuthority
  site : NativeLocalSiteSources
  keyed : NativeLocalSiteKeyedPlan?
  declaration : @rows.RowDeclaration
  acquisition : @rows.RowAcquisition
}

///|
pub(all) enum NativeLocalSiteReadOccurrence {
  QuerySourceRead(
    @host.PreparedClientProgram,
    @local.ClientInstalledPendingSourceSlot,
  )
  EffectSourceRead(
    @host.PreparedClientEffectComputation,
    Int32,
    (Int32, Int32, Int32),
  )
}

///|
pub fn NativeLocalSiteReadOccurrence::index(self : Self) -> Int32 {
  match self {
    QuerySourceRead(_, slot) => slot.occurrence
    EffectSourceRead(_, index, _) => index
  }
}

///|
priv enum NativeLocalSiteReadPhase {
  SourceExecution
  OriginalReadBorrowed
}

///|
pub struct NativeLocalSiteReadScope {
  priv access : NativeLocalRelationOriginalAccess
  priv retain_returned_credential : (
    @credential_resource.NativeReturnedSourceReadGrant,
  ) -> Unit
  priv mut phase : NativeLocalSiteReadPhase
  priv whole : (
    Array[@local.ClientInstalledSourceRead],
    async () -> Bool noraise,
  )?
}

///|
pub struct NativeLocalSiteReadMetadata {
  resource : String
  authority : NativeLocalSiteSourceAuthority
}

///|
pub(all) struct NativeLocalSiteReadRequest {
  source : String
  occurrence : NativeLocalSiteReadOccurrence
  identity : @host.ClientRequestIdentity
  definition : @publication.PublicationContract
  owner : @local.ClientInstalledManagedRun
  ledger : @resources.Ledger
  live : () -> Bool
  current : () -> Bool
  read_scope : NativeLocalSiteReadScope
}

///|
/// Physical HTTP borrows the original authorization and stop boundary.
/// Discovery has an adopted Journal and caller but no Run or task slot.
pub struct NativeLocalHttpSourceAccess {
  live : () -> Bool
  current : () -> Bool
  priv owner : NativeLocalHttpSourceOwner
}

///|
priv enum NativeLocalHttpSourceOwner {
  SourceRun(NativeLocalSiteReadScope)
  Discovery(NativeLocalHttpDiscoveryAccess)
  Publication((() -> Unit) -> () -> Unit)
}

///|
priv struct NativeLocalHttpDiscoveryAccess {
  journal : NativeLocalJournalCapture
  authorize : () -> Bool
  entered : Ref[Bool]
  on_stop : (() -> Unit) -> () -> Unit
}

///|
fn NativeLocalSiteReadRequest::http_access(
  self : Self,
) -> NativeLocalHttpSourceAccess {
  { live: self.live, current: self.current, owner: SourceRun(self.read_scope), }
}

///|
fn NativeLocalSiteReadRequest::begin_original_row_read(
  self : Self,
  declaration : @rows.RowDeclaration,
) -> Result[
  @local.ClientInstalledOriginalSourceRead,
  @local.ClientInstalledManagedRunIssue,
] {
  match self.occurrence {
    QuerySourceRead(program, slot) =>
      @local.begin_installed_original_source_read(
        self.owner,
        program,
        self.identity,
        declaration,
        slot.occurrence,
        coordinates=Some((slot.subject.stage, slot.subject.input, slot.task)),
      )
    EffectSourceRead(prepared, index, coordinates) =>
      @local.begin_installed_effect_original_source_read(
        self.owner,
        prepared,
        self.identity,
        declaration,
        index,
        coordinates,
      )
  }
}

///|
fn NativeLocalRelationOriginalAccess::source_read_scope(
  self : Self,
  retain : (@credential_resource.NativeReturnedSourceReadGrant) -> Unit,
  whole~ : (Array[@local.ClientInstalledSourceRead], async () -> Bool noraise)? = None,
) -> NativeLocalSiteReadScope {
  {
    access: self,
    retain_returned_credential: retain,
    phase: SourceExecution,
    whole,
  }
}

///|
fn NativeLocalSiteReadScope::values_http_access(
  self : Self,
  start : NativeValuesWorkStart,
  current : () -> Bool,
) -> NativeLocalHttpSourceAccess {
  {
    live: () => {
      self.phase is OriginalReadBorrowed ||
      self.access.base.require_execution_scope() is Ok(_)
    },
    current: () => {
      if self.phase is OriginalReadBorrowed {
        guard start is FirstValuesStart(first) else { return false }
        self.access.require_start_current(first, observe_fresh_run=true)
        is Ok(_)
      } else {
        current()
      }
    },
    owner: SourceRun(self),
  }
}

///|
/// Lend the active Source's existing cancellation callback to the physical
/// flight. The callback requests return. Only the flight can confirm it.
pub async fn[T] NativeLocalHttpSourceAccess::with_physical_stop(
  self : Self,
  stop : () -> Unit,
  drive : async () -> T noraise,
) -> T noraise {
  match self.owner {
    Publication(on_stop) => {
      let unregister = on_stop(stop)
      defer unregister()
      drive()
    }
    Discovery(discovery) => {
      let unregister = (discovery.on_stop)(stop)
      defer unregister()
      drive()
    }
    SourceRun(scope) =>
      scope.access.base.operation.with_physical_stop(stop, drive)
  }
}

///|
async fn[T] NativeLocalStoreOperation::with_physical_stop(
  self : Self,
  stop : () -> Unit,
  drive : async () -> T noraise,
) -> T noraise {
  guard self.receiver.source_control is Some(control) else { return drive() }
  control.with_physical_stop(stop, drive)
}

///|
async fn[T] NativeLocalSourceControl::with_physical_stop(
  self : Self,
  stop : () -> Unit,
  drive : async () -> T noraise,
) -> T noraise {
  let previous = self.return_physical
  self.return_physical = Some(() => {
    stop()
    if previous is Some(request) {
      request()
    }
  })
  defer {
    self.return_physical = previous
  }
  if self.stop_requested {
    stop()
  }
  drive()
}

///|
/// Shutdown can borrow the current physical flight's return only. The Run
/// cancellation port can also abort subsequent requests of an approved read.
pub fn NativeLocalStoreOperation::request_work_return(self : Self) -> Unit {
  if self.receiver.source_control is Some(control) {
    control.request_physical_return()
  }
}

///|
fn NativeLocalSourceControl::request_physical_return(self : Self) -> Unit {
  if self.return_physical is Some(request) {
    request()
  }
}

///|
/// Lend only this Source Work's Read for a synchronous physical operation.
pub fn[T] NativeLocalHttpSourceAccess::with_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : (() -> Bool) -> T,
  metadata~ : NativeLocalSiteReadMetadata? = None,
) -> Result[T, NativeClientValuesWorkIssue] {
  self.with_original_read_authorization(
    journal,
    authorize => operation(() => authorize() is Ok(_)),
    metadata~,
  )
}

///|
fn[T] NativeLocalHttpSourceAccess::with_original_read_authorization(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : (() -> Result[Unit, NativeClientValuesWorkIssue]) -> T,
  metadata~ : NativeLocalSiteReadMetadata?,
) -> Result[T, NativeClientValuesWorkIssue] {
  if self.owner is Discovery(discovery) {
    guard physical_equal(discovery.journal, journal) && metadata is None else {
      return Err(AuthorizationDenied)
    }
    return journal
      .with_original_read(_ => {
        discovery.entered.val = true
        defer {
          discovery.entered.val = false
        }
        let authorize = fn() -> Result[Unit, NativeClientValuesWorkIssue] {
          if (discovery.authorize)() {
            Ok(())
          } else {
            Err(AuthorizationDenied)
          }
        }
        operation(authorize)
      })
      .map_err(_ => AuthorizationDenied)
  }
  guard self.owner is SourceRun(scope) &&
    scope.phase is SourceExecution &&
    physical_equal(scope.access.base.operation.receiver.capture, journal) else {
    return Err(AuthorizationDenied)
  }
  scope.access.base.in_original_read(
    (_, authorized) => {
      scope.phase = OriginalReadBorrowed
      defer {
        scope.phase = SourceExecution
      }
      Ok(operation(authorized))
    },
    source=scope.access.source,
    metadata~,
  )
}

///|
/// Native physical sends may already be borrowing this exact Source Read.
/// Check the selected Site and metadata within that same flight.
fn NativeLocalHttpSourceAccess::site_current(
  self : Self,
  journal : NativeLocalJournalCapture,
  metadata : NativeLocalSiteReadMetadata?,
  selected_current : () -> Bool,
) -> Bool {
  if self.owner is Discovery(discovery) {
    guard physical_equal(discovery.journal, journal) && metadata is None else {
      return false
    }
    return if discovery.entered.val {
      (discovery.authorize)() && selected_current()
    } else {
      self.with_original_read(journal, authorize => {
        authorize() && selected_current()
      })
      is Ok(true)
    }
  }
  guard self.owner is SourceRun(scope) &&
    physical_equal(scope.access.base.operation.receiver.capture, journal) else {
    return false
  }
  let check = (authorized : () -> Result[Unit, NativeClientValuesWorkIssue]) => {
    authorized().map(_ => selected_current() && (self.current)())
  }
  match scope.phase {
    SourceExecution =>
      match self.with_original_read_authorization(journal, check, metadata~) {
        Ok(Ok(current)) => current
        Ok(Err(SourceAccountDenied as issue)) => {
          // Keep the Account outcome only after the original Read returned.
          scope.access.base.retain(issue) |> ignore
          false
        }
        _ => false
      }
    OriginalReadBorrowed =>
      scope.access.base.in_original_read(
        (_, authorized) => Ok(check(authorized)),
        source=scope.access.source,
        metadata~,
      )
      is Ok(Ok(true))
  }
}

///|
/// Physical operation for the selected slot on the original Read and Ledger.
pub type NativeLocalSiteRead = async (NativeLocalSiteReadRequest) -> NativeLocalSiteReadOutcome noraise

///|
pub(all) struct NativeLocalSiteReadOutcome {
  capture : @rows.RowSourceCapture?
  close : () -> Bool
  stopped : Bool
  failure : NativeLocalSourceReadFailure?
}

///|
/// Borrow one selected request. The original Work supplies the locator and
/// content custody, while the Site owns the credential use and physical read.
pub(all) struct NativeLocalSiteKeyedRequest {
  source : String
  acquisition : @host.ClientKeyedAcquisition
  request : @host.ClientKeyedRequest
  request_identity : @host.ClientRequestIdentity
  declaration : @rows.RowDeclaration
  page_bytes : Int32
  http_access : NativeLocalHttpSourceAccess
  ledger : @resources.Ledger
  current : () -> Bool
  locate : async () -> Result[String, String] noraise
  charge_verification : (Int32) -> Result[Unit, String]
  capture_content : (Bytes, String, String, String) -> Result[
    String,
    NativeLocalSourceReadFailure,
  ]
  issuer : @values.ReferenceIssuer
}

///|
pub(all) struct NativeLocalSiteKeyedOutcome {
  capture : @rows.RowKeyedSourceCapture?
  close : () -> Bool
  stopped : Bool
  failure : NativeLocalSourceReadFailure?
}

///|
fn managed_relation_file_sources_match(
  managed : @local.ClientInstalledManagedRun,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  sources : Array[NativeRelationFileQuerySource],
) -> Bool {
  guard @local.installed_managed_capture_plan(managed, prepared, request)
    is Ok(plan) &&
    !sources.is_empty() &&
    sources.length() == @local.installed_plan_source_count(plan) else {
    return false
  }
  for index in 0..<sources.length() {
    match sources[index].input {
      SupplyRows(input) => {
        guard @local.prepared_installed_managed_whole_source_capacity(
            plan, index,
          )
          is Some(stored) &&
          physical_equal(stored, input.capacity) &&
          input.matches_original(
            @local.installed_whole_source_acquisition(stored),
          ) else {
          return false
        }
      }
      BorrowInput(original) => {
        guard @local.prepared_installed_catalog_query_capacity(plan, index)
          is Some(capacity) &&
          original.original.matches_query_capacity(capacity) else {
          return false
        }
      }
      ReadRows({ declaration, acquisition: original, .. }) => {
        guard @local.prepared_installed_managed_capture_acquisition(plan, index)
          is Some(acquisition) &&
          physical_equal(acquisition, original) &&
          @rows.check_row_acquisition_original(
            acquisition,
            declaration,
            @rows.row_acquisition_requirement(acquisition),
          )
          is Ok(_) else {
          return false
        }
      }
    }
  }
  true
}

///|
/// Snapshot the finite list of immutable, installed reader selections.
fn snapshot_managed_relation_file_sources(
  inputs : Array[NativeRelationFileQuerySource],
) -> Array[NativeRelationFileQuerySource] {
  inputs.copy()
}

///|
/// One prepared Work entry for the SAME finite captured prefix. Input paths
/// are snapshotted only after its already-quoted original Read/Work frontier.
pub fn NativeLocalHostConnection::prepare_original_managed_relation_files_work_entry(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  managed : @local.ClientInstalledManagedRun,
  inputs : Array[NativeRelationFileQuerySource],
  publisher~ : NativeLocalPublisherBinding? = None,
) -> Result[
  NativeClientRelationFileWorkEntry,
  NativeClientRelationFileWorkFailure,
]? {
  self.prepare_original_managed_file_work_entry(
    operation,
    principal,
    connection,
    request,
    prepared,
    compiled,
    definition,
    managed,
    Query(inputs),
    publisher,
  )
}

///|
fn NativeLocalHostConnection::prepare_original_managed_file_work_entry(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  managed : @local.ClientInstalledManagedRun,
  inputs : NativeLocalManagedFileSources,
  publisher : NativeLocalPublisherBinding?,
) -> Result[
  NativeClientRelationFileWorkEntry,
  NativeClientRelationFileWorkFailure,
]? {
  if !self.source_work_original_read_matches(
      operation, request, prepared, compiled, definition,
    ) {
    return None
  }
  guard configured_https_work_publisher_authority(operation, request, publisher)
    is Ok(configured_https) else {
    return Some(
      Err(relation_file_work_failure(OriginalOperation(AuthorizationDenied))),
    )
  }
  let receiver = operation.receiver
  guard receiver.domain is StoreBusinessDomain(execution) &&
    receiver.original is Some(original) else {
    return None
  }
  let sources_match = match inputs {
    Query(sources) =>
      managed_relation_file_sources_match(managed, prepared, request, sources)
    WholeSet(sources) =>
      managed_whole_relation_file_sources_match(
        managed, prepared, request, sources,
      )
  }
  if !sources_match {
    return Some(Err(relation_file_work_failure(FileWorkSourceBinding)))
  }
  let admission = @local.installed_managed_preparation_admission_original(
    managed, prepared, request,
  )
  let (admission, capacity) = match inputs {
    Query(sources) => {
      guard admission is Some(admission) &&
        @local.installed_managed_file_work_graph(
          managed, prepared, request, compiled, definition,
        )
        is Some(graph) &&
        native_relation_files_work_control_capacity(sources, graph)
        is Some(capacity) else {
        return Some(Err(relation_file_work_failure(FileWorkControlQuote)))
      }
      (admission, capacity)
    }
    WholeSet(sources) => {
      // Quote the supplied-input physical graph of the same Whole Plan.
      guard admission is Some(admission) &&
        @local.installed_managed_file_work_graph(
          managed, prepared, request, compiled, definition,
        )
        is Some(graph) else {
        return Some(Err(relation_file_work_failure(OriginalRunNotCurrent)))
      }
      guard native_relation_whole_files_work_control_capacity(
          sources,
          graph,
          model=@host.client_compiled_run_has_infers(compiled),
          terminal=@host.client_compiled_run_serialization(compiled) is Some(_),
        )
        is Some(capacity) else {
        return Some(Err(relation_file_work_failure(FileWorkControlQuote)))
      }
      (admission, capacity)
    }
  }
  // Snapshot the quoted inputs before admission invokes the current callback.
  // The callback can change the caller's paths or append to its source array.
  let source = match inputs {
    Query(sources) =>
      ManagedRelationFiles(
        managed,
        snapshot_managed_relation_file_sources(sources),
      )
    WholeSet(sources) =>
      ManagedWholeRelationFiles(
        managed,
        snapshot_managed_whole_relation_file_sources(sources),
      )
  }
  let acquired = match
    original.host.prepare_domain_nonmodel_prepared_work_entry(
      original.pair,
      original.read,
      execution,
      admission,
      prepared,
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_execution_bytes(capacity),
    ) {
    None => return None
    Some(Err(issue)) =>
      return Some(Err(relation_file_work_failure(FileWorkEntry(issue))))
    Some(Ok(value)) => value
  }
  let arena = match acquired {
    @arena.ReadyNonModelWorkEntry(value)
    | @arena.PendingNonModelWorkEntry(value) => value
  }
  // The admission's current callback may revoke the original Read or Plan.
  // Recheck that SAME snapshot, not later caller replacements or path growth.
  let ready = acquired is @arena.ReadyNonModelWorkEntry(_) &&
    self.source_work_original_read_matches(
      operation, request, prepared, compiled, definition,
    ) &&
    managed_relation_file_originals_match(source, prepared, request)
  let access : NativeLocalRelationOriginalAccess = {
    base: {
      operation,
      host: self,
      principal,
      connection,
      request,
      configured_https,
      source_delegation: None,
      primary: None,
    },
    source,
  }
  let entry : NativeClientRelationFileWorkEntry = {
    access: Some(access),
    original,
    arena,
    payload: Some((prepared, compiled, definition)),
    capacity,
    unavailable: Err(relation_file_work_failure(Configuration)),
    unavailable_current: Err(OriginalRunNotCurrent),
    unavailable_export: Err(OriginalRunNotCurrent),
    ready,
    used: false,
    closed: false,
  }
  if ready {
    Some(Ok(entry))
  } else {
    Some(
      Err(
        relation_file_work_failure(
          match arena.prepared_capacity_failure() {
            Some(issue) => FileWorkPreparedCapacity(issue)
            None => OriginalRunNotCurrent
          },
          entry=Some(entry),
        ),
      ),
    )
  }
}
