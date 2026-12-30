///|
pub(all) struct InstalledLocalRuntimeSelection {
  root : String
  source : String
  platform : String
  manifest : String
  diagnostic_ceiling : Int32
  state_parent : String
  operator_home : String
  profile_selection : InstalledLocalProfileSelection
  source_profile : String?
  capacity_policy : Json?
  request_limits : @resources.LedgerLimits
  verify_request : InstalledLocalOptions?
  evaluation : InstalledEvaluation?
  registered_sdk : Bool
  project : @host.ClientProjectConfiguration?
  mock_project : (String, () -> String)?
}

///|
#external
pub type InstalledLocalRunObserver

///|
extern "js" fn InstalledLocalRunObserver::enabled(self : Self) -> Bool = "(ports) => ports !== undefined"

///|
extern "js" fn InstalledLocalRunObserver::start(
  self : Self,
) -> (String, String, String) -> Unit = "(ports) => ports.start"

///|
extern "js" fn InstalledLocalRunObserver::cleanup(
  self : Self,
) -> (String, String, String, FixedArray[Int64]) -> Unit = "(ports) => ports.cleanup"

///|
extern "js" fn InstalledLocalRunObserver::values_failure(
  self : Self,
) -> ((String) -> Unit)? = "(ports) => ports.valuesFailure"

///|
extern "js" fn InstalledLocalRunObserver::wait_unavailable(
  self : Self,
) -> ((String, String) -> Unit)? = "(ports) => ports.waitUnavailable"

///|
extern "js" fn InstalledLocalRunObserver::preparation_capacity_refused(
  self : Self,
) -> ((String) -> Unit)? = "(ports) => ports.preparationCapacityRefused"

///|
extern "js" fn InstalledLocalRunObserver::close(self : Self) -> Unit = "(ports) => ports.close()"

///|
extern "js" fn InstalledLocalRunObserver::open_observation(
  self : Self,
) -> ((
  (String, String, String, String, String, String, String?, Int32) -> Bool,
  (String, String, String, String, String, Int64, Int64, Int64, String?) -> (
    Int32,
    String?,
  )?,
  (String, String, String) -> String?,
  () -> InstalledSelectedRowsPort,
) -> Bool)? = "(ports) => ports.openObservation"

///|
extern "js" fn InstalledLocalRunObserver::accepted(
  self : Self,
) -> ((String, String, String, String) -> Unit)? = "(ports) => ports.accepted"

///|
extern "js" fn InstalledLocalRunObserver::observe_resources(
  self : Self,
) -> ((String, String, String, String?) -> Unit)? = "(ports) => ports.resourceObserver?.()"

///|
extern "js" fn InstalledLocalRunObserver::observe_check(
  self : Self,
) -> ((String, String, Double, String?) -> Unit)? = "(ports) => ports.observeCheck"

///|
#external
priv type InstalledRunFields

///|
#external
priv type InstalledOptionalNumber

///|
extern "js" fn installed_observation_number(
  present : Bool,
  value : Double,
) -> InstalledOptionalNumber = "(present, value) => present ? value : undefined"

///|
fn installed_optional_observation_number(
  value : Double?,
) -> InstalledOptionalNumber {
  match value {
    None => installed_observation_number(false, 0.0)
    Some(value) => installed_observation_number(true, value)
  }
}

///|
extern "js" fn installed_run_fields(
  task : Int32?,
  outcome : String?,
  revision : InstalledOptionalNumber,
  physical_stop : String?,
  attempt_cid : String?,
  code : String?,
  phase : String?,
  kind : String?,
) -> InstalledRunFields =
  #| (task, outcome, revision, physicalStop, attemptCid, code, phase, kind) => ({
  #|   task, outcome, revision, physicalStop, attemptCid,
  #|   primaryDiagnostic: code == null ? undefined : {code, phase, kind}
  #| })

///|
extern "js" fn InstalledLocalRunObserver::observe_run_fact(
  self : Self,
) -> ((
  String,
  String,
  String,
  String,
  String,
  InstalledRunFields,
  InstalledOptionalNumber,
  String?,
) -> Bool)? = "(ports) => ports.emitRunFact"

///|
extern "js" fn InstalledLocalRunObserver::emit_run_selected_rows(
  self : Self,
  namespace_id : String,
  scope : String,
  definition : String,
  rows : Int32,
) -> Unit = "(ports, ns, scope, definition, rows) => ports.emitRunSelectedRows(ns, scope, definition, rows)"

///|
extern "js" fn InstalledLocalRunObserver::bind_observation(
  self : Self,
  emit : () -> Unit,
) -> () -> Unit = "(ports, emit) => ports.bindObservation?.(emit) ?? emit"

///|
extern "js" fn InstalledLocalRunObserver::note_observation_loss(
  self : Self,
) -> Unit = "(ports) => ports.noteObservationLoss?.()"

///|
extern "js" fn InstalledLocalRunObserver::drain_observation(
  self : Self,
) -> @js_async.Promise[Bool] = "(ports) => ports.drainObservation === undefined ? Promise.resolve(true) : ports.drainObservation()"

///|
fn InstalledLocalRunObserver::run_fact_sink(
  self : Self,
) -> ((String, String, String, @installed_host.NativeInstalledRunFact) -> Unit)? {
  guard self.observe_run_fact() is Some(emit) else { return None }
  Some((namespace_id, authority_scope_cid, definition_cid, fact) => {
    fact.emit_projection(
      record => {
        emit(
          namespace_id,
          authority_scope_cid,
          definition_cid,
          record.operation,
          record.event,
          installed_run_fields(
            record.task,
            record.outcome,
            installed_optional_observation_number(
              record.revision.map(revision => revision.to_double()),
            ),
            record.physical_stop,
            record.attempt_cid,
            record.primary_diagnostic.map(failure => failure.0),
            record.primary_diagnostic.map(failure => failure.1),
            record.primary_diagnostic.map(failure => failure.2),
          ),
          installed_optional_observation_number(record.duration_ms),
          record.owner_fact_key,
        )
      },
      rows => {
        self.emit_run_selected_rows(
          namespace_id, authority_scope_cid, definition_cid, rows,
        )
      },
    )
  })
}

///|
fn InstalledLocalRunObserver::installed_run_observation(
  self : Self,
  project : (() -> Unit) -> Unit,
) -> @installed_host.NativeInstalledRunObservation? {
  self
  .run_fact_sink()
  .map(emit => {
    now: installed_check_monotonic_time,
    emit: (key, fact) => {
      project(() => {
        emit(
          key.namespace_id,
          key.authority_scope_cid,
          key.definition_cid,
          fact,
        )
      })
    },
  })
}

///|
fn InstalledLocalRunObserver::accepted_run_observation(
  self : Self,
  project : (() -> Unit) -> Unit,
) -> ((String, String, String, String) -> Unit)? {
  self
  .accepted()
  .map(initialize => {
    let emit = self.run_fact_sink()
    (namespace_id, authority_scope_cid, definition_cid, request) => {
      // Initialize the original budget and publish its admission in one turn.
      project(() => {
        initialize(namespace_id, authority_scope_cid, definition_cid, request)
        if emit is Some(emit) {
          emit(
            namespace_id,
            authority_scope_cid,
            definition_cid,
            ObservedDefinitionAdmission,
          )
        }
      })
    }
  })
}

///|
fn InstalledLocalRuntime::install_run_observer(
  self : Self,
  observer : InstalledLocalRunObserver,
) -> Bool {
  guard self.journal is Some(journal) else { return false }
  let start = observer.start()
  let cleanup = observer.cleanup()
  self.run_observer = Some(observer)
  let project = emit => {
    if !journal.defer_journal_observation(observer.bind_observation(emit)) {
      observer.note_observation_loss()
    }
  }
  if observer.open_observation() is Some(open) {
    let run = observer.installed_run_observation(project)
    guard journal.enable_journal_observation(run~) &&
      open(
        (
          namespace_id,
          authority_scope_cid,
          definition_cid,
          request,
          scope,
          revision,
          context,
          maximum,
        ) => {
          journal.initialize_observation_budget(
            { namespace_id, authority_scope_cid, definition_cid, },
            request,
            scope,
            revision,
            context,
            maximum,
          )
        },
        (
          namespace_id,
          authority_scope_cid,
          definition_cid,
          scope,
          revision,
          bytes,
          max_records,
          max_bytes,
          fact,
        ) => {
          match
            journal.consume_observation_budget(
              { namespace_id, authority_scope_cid, definition_cid, },
              scope,
              revision,
              bytes,
              max_records,
              max_bytes,
              fact,
            ) {
            Some(ObservationCharged(context)) => Some((1, context))
            Some(ObservationLimited) => Some((0, None))
            Some(ObservationRepeated) => Some((2, None))
            None => None
          }
        },
        (namespace_id, authority_scope_cid, definition_cid) => {
          journal.observe_run_id({
            namespace_id,
            authority_scope_cid,
            definition_cid,
          })
        },
        open_installed_selected_rows,
      ) else {
      return false
    }
  }
  journal.install_authorization_observer(
    start,
    (namespace_id, scope, definition, ledger) => {
      cleanup(
        namespace_id,
        scope,
        definition,
        @resources.ledger_usage_values(@resources.ledger_usage(ledger)),
      )
      if observer.observe_resources() is Some(emit) {
        let limits = @resources.ledger_limits(ledger)
        let usage = @resources.ledger_usage(ledger)
        project(() => {
          let wire = @resources.ledger_resource_observation_json(limits, usage)
          emit(namespace_id, scope, definition, wire)
        })
      }
    },
    accepted=observer.accepted_run_observation(project),
  )
}

///|
pub type InstalledLocalConfiguredHttps = @installed_host.NativeLocalConfiguredHttpsOpening

///|
struct InstalledLocalRuntime {
  read : @installed_arena.InstalledArenaPinnedLocalRead
  connections : @host.ClientLocalConnectionOwner
  root_primitives : @local_filesystem.LocalRootPrimitives
  diagnostic_ceiling : Int32
  crypto : @local_crypto.Library
  capacity_policy : Json?
  mut request_limits : @resources.LedgerLimits
  verify_request : InstalledLocalOptions?
  evaluation : InstalledEvaluation?
  mut runtime : @installed_host.NativeLocalPackagedRuntime?
  mut retained : @installed_host.NativeLocalRetainedProductOpening?
  mut adoption : @installed_host.NativeLocalAdoptionCapture?
  mut journal : @installed_host.NativeLocalJournalCapture?
  mut configured_https_scope : String?
  https_body_turn : @async.Mutex
  close_turn : @async.Mutex
  mut https_body : ConfiguredHttpsRequestBody?
  http_sources : Array[@installed_host.NativeLocalSiteSources]
  http_discoveries : Array[@installed_host.NativeLocalHttpDiscoverySite]
  http_source_cleanup : @installed_host.NativeLocalHttpSourceCleanup
  mut source_credential_command : JsRunSourceCredentialCommand?
  mut site_close : (() -> @js_async.Promise[Bool])?
  mut host_component_cid : String?
  mut placed_file_site_close : (() -> @js_async.Promise[Bool])?
  submissions : Array[InstalledLocalSubmissionSlot]
  mut saved_read : InstalledLocalSavedRead?
  mut static_check : InstalledLocalCheckWork?
  mut checkpoint_answer : InstalledLocalCheckpointAnswerWork?
  mut returned_run_failures : Array[InstalledLocalReturnedRunFailure]
  mut debug_work : InstalledLocalDebugWork?
  requires_registered_sdk : Bool
  mut run_observer : InstalledLocalRunObserver?
  mut check_context_key : Bytes?
  project : @host.ClientProjectConfiguration?
  project_files_enabled : Bool
  mut project_files : @installed_host.NativeLocalProjectFiles?
  mut project_http : @installed_host.NativeLocalProjectHttpSources?
  mut project_rest_decoders : ((String) -> @rest_list.RestPageTransform?)?
}

///|
pub(all) enum InstalledLocalRuntimeIssue {
  Read(@installed_arena.InstalledArenaPinnedLocalReadIssue)
  Runtime(@installed_host.NativeLocalPackagedRuntimeIssue)
  Crypto(@local_crypto.NativeSignatureIssue)
  Adoption(@installed_host.NativeLocalAdoptionIssue)
  Journal(@installed_host.NativeLocalAdoptionCaptureIssue)
  Submission(InstalledLocalSubmissionIssue)
  SavedRead(InstalledLocalSavedReadIssue)
  SavedState(@installed_host.NativeClientSavedRunStateIssue)
  FileSiteBundle(@runtime_bundle.NativeRuntimeBundleStoreIssue)
  FileSiteProducer(@remote_runtime.NativeRemoteRuntimeIssue)
  FileSiteListener
  CheckpointAnswer(@installed_host.NativeLocalRegisteredModelAnswerIssue)
  EffectCheckpointAnswer(@installed_host.NativeLocalSavedEffectAnswerIssue)
  CheckpointAnswerUnconfirmed(InstalledLocalRuntimeIssue)
  OperationAndReturnFailed(
    InstalledLocalRuntimeIssue,
    InstalledLocalRuntimeIssue,
  )
}

///|
fn[T] installed_operation_with_return(
  reply : Result[T, InstalledLocalRuntimeIssue],
  returned : Result[Unit, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  match (reply, returned) {
    (_, Ok(_)) => reply
    (Ok(_), Err(return_issue)) => Err(return_issue)
    (Err(primary), Err(return_issue)) =>
      Err(OperationAndReturnFailed(primary, return_issue))
  }
}

///|
fn InstalledLocalRuntimeIssue::primary_operation_issue(self : Self) -> Self {
  match self {
    OperationAndReturnFailed(primary, _) => primary.primary_operation_issue()
    _ => self
  }
}

///|
pub(all) enum InstalledLocalRuntimeFailure {
  Refused(InstalledLocalOpeningRefusal)
  CleanupPending(
    InstalledLocalRuntime,
    InstalledLocalOpeningRefusal,
    InstalledLocalRuntimeIssue,
  )
}

///|
pub(all) struct InstalledLocalOpeningRefusal {
  code : String
  cause : InstalledLocalRuntimeIssue
}

///|
fn InstalledLocalRuntimeIssue::opening_refusal(
  self : Self,
) -> InstalledLocalOpeningRefusal {
  let code = match self {
    Adoption(LegacyHostRootFormat) => "LegacyHostRootFormat"
    Adoption(MockProjectInput(issue)) => issue.code()
    _ => "LocalHostOpeningUnavailable"
  }
  { code, cause: self, }
}

///|
fn opening_refused(
  issue : InstalledLocalRuntimeIssue,
) -> InstalledLocalRuntimeFailure {
  Refused(issue.opening_refusal())
}

///|
fn open_installed_local_runtime(
  profile : @installed_arena.InstalledArenaPinnedLocalReadProfile,
  selection : InstalledLocalRuntimeSelection,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
  configured_https : InstalledLocalConfiguredHttps?,
  grow_in_process_read~ : Bool = false,
  initialize_https~ : (String, String, String)? = None,
  fresh_at~ : String? = None,
  workerd? : InstalledWorkerdOriginals,
  connector_publication~ : String? = None,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  let crypto = match @local_crypto.bind_local_crypto(crypto) {
    Ok(library) => library
    Err(issue) => return Err(opening_refused(Crypto(issue)))
  }
  let capture = fn(
    read : @installed_arena.InstalledArenaPinnedLocalRead,
  ) -> InstalledLocalRuntime {
    {
      read,
      connections: @host.ClientLocalConnectionOwner::new(),
      root_primitives: filesystem,
      diagnostic_ceiling: selection.diagnostic_ceiling,
      crypto,
      capacity_policy: selection.capacity_policy,
      request_limits: selection.request_limits,
      verify_request: selection.verify_request,
      evaluation: selection.evaluation,
      runtime: None,
      retained: None,
      adoption: None,
      journal: None,
      configured_https_scope: None,
      https_body_turn: @async.Mutex(),
      close_turn: @async.Mutex(),
      https_body: None,
      http_sources: [],
      http_discoveries: [],
      http_source_cleanup: @installed_host.NativeLocalHttpSourceCleanup::new(),
      source_credential_command: None,
      site_close: None,
      host_component_cid: None,
      placed_file_site_close: None,
      project_http: None,
      project_rest_decoders: None,
      submissions: [],
      saved_read: None,
      static_check: None,
      checkpoint_answer: None,
      returned_run_failures: [],
      debug_work: None,
      requires_registered_sdk: selection.registered_sdk,
      run_observer: None,
      check_context_key: None,
      project: selection.project,
      project_files_enabled: selection.profile_selection is AdoptedInstallation,
      project_files: None,
    }
  }
  let read = match
    @installed_host.open_native_local_packaged_read_with_pinned_journal(
      selection.source,
      selection.manifest,
      profile,
      grow_in_process_read~,
    ) {
    Ok(read) => read
    Err(Refused(issue)) => return Err(opening_refused(Read(issue)))
    Err(CleanupPending(read, primary, cleanup)) =>
      return Err(
        CleanupPending(
          capture(read),
          InstalledLocalRuntimeIssue::Read(primary).opening_refusal(),
          Read(cleanup),
        ),
      )
  }
  let original = capture(read)
  match
    original.open(
      selection,
      journal_open,
      configured_https,
      initialize_https~,
      fresh_at~,
      workerd?,
      connector_publication~,
    ) {
    Ok(_) => Ok(original)
    Err(primary) => {
      original.connections.begin_close() |> ignore
      match original.close_runtime_originals() {
        Ok(_) => Err(opening_refused(primary))
        Err(cleanup) =>
          Err(CleanupPending(original, primary.opening_refusal(), cleanup))
      }
    }
  }
}

///|
fn InstalledLocalRuntime::open(
  self : Self,
  selection : InstalledLocalRuntimeSelection,
  journal_open : @installed_host.NativeLocalJournalOpen,
  https : InstalledLocalConfiguredHttps?,
  initialize_https~ : (String, String, String)? = None,
  fresh_at~ : String? = None,
  workerd? : InstalledWorkerdOriginals,
  connector_publication~ : String? = None,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard self.read.originals() is Some((host, read, pair)) else {
    return Err(Runtime(OriginalReadUnavailable))
  }
  if connector_publication is None {
    let opened = @installed_host.open_native_local_packaged_runtime_in_original_read(
      Some((host, read)),
      selection.root,
      selection.source,
      selection.platform,
      selection.manifest,
      selection.diagnostic_ceiling,
      original_resources=Some(pair),
      workerd_wire?=workerd.map(value => value.wire),
      root_primitives=self.root_primitives,
    )
    match opened {
      Ok(runtime) => self.runtime = Some(runtime)
      Err(Refused(issue)) => return Err(Runtime(issue))
      Err(Pending(runtime, issue)) => {
        self.runtime = Some(runtime)
        return Err(Runtime(issue))
      }
    }
  }
  let retained = @installed_host.prepare_native_local_retained_product_opening(
    selection.state_parent,
    selection.diagnostic_ceiling,
    host,
    pair,
    read,
    self.crypto,
    0L,
    journal_open~,
    durability=if workerd is Some(_) { Volatile } else { Durable },
    root_primitives=self.root_primitives,
    shared=connector_publication is None,
    runtime=self.runtime,
  )
  self.retained = Some(retained)
  if connector_publication is Some(principal) {
    return retained
      .admit_connector_publication(principal, clear_connector_publication_key)
      .map_err(issue => Adoption(issue))
  }
  if initialize_https is Some((parent, name, at)) {
    guard https is Some(https) else { return Err(Adoption(InvalidInput)) }
    let scope = https.scope(selection.state_parent)
    return retained
      .open_initial_configured_https_journal(
        parent,
        name,
        https.principal,
        https.connection,
        scope,
        https.account_wire,
        at,
        https.ttl_ms,
        https.max_records,
        https.max_snapshot_bytes,
        https.max_retained_intent_bytes,
        self.root_primitives.read_effective_account,
        adoption => self.adoption = Some(adoption),
      )
      .map(result => {
        let (journal, policy) = result
        self.set_installed_journal(Some(journal))
        self.configured_https_scope = Some(
          @host.client_local_node_values_installed_scope_cid(policy),
        )
      })
      .map_err(issue => Journal(issue))
  }
  retained
  .open_adopted_sdk_journal(
    self.root_primitives.read_effective_account,
    adoption => self.adoption = Some(adoption),
    journal => self.set_installed_journal(Some(journal)),
    operator_home=selection.operator_home,
    source_profile=selection.source_profile,
    require_mock=selection.profile_selection is AdoptedMockInstallation,
    https~,
    fresh_at~,
    protected_account=workerd.bind(value => value.protected_account),
    mock_project=selection.mock_project,
    project=selection.project,
    operator_adoption=workerd.bind(value => value.operator_adoption),
  )
  .map(scope => {
    self.configured_https_scope = scope
    if retained.operator_request_limits() is Some(limits) {
      self.request_limits = limits
    }
  })
  .map_err(issue => {
    match issue {
      @installed_host.AdoptedSdkObservation(issue) => Adoption(issue)
      @installed_host.AdoptedSdkJournal(issue) => Journal(issue)
    }
  })
}

///|
#export_name("clientCloseInstalledLocalRuntime")
pub fn client_close_installed_local_runtime(
  original : InstalledLocalRuntime,
) -> @js_async.Promise[Result[Unit, InstalledLocalRuntimeIssue]] {
  @js_async.Promise::from_async(() => original.close_runtime())
}

///|
async fn InstalledLocalRuntime::close_runtime(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  self.close_turn.acquire()
  defer self.close_turn.release()
  self.connections.stop_accepting()
  if self.debug_work is Some(work) {
    work.session.stop()
  }
  if self.https_body is Some(body) {
    match body.close() {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  if !self.connections.await_returns(1000) {
    for slot in self.submissions {
      if slot.work.publication_store.operation is Some(operation) {
        operation.request_work_return()
      }
    }
    guard self.connections.await_returns(5000) else {
      return Err(Adoption(OriginalResourceScopePending))
    }
  }
  if self.close_runtime_requests() is Err(issue) {
    return Err(issue)
  }
  if self.placed_file_site_close is Some(close) {
    let stopped = close().wait() catch { _ => false }
    guard stopped else { return Err(Adoption(OriginalResourceScopePending)) }
    self.placed_file_site_close = None
  }
  // The Site returns active Discovery flights before their key and CA are returned.
  if self.site_close is Some(close) {
    let stopped = close().wait() catch { _ => false }
    guard stopped else { return Err(Adoption(OriginalResourceScopePending)) }
    self.site_close = None
  }
  if !self.http_source_cleanup.close() {
    return Err(Adoption(OriginalResourceScopePending))
  }
  self.http_sources.clear()
  self.http_discoveries.clear()
  self.project_http = None
  if self.saved_read is Some(read) {
    guard read.connection is None else { return Err(SavedRead(ReadPending)) }
    match self.close_saved_read(read) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  if self.run_observer is Some(observer) {
    if self.journal is Some(journal) {
      journal.flush_observation_callbacks()
    }
    guard (observer.drain_observation().wait() catch { _ => false }) else {
      return Err(Adoption(OriginalResourceScopePending))
    }
  }
  self
  .close_runtime_originals()
  .map(_ => {
    self.returned_run_failures.clear()
    if self.run_observer is Some(observer) {
      observer.close()
      self.run_observer = None
    }
  })
}

///|
async fn InstalledLocalRuntime::close_runtime_requests(
  original : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  if original.static_check is Some(check) {
    guard check.connection is None &&
      original.return_static_check(check) is Ok(_) else {
      return Err(Adoption(OriginalResourceScopePending))
    }
  }
  if original.checkpoint_answer is Some(work) {
    guard work.connection is None else {
      return Err(Adoption(OriginalResourceScopePending))
    }
    if original.close_checkpoint_answer() is Err(issue) {
      return Err(issue)
    }
  }
  while original.submissions.last() is Some(slot) {
    match slot.work.close_after_physical_children() {
      Err(issue) => return Err(Submission(issue))
      Ok(_) => original.forget_submission(slot.work)
    }
  }
  Ok(())
}

///|
fn InstalledLocalRuntime::close_runtime_originals(
  original : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  @installed_host.close_original_local_host(
    () => (original.retained, original.adoption),
    () => original.runtime,
    Some(original.read),
    issue => {
      match issue {
        Runtime(cause) => Runtime(cause)
        Crypto(cause) => Crypto(cause)
        Read(cause) | ReadDomains(cause) => Read(cause)
        Installation(
          AdoptionOriginal(cause)
          | AdoptionJournal(JournalAdoption(cause)),
        )
        | UnopenedAdoption(AdoptionOriginal(cause)) => Adoption(cause)
        Installation(_) | UnopenedAdoption(_) =>
          Adoption(OriginalResourceScopePending)
      }
    },
    crypto=original.crypto,
    after_installation=() => {
      original.retained = None
      original.adoption = None
      original.set_installed_journal(None)
      original.configured_https_scope = None
    },
    after_runtime=() => original.runtime = None,
  )
}

///|
fn InstalledLocalRuntime::set_installed_journal(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture?,
) -> Unit {
  let previous = self.journal
  self.journal = journal
  if previous is Some(previous) {
    previous.notify_original_read_return()
  }
}

///|
struct InstalledLocalSdkLease {
  original : InstalledLocalRuntime
  connection : @host.ClientLocalConnectionLease
  owns_runtime : Bool
}

///|
#export_name("clientAcquireInstalledLocalSdk")
pub fn client_acquire_installed_local_sdk(
  original : InstalledLocalRuntime,
  owns_runtime : Bool,
) -> Result[InstalledLocalSdkLease, (String, InstalledLocalRuntimeIssue)] {
  guard original.journal is Some(_) &&
    original.configured_https_scope is None &&
    (
      !original.requires_registered_sdk ||
      original.runtime.bind(runtime => {
        runtime.registered_model_provider_original()
      })
      is Some(_)
    ) &&
    original.connections.connect() is Some(connection) else {
    return Err(installed_connection_public_issue(Adoption(Closed)))
  }
  Ok({ original, connection, owns_runtime, })
}

///|
fn installed_connection_public_issue(
  issue : InstalledLocalRuntimeIssue,
) -> (String, InstalledLocalRuntimeIssue) {
  let code = match issue {
    Adoption(
      Journal(RuntimeBinding(CapacityPolicyMismatch))
      | InstallationReadTransactionFailure(
        Journal(RuntimeBinding(CapacityPolicyMismatch)),
        _,
      ),
    ) => "InstalledHostConfigurationMismatch"
    Adoption(cause) => cause.source_access_code("ClientConnectionDenied")
    _ => "ClientConnectionDenied"
  }
  (code, issue)
}

///|
#export_name("clientSealInstalledLocalSdk")
pub fn client_seal_installed_local_sdk(lease : InstalledLocalSdkLease) -> Unit {
  lease.connection.seal()
}

///|
/// The Node adapter supplies the packaged member index as an original body.
#export_name("clientOpenInstalledLocalSdk")
pub fn client_open_installed_local_sdk(
  root : String,
  artifact : String,
  state_parent : String,
  operator_home : String,
  options : InstalledLocalOptionsSelection,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
  now : () -> Double,
  project_directory : String,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  open_selected_sdk(
    Packaged(root, artifact),
    state_parent,
    operator_home,
    options,
    filesystem,
    crypto,
    journal_open,
    now,
    project_directory,
  )
}

///|
pub(all) struct WorkerdProjectFile {
  path : String
  bytes : Bytes
}

///|
/// The installation creates its private home and parents once. Only normal SDK
/// adoption may create or reopen the state directory underneath it.
#export_name("clientWorkerdFilesystem")
pub fn client_workerd_filesystem(
  effective_user : UInt32,
  account : (Bytes) -> Int32,
  operator_home : String,
  project_files : FixedArray[WorkerdProjectFile],
  project_directory : String,
  state_parent : String,
  adopt_operator : Bool,
) -> Result[
  @local_filesystem.LocalRootPrimitives,
  @local_filesystem.NativeFilesystemIssue,
] {
  let filesystem = match
    @filesystem_memory.new_filesystem(
      effective_user~,
      read_effective_account=account,
      operator_home~,
    ) {
    Ok(filesystem) => filesystem
    Err(issue) => return Err(issue)
  }
  if adopt_operator {
    for
      directory in [
        state_parent,
        state_parent + "/source",
        operator_home + "/.config",
        operator_home + "/.config/actql",
      ] {
      match (filesystem.mkdir)(directory, 0o700U) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
  }
  let journal_root = state_parent +
    "/" +
    @host.client_local_journal_state_directory()
  for file in project_files {
    if !state_parent.is_empty() &&
      (file.path == journal_root || file.path.has_prefix(journal_root + "/")) {
      return Err(InvalidName)
    }
    if adopt_operator {
      guard file.path.has_prefix(operator_home + "/") ||
        file.path.has_prefix(state_parent + "/source/") else {
        return Err(InvalidName)
      }
    } else {
      guard (
          project_directory == operator_home ||
          project_directory.has_prefix(operator_home + "/")
        ) &&
        file.path.has_prefix(project_directory + "/") else {
        return Err(InvalidName)
      }
      // The installed home already exists. A declared Project below it can
      // first acquire its own parent directories along with the source file.
      if @filesystem_memory.prepare_installation_file_parent(
          filesystem,
          operator_home,
          file.path,
        )
        is Err(issue) {
        return Err(issue)
      }
    }
    let fd = match (filesystem.create_exclusive)(file.path, 0o600U) {
      Ok(fd) => fd
      Err(issue) => return Err(issue)
    }
    let size = file.bytes.length()
    let written = (filesystem.write_at)(fd, 0L, file.bytes, 0, size)
    if (filesystem.close)(fd) is Err(issue) {
      return Err(issue)
    }
    match written {
      Ok(count) if count == size => ()
      Ok(_) => return Err(Write("incomplete Workerd project file"))
      Err(issue) => return Err(issue)
    }
  }
  Ok(filesystem)
}

///|
/// Retain the registration with the installation, across SDK connections.
#export_name("clientWorkerdJournal")
pub fn client_workerd_journal() -> @journal.Backend? {
  guard @journal.Registry::new([@journal_memory.registration()]) is Ok(registry) else {
    return None
  }
  guard registry.select({ control: "memory", run: "memory", }) is Ok(backend) else {
    return None
  }
  Some(backend)
}

///|
#export_name("clientOpenInstalledWorkerdSdk")
pub fn client_open_installed_workerd_sdk(
  wire : String,
  source : String,
  manifest : String,
  state_parent : String,
  operator_home : String,
  options : InstalledLocalOptionsSelection,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @node_crypto.NodeCryptoModule,
  journal : @journal.Backend,
  now : () -> Double,
  project_directory : String,
  protected_account : Bytes?,
  adopt_operator : Bool,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  let operator_adoption : @installed_host.NativeLocalJournalAdoptionOpen? = if adopt_operator {
    Some((path, bound) => journal.reopen_for_adoption(path, bound))
  } else {
    None
  }
  open_selected_sdk(
    Workerd({ wire, source, manifest, protected_account, operator_adoption, }),
    state_parent,
    operator_home,
    options,
    filesystem,
    @node_crypto.local_crypto(crypto),
    (path, fresh, bound) => journal.open(path, fresh, bound),
    now,
    project_directory,
  )
}

///|
priv struct InstalledWorkerdOriginals {
  wire : String
  source : String
  manifest : String
  protected_account : Bytes?
  operator_adoption : @installed_host.NativeLocalJournalAdoptionOpen?
}

///|
priv enum InstalledSdkOriginals {
  Packaged(String, String)
  Workerd(InstalledWorkerdOriginals)
}

///|
fn open_selected_sdk(
  originals : InstalledSdkOriginals,
  state_parent : String,
  operator_home : String,
  options : InstalledLocalOptionsSelection,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
  now : () -> Double,
  project_directory : String,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  let state_parent = if state_parent.is_empty() &&
    options.project is Some(project) {
    guard @installed_host.native_local_project_absolute_path(
        project_directory,
        project.state_directory(),
      )
      is Some(state) else {
      return Err(opening_refused(Adoption(InvalidInput)))
    }
    state
  } else {
    state_parent
  }
  let fresh_at = if options.registered_sdk {
    None
  } else {
    @values.epoch_milliseconds_timestamp(now().to_int64())
  }
  open_installed_local_packaged_sdk(
    originals,
    state_parent,
    operator_home,
    options,
    filesystem,
    crypto,
    journal_open,
    None,
    mock_project=if options.profile is AdoptedMockInstallation {
      Some(
        (
          project_directory,
          () => {
            @values.epoch_milliseconds_timestamp(now().to_int64()).unwrap_or("")
          },
        ),
      )
    } else {
      None
    },
    fresh_at~,
  )
}

///|
/// Use the configured installation's original policy in the fixed Journal.
#export_name("clientOpenInstalledConfiguredHttps")
pub fn client_open_installed_configured_https(
  root : String,
  artifact : String,
  state_parent : String,
  configured : InstalledLocalConfiguredHttps,
  options : InstalledLocalOptionsSelection,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
  operator_home : String,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  guard options.profile is AdoptedInstallation else {
    return Err(opening_refused(Adoption(UninstalledBootstrapProfile)))
  }
  open_installed_local_packaged_sdk(
    Packaged(root, artifact),
    state_parent,
    operator_home,
    options,
    filesystem,
    crypto,
    journal_open,
    Some(configured),
  )
}

///|
/// The public HTTPS transport opens the original adopted installation.
#export_name("clientOpenAdoptedConfiguredHttps")
pub fn client_open_adopted_configured_https(
  root : String,
  artifact : String,
  state_parent : String,
  principal : String,
  connection : String,
  account_wire : Bytes,
  options : InstalledLocalOptionsSelection,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
  operator_home : String,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  // These are the existing installed HTTPS Journal ceilings. Operator
  // installations still select their retained Journal from the adopted file.
  let configured : InstalledLocalConfiguredHttps = {
    principal,
    connection,
    account_wire,
    capacity_policy_cid: None,
    lookup_policy_cid: None,
    ttl_ms: 604800000.0,
    max_records: @host.client_local_product_sdk_settings().journal_record_limit,
    max_snapshot_bytes: 67108864L,
    max_retained_intent_bytes: 67108864L,
  }
  client_open_installed_configured_https(
    root, artifact, state_parent, configured, options, filesystem, crypto, journal_open,
    operator_home,
  )
}

///|
/// Initialize the configured installation through the adopted Host's
/// existing Product capture, with the same opener used for restoration.
#export_name("clientInitializeInstalledConfiguredHttps")
pub fn client_initialize_installed_configured_https(
  root : String,
  artifact : String,
  installation_parent : String,
  installation_name : String,
  configured : InstalledLocalConfiguredHttps,
  options : InstalledLocalOptionsSelection,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
  now : Double,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  guard options.profile is AdoptedInstallation &&
    options.source_profile is None &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err(opening_refused(Adoption(UninstalledBootstrapProfile)))
  }
  open_installed_local_packaged_sdk(
    Packaged(root, artifact),
    installation_parent + "/" + installation_name,
    "",
    options,
    filesystem,
    crypto,
    journal_open,
    Some(configured),
    initialize_https=Some((installation_parent, installation_name, at)),
  )
}

///|
#export_name("clientInstalledConfiguredHttpsScope")
pub fn client_installed_configured_https_scope(
  original : InstalledLocalRuntime,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(_) &&
    original.configured_https_scope is Some(scope) else {
    return Err(Adoption(Closed))
  }
  Ok(scope)
}

///|
fn open_installed_local_packaged_sdk(
  originals : InstalledSdkOriginals,
  state_parent : String,
  operator_home : String,
  options : InstalledLocalOptionsSelection,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
  configured : InstalledLocalConfiguredHttps?,
  initialize_https~ : (String, String, String)? = None,
  mock_project~ : (String, () -> String)? = None,
  fresh_at~ : String? = None,
  connector_publication~ : String? = None,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  let (root, source, platform, manifest, workerd) = match originals {
    Workerd(value) => ("", value.source, "workerd", value.manifest, Some(value))
    Packaged(root, artifact) => {
      let metadata = @json.parse(artifact) catch {
        _ => return Err(opening_refused(Runtime(InvalidManifest)))
      }
      guard metadata is Object(fields) &&
        fields.get("sourceSha") is Some(String(source)) &&
        fields.get("platform") is Some(String(platform)) &&
        fields.get("localRuntime") is Some(Object(runtime)) &&
        runtime.get("sha256") is Some(String(manifest)) else {
        return Err(opening_refused(Runtime(InvalidManifest)))
      }
      (root, source, platform, manifest, None)
    }
  }
  let mib = 1048576L
  guard @client.client_local_preparation_initial_limits(
      @client.client_local_resource_policy(),
    )
    is Some(limits) else {
    return Err(opening_refused(Adoption(ConfigurationLimit)))
  }
  let read_extent = 8L * mib
  let (read_budget, read_limits) = @installed_arena.installed_local_read_budget(
    limits, read_extent,
  )
  let backing_bytes = read_limits.retained_bytes + read_limits.execution_bytes
  let journal_bytes = @installed_arena.installed_local_journal_capacity()
  let host_bytes = backing_bytes + journal_bytes + backing_bytes
  let (read_bytes, _) = @installed_arena.installed_local_site_initial_capacity(
    read_budget, read_limits,
  )
  let (host_limits, journal_limits) = @installed_arena.installed_local_host_journal_limits(
    host_bytes,
    journal_bytes,
    request_preparation=Some(limits),
  )
  let profile : @installed_arena.InstalledArenaPinnedLocalReadProfile = {
    host_bytes,
    host_limits,
    host_control_bytes: mib,
    journal_wal_bytes: 0L,
    read_bytes,
    read_limits,
    read_budget,
    journal_bytes,
    journal_limits,
    consumer_retained: mib,
    consumer_execution: read_extent,
  }
  open_installed_local_runtime(
    profile,
    {
      root,
      source,
      platform,
      manifest,
      state_parent,
      operator_home,
      profile_selection: options.profile,
      source_profile: options.source_profile,
      capacity_policy: options.capacity_policy,
      request_limits: limits,
      verify_request: options.verify_request,
      evaluation: options.evaluation,
      project: options.project,
      mock_project,
      registered_sdk: options.registered_sdk,
      diagnostic_ceiling: 4096,
    },
    filesystem,
    crypto,
    journal_open,
    configured,
    workerd?,
    grow_in_process_read=true,
    initialize_https~,
    fresh_at~,
    connector_publication~,
  )
}

///|
extern "js" fn clear_connector_publication_key(key : Bytes) -> Unit = "(key) => { key.fill(0) }"

///|
fn retained_connector_publication_refusal(
  refusal : InstalledLocalOpeningRefusal,
) -> InstalledLocalOpeningRefusal {
  let code = match refusal.cause {
    Adoption(SourceChanged | AccountChangedInPlace | ForeignAccount) =>
      "LocalAccountJournalOriginalChanged"
    Adoption(ContentEvidenceKeyUnavailable) => "PrivateEvidenceKeyUnavailable"
    Adoption(PublicationBootstrap(@local_store.InvalidConfiguration)) =>
      "MoonBitHostFailure"
    _ => refusal.code
  }
  { ..refusal, code, }
}

///|
#export_name("clientOpenRetainedConnectorPublication")
pub fn client_open_retained_connector_publication(
  artifact : String,
  directory : String,
  principal : String,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  open_installed_local_packaged_sdk(
    Packaged("", artifact),
    directory,
    "",
    {
      project: None,
      profile: AdoptedInstallation,
      source_profile: None,
      rest_project_directory: None,
      capacity_policy: None,
      verify_request: None,
      evaluation: None,
      registered_sdk: false,
    },
    filesystem,
    crypto,
    journal_open,
    None,
    connector_publication=Some(principal),
  ).map_err(issue => {
    match issue {
      Refused(refusal) =>
        Refused(retained_connector_publication_refusal(refusal))
      CleanupPending(runtime, refusal, cleanup) =>
        CleanupPending(
          runtime,
          retained_connector_publication_refusal(refusal),
          cleanup,
        )
    }
  })
}

///|
fn check_retained_connector_publication_account(
  original : InstalledLocalRuntime,
  account_wire : Bytes,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard original.retained is Some(opening) else {
    return Err(Adoption(CustodyLost))
  }
  opening
  .check_connector_publication_current(account_wire=Some(account_wire))
  .map_err(issue => Adoption(issue))
}

///|
/// Source access restricts an open lease. It never replaces the original
/// operation's own current Account and Run checks.
fn InstalledLocalSdkLease::authorize_access(
  self : Self,
  access : @installed_host.NativeLocalSourceAccess,
) -> Result[Self, (String, InstalledLocalRuntimeIssue)] {
  guard self.connection.is_open() && self.original.journal is Some(journal) else {
    return Err(installed_connection_public_issue(Adoption(Closed)))
  }
  journal
  .authorize_source_access(access)
  .map(_ => self)
  .map_err(issue => installed_connection_public_issue(Adoption(issue)))
}

///|
fn[T] InstalledLocalSdkLease::with_local_work(
  self : Self,
  perform : (Self) -> Result[T, String],
  access~ : @installed_host.NativeLocalSourceAccess = RequireSourceOriginal,
) -> Result[T, String] {
  self.authorize_access(access).map_err(failure => failure.0).bind(perform)
}

///|
fn InstalledLocalSdkLease::start_local_work(
  self : Self,
  perform : async (Self) -> Result[String, (String, InstalledLocalRuntimeIssue)] noraise,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    match self.authorize_access(RequireSourceOriginal) {
      Ok(lease) => perform(lease)
      Err(failure) => Err(failure)
    }
  })
}

///|
#export_name("clientInstalledLocalConnect")
pub fn client_installed_local_connect(
  lease : InstalledLocalSdkLease,
  workspace : String,
  now : Double,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  let original = lease.original
  guard lease.connection.is_open() &&
    original.journal is Some(journal) &&
    original.runtime is Some(runtime) &&
    original.saved_read is None else {
    return Err(installed_connection_public_issue(Adoption(Closed)))
  }
  if journal.prepare_sdk_mock_model_adoption(runtime, original.capacity_policy)
    is Err(issue) {
    return Err(installed_connection_public_issue(Adoption(issue)))
  }
  original
  .with_installed_connect_read(journal, recovery => {
    match journal.delegated_read_scope_in_original_read() {
      Ok(Some(scope)) =>
        return original
          .installed_profile(false, scope, workspace, None)
          .map_err(issue => Adoption(issue))
      Err(issue) => return Err(Adoption(issue))
      Ok(None) => ()
    }
    installed_local_submit_policy(journal, AdoptedLocal, PrepareNewSubmission)
    .map_err(issue => {
      match issue {
        Journal(adoption) => InstalledLocalRuntimeIssue::Adoption(adoption)
        _ => Submission(issue)
      }
    })
    .bind(policy => {
      journal
      .bind_adopted_sdk_runtime_for_submission_in_original_read(
        runtime,
        policy,
        capacity_policy=original.capacity_policy,
      )
      .map_err(issue => Adoption(issue))
      .bind(_ => {
        let (principal, connection) = policy.subjects()
        journal
        .authority_scope_cid_in_original_read(principal, connection)
        .map_err(issue => Adoption(issue))
        .bind(scope => {
          let epoch = match
            journal.issue_epoch_in_original_read(
              principal, connection, scope, now,
            ) {
            Ok(epoch) => epoch
            Err(SourceOriginalUnavailable) =>
              return original
                .installed_profile(false, scope, workspace, None)
                .map_err(issue => Adoption(issue))
            Err(issue) => return Err(Adoption(issue))
          }
          original
          .installed_profile(false, scope, workspace, Some(epoch))
          .map_err(issue => Adoption(issue))
          .bind(profile => {
            match
              journal.require_submitted_run_read_in_original_read(policy, scope) {
              Err(Journal(AuthorizationDenied)) => return Ok(profile)
              Err(issue) => return Err(Adoption(issue))
              Ok(_) => ()
            }
            original
            .recover_installed_checkpoint_reviews_in_original_read(
              journal,
              runtime,
              () => Ok(Some(policy)),
              now,
              recovery,
            )
            .map(_ => profile)
          })
        })
      })
    })
  })
  .map_err(installed_connection_public_issue)
}

///|
fn InstalledLocalRuntime::with_installed_connect_read(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  connect : (Ref[InstalledLocalSavedRead?]) -> Result[
    String,
    InstalledLocalRuntimeIssue,
  ],
) -> Result[String, InstalledLocalRuntimeIssue] {
  self.with_checkpoint_maintenance(recovery => {
    let reply = if self.configured_https_scope is Some(_) {
      self.with_installed_source_control_read(_ => connect(recovery))
    } else {
      journal.with_original_read(_ => connect(recovery))
    }
    reply.map_err(issue => Adoption(issue)).bind(value => value)
  })
}

///|
#export_name("clientAdmitInstalledConfiguredHttpsPeer")
pub fn client_admit_installed_configured_https_peer(
  original : InstalledLocalRuntime,
  mode : String,
  principal : String,
  operation : String,
) -> Result[String?, String] {
  if original.configured_https_scope is Some(_) &&
    original.journal is Some(journal) {
    if journal.accepts_configured_https_peer(mode, principal) ||
      journal.accepts_configured_https_checkpoint_peer(
        mode, principal, operation,
      ) ||
      (
        operation == "resolve" &&
        journal.accepts_configured_https_effect_resolver(mode, principal)
      ) {
      return Ok(None)
    }
    if operation == "resolve" &&
      journal.accepts_configured_https_checkpoint_peer(
        mode, principal, "checkpoint-review",
      ) {
      return Err("CheckpointAnswerDenied")
    }
  }
  if operation == "check" {
    return installed_check_unavailable(original).map(wire => Some(wire))
  }
  Err("ClientConnectionDenied")
}

///|
#export_name("clientInstalledConfiguredHttpsConnect")
pub fn client_installed_configured_https_connect(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account : () -> Bytes?,
  workspace : String,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(journal) &&
    original.configured_https_scope is Some(_) else {
    return Err(Adoption(Closed))
  }
  original.with_installed_connect_read(journal, recovery => {
    if !journal.accepts_configured_https_peer("remote", authenticated_principal) {
      guard current_account() is Some(account) else {
        return Err(Adoption(Journal(AuthorizationDenied)))
      }
      return journal
        .configured_https_checkpoint_scope_in_original_read(
          authenticated_principal, account,
        )
        .bind(scope => original.installed_profile(true, scope, workspace, None))
        .map_err(issue => Adoption(issue))
    }
    match current_account() {
      Some(account) =>
        journal
        .issue_configured_https_epoch_in_original_read(
          authenticated_principal, account, now,
        )
        .bind(pair => {
          original.installed_profile(true, pair.0, workspace, Some(pair.1))
        })
        .map_err(issue => Adoption(issue))
        .bind(profile => {
          guard original.runtime is Some(runtime) else { return Ok(profile) }
          original
          .recover_installed_checkpoint_reviews_in_original_read(
            journal,
            runtime,
            () => {
              match
                journal.admit_configured_https_run_read_in_original_read(
                  authenticated_principal, account,
                ) {
                // The profile can connect without a grant to inspect Runs.
                Err(RunReadDenied) => Ok(None)
                Err(RunReadUnavailable) => Err(Adoption(CustodyLost))
                Err(RunReadScope(issue)) => Err(Adoption(issue))
                Ok(authority) =>
                  journal
                  .bind_configured_https_read_policy_in_original_read(authority)
                  .bind(policy => {
                    journal
                    .bind_adopted_sdk_runtime_in_original_read(
                      runtime,
                      policy,
                      https_authority=Some(authority),
                    )
                    .map(_ => Some(policy))
                  })
                  .map_err(issue => Adoption(issue))
              }
            },
            now,
            recovery,
            configured_subject=Some((authenticated_principal, account)),
          )
          .map(_ => profile)
        })
      None =>
        journal
        .configured_https_discovery_scope_in_original_read(
          authenticated_principal,
        )
        .bind(scope => original.installed_profile(true, scope, workspace, None))
        .map_err(issue => Adoption(issue))
    }
  })
}

///|
fn InstalledLocalRuntime::installed_profile(
  self : Self,
  remote : Bool,
  scope : String,
  workspace : String,
  epoch : @installed_host.NativeClientSubmissionEpoch?,
) -> Result[String, @installed_host.NativeLocalAdoptionIssue] {
  guard self.journal is Some(journal) &&
    journal.journal_durability() is Some(durability) &&
    @client.installed_client_profile(remote, scope, workspace, true, durability)
    is Object(fields) else {
    return Err(Encoding)
  }
  guard @client.installed_local_result_read_limits(
      @client.client_local_resource_policy(),
      retained_bytes=Some(self.request_limits.retained_bytes),
      execution_bytes=Some(self.request_limits.execution_bytes),
    )
    is Some(limits) else {
    return Err(ConfigurationLimit)
  }
  fields["limits"] = limits
  if epoch is Some(epoch) {
    let submission = @json.parse(
      @installed_host.native_client_submission_epoch_wire(epoch),
    ) catch {
      _ => return Err(Encoding)
    }
    fields["submissionEpoch"] = submission
  }
  Ok(Json::object(fields).stringify())
}
