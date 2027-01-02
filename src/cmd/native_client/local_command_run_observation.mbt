///|
// Caller retention within the existing command. Observation owns no Work,
// business domain, Result grant, Reader or replacement installation.
priv struct LocalCommandRunObservationOriginal {
  operation : @local_host.NativeLocalStoreOperation
  mut root_bridge : @local_sqlite.NativeStoreOperationOriginal?
  mut store : @local_store.Store?
  mut failure : @local_store.NativePublicationStoreOpenFailure?
  mut parent : @local_filesystem.Root?
  mut parent_failure : @local_filesystem.NativeRootOpenFailure?
  mut root : @local_filesystem.Root?
  mut root_failure : @local_filesystem.NativeRootOpenFailure?
  mut saved_effect_review : @local_host.NativeLocalSavedEffectReview?
  mut saved_effect_answer : @local_host.NativeLocalSavedEffectAnswer?
  mut selected_namespace : String?
  mut attempted : Bool
  mut private_results_recovered : Bool
  // Retain the exact failed Store receipt with this original across cleanup.
  mut _retained_store_issue : @local_store.NativePublicationStoreIssue?
}

///|
// Construct the routing receiver in outer control before entering the command
// Read. Activation and all original/configuration checks occur before Store IO.
fn LocalCommandPreparationOriginal::prepare_run_observation_operation(
  self : LocalCommandPreparationOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.host is Some(host) &&
    self.pair is Some(pair) &&
    self.journal is Some(capture) &&
    self.runtime is Some(runtime) &&
    self.saved_observation_business_disjoint() &&
    self.run_observation is None &&
    !self.phase_open &&
    !self.journal_read_open &&
    !self.closing &&
    !self.closed else {
    return Err(CommandRunObservationPending)
  }
  let library = match host.borrow_local_host_sqlite(pair) {
    Ok(value) => value
    Err(issue) => return Err(CommandPair(issue))
  }
  let operation = match
    @local_host.prepare_native_local_original_store_operation(
      capture,
      runtime,
      ScopedLibrary(library),
    ) {
    Ok(value) => value
    Err(issue) => return Err(CommandStoreOperation(issue))
  }
  let retained : LocalCommandRunObservationOriginal = {
    operation,
    root_bridge: None,
    store: None,
    failure: None,
    parent: None,
    parent_failure: None,
    root: None,
    root_failure: None,
    saved_effect_review: None,
    saved_effect_answer: None,
    selected_namespace: None,
    attempted: false,
    private_results_recovered: false,
    _retained_store_issue: None,
  }
  self.run_observation = Some(retained)
  Ok(())
}

///|
fn LocalCommandPreparationOriginal::open_run_observation_root(
  self : Self,
  original : LocalCommandRunObservationOriginal,
  managed : String,
  name : String,
  expected_parent : @local_filesystem.NativeFileOwnership?,
) -> @local_filesystem.Root raise ClientStop {
  let parent = match
    @local_filesystem.open_root_in_current_read_context_with_custody(
      managed,
      self.profile.diagnostic_ceiling,
      private_root=true,
    ) {
    Ok(value) => {
      original.parent = Some(value)
      value
    }
    Err(failure) => {
      original.parent_failure = Some(failure)
      stop("LocalRunObservationRootCleanupPending")
    }
  }
  require_adopted_publication_parent(parent, expected_parent)
  match parent.inspect_directory(name) {
    Ok(Some(_)) => ()
    Ok(None) => stop("LocalOriginalStoreUnavailable")
    Err(_) => stop("LocalRunObservationStoreCustodyUnavailable")
  }
  match parent.open_child_with_custody(name) {
    Ok(value) => {
      original.root = Some(value)
      value
    }
    Err(failure) => {
      original.root_failure = Some(failure)
      stop("LocalRunObservationRootCleanupPending")
    }
  }
}

///|
fn LocalCommandPreparationOriginal::open_run_observation_store(
  self : LocalCommandPreparationOriginal,
  _library : @local_sqlite.Library,
  managed : String,
  run : LocalRunInstallation,
) -> @local_store.Store raise ClientStop {
  guard self.run_observation is Some(original) &&
    self.saved_observation_business_disjoint() &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed else {
    stop("LocalRunObservationOriginalUnavailable")
  }
  if original.store is Some(store) {
    guard original.selected_namespace == Some(run.namespace_id) &&
      original.root_bridge is Some(bridge) &&
      store.matches_original_operation(bridge) else {
      stop("LocalRunObservationForeignStore")
    }
    return store
  }
  if original.attempted {
    stop("LocalRunObservationStoreUnavailable")
  }
  let expected_parent = self.canonical_publication_parent(run.store_name)
  // A failed first acquisition never becomes a second open or initializer.
  original.attempted = true
  original.selected_namespace = Some(run.namespace_id)
  command_preparation_result(
    original.operation.activate().map_err(issue => CommandStoreOperation(issue)),
  )
  let bridge = original.operation
    .sqlite_original()
    .unwrap_or_else(() => stop("LocalRunObservationOriginalUnavailable"))
  original.root_bridge = Some(bridge)
  let combined = command_preparation_result(
    original.operation
    .combined_journal_original()
    .map_err(issue => CommandStoreOperation(issue)),
  )
  let root = self.open_run_observation_root(
    original,
    managed,
    run.store_name,
    expected_parent,
  )
  self.open_run_observation_store_from_root(
    original, bridge, combined, managed, run, root,
  )
}

///|
fn LocalCommandPreparationOriginal::open_run_observation_store_from_root(
  self : Self,
  original : LocalCommandRunObservationOriginal,
  bridge : @local_sqlite.NativeStoreOperationOriginal,
  combined : (
    @local_sqlite.Database,
    @local_filesystem.Root,
    @local_filesystem.NativeFileOwnership,
    @run_host.ClientPublicationClockConfirmation,
  ),
  managed : String,
  run : LocalRunInstallation,
  root : @local_filesystem.Root,
) -> @local_store.Store raise ClientStop {
  let expected_parent = self.canonical_publication_parent(run.store_name)
  let expected_managed = self.expected_publication_root()
  let ownership = root
    .private_ownership()
    .unwrap_or_else(() => stop("LocalRunObservationStoreCustodyUnavailable"))
  let path = managed + "/" + run.store_name
  guard expected_parent is Some(_) &&
    expected_managed.path == path &&
    expected_managed.device == ownership.device &&
    expected_managed.inode == ownership.inode else {
    stop("LocalPublicationOriginalLocationChanged")
  }
  match
    @local_store.open_original_local_store_with_custody(
      @local_store.CombinedJournal(combined),
      Some(bridge),
      path,
      run.store_authority_cid,
      run.store_capacity_bytes,
      run.store_objects,
      run.store_record_bytes,
      existing=true,
      diagnostic_ceiling=Some(self.profile.diagnostic_ceiling),
      root_ownership=Some(ownership),
      entrance=self.publication_entrance,
    ) {
    Ok(store) => {
      original.store = Some(store)
      store
    }
    Err(CleanupRequired(failure)) => {
      original.failure = Some(failure)
      original._retained_store_issue = Some(failure.issue())
      stop("LocalRunObservationStoreCleanupPending")
    }
    Err(RefusedBeforeAcquisition(issue)) => {
      original._retained_store_issue = Some(issue)
      stop("LocalRunObservationStoreUnavailable")
    }
  }
}

///|
// Run only after the borrowed command Read returns. The same Store mirror is
// reconciled before lower-level scope recovery, child close or Root retirement.
#derive(Eq)
priv enum LocalCommandObservationClose {
  CloseObservation
  RequireFirstObservationClose
  ReturnObservationForContinuation
}

///|
fn LocalCommandPreparationOriginal::close_run_observation(
  self : LocalCommandPreparationOriginal,
  mode~ : LocalCommandObservationClose = CloseObservation,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.run_observation is Some(original) else { return Ok(()) }
  // A Journal-only selection can return its Read before a writer is needed.
  // An attempted acquisition still has to return its actual children.
  if mode == ReturnObservationForContinuation &&
    original.attempted &&
    original.store is None {
    return Err(CommandRunObservationPending)
  }
  if self.journal_read_open || self.phase_open {
    return Err(CommandRunObservationPending)
  }
  if original.saved_effect_answer is Some(answer) {
    guard self.journal is Some(capture) else {
      return Err(CommandRunObservationPending)
    }
    if answer.return_effect_children(
        capture,
        original.store,
        Some(original.operation),
      )
      is Err(issue) {
      return Err(local_saved_effect_answer_issue(issue))
    }
  }
  if original.saved_effect_review is Some(review) {
    // Read aliases do not own deletion of the historical encrypted evidence.
    review.retire_read_aliases()
    original.saved_effect_review = None
  }
  if original.store is Some(store) {
    match store.reconcile_original_return() {
      Err(issue) => return Err(CommandRunObservationStore(issue))
      Ok(_) => ()
    }
  }
  match original.operation.pending_scope() {
    Err(issue) => return Err(CommandStoreOperation(issue))
    Ok(true) =>
      match original.operation.retry_scope_cleanup() {
        Err(issue) => return Err(CommandStoreOperation(issue))
        Ok(_) => ()
      }
    Ok(false) => ()
  }
  if original.saved_effect_answer is Some(answer) {
    // The terminal write needs the original Read and Store after the children
    // return. Retire the enclosing owner only during command cleanup.
    if self.registered_effect_stop is Some(_) && !self.http_sources.returned() {
      guard self.journal is Some(capture) else {
        return Err(CommandRunObservationPending)
      }
      self.cleanup_stage = "registered-effect-transport"
      match
        capture.with_original_read(_ => self.http_sources.return_children()) {
        Err(issue) => return Err(CommandAdoption(issue))
        Ok(false) => return Err(CommandRemoteHttpCleanup)
        Ok(true) => ()
      }
    }
    self.cleanup_stage = "registered-effect-stop"
    if answer.retain_effect_stop_before_store_return(Some(original.operation))
      is Err(issue) {
      return Err(CommandAdoption(issue))
    }
  }
  if original.failure is Some(failure) {
    match failure.retry_cleanup() {
      Err(issue) => return Err(CommandRunObservationStore(issue))
      Ok(_) => original.failure = None
    }
  }
  if original.store is Some(store) {
    match
      store.close(
        recover_private_results=!original.private_results_recovered,
        return_writer_to=if mode == ReturnObservationForContinuation {
          self.publication_entrance
        } else {
          None
        },
      ) {
      Err(issue) => return Err(CommandRunObservationStore(issue))
      Ok(first) => {
        original.store = None
        if mode != CloseObservation && !first {
          return Err(CommandRunObservationPending)
        }
      }
    }
  }
  if original.parent is Some(_) ||
    original.parent_failure is Some(_) ||
    original.root is Some(_) ||
    original.root_failure is Some(_) {
    guard original.root_bridge is Some(bridge) else {
      return Err(CommandRunObservationPending)
    }
    match bridge.enter_cleanup_work() {
      Err(issue) =>
        return Err(CommandStoreOperation(StoreOperationSqlite(issue)))
      Ok(_) => ()
    }
    let closed = original.close_root_descriptors()
    let returned = bridge.leave_store()
    match (closed, returned) {
      (Err(issue), _) => return Err(issue)
      (Ok(_), Err(issue)) =>
        return Err(CommandStoreOperation(StoreOperationSqlite(issue)))
      (Ok(_), Ok(_)) => {
        original.root_failure = None
        original.root = None
        original.parent_failure = None
        original.parent = None
      }
    }
  }
  if original.saved_effect_answer is Some(answer) {
    if answer.close_after_store() is Err(issue) {
      return Err(local_saved_effect_answer_issue(issue))
    }
    original.saved_effect_answer = None
  }
  original.root_bridge = None
  let closed = if mode == ReturnObservationForContinuation ||
    self.registered_effect_stop is Some(_) {
    original.operation.return_captured_observation_store()
  } else {
    original.operation.close_captured_journal_database()
  }
  match closed {
    Err(issue) => Err(CommandStoreOperation(issue))
    Ok(_) => {
      self.run_observation = None
      Ok(())
    }
  }
}

///|
fn LocalCommandRunObservationOriginal::close_root_descriptors(
  self : LocalCommandRunObservationOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.root_failure is Some(failure) {
    match failure.retry_cleanup() {
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
      Ok(_) => ()
    }
  }
  if self.root is Some(root) {
    match root.close() {
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
      Ok(_) => ()
    }
  }
  if self.parent_failure is Some(failure) {
    match failure.retry_cleanup() {
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
      Ok(_) => ()
    }
  }
  if self.parent is Some(parent) {
    match parent.close() {
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
// Admit the same adopted Runtime to the current RunRead before any Store open.
fn LocalCommandPreparationOriginal::bind_run_observation_runtime(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
) -> String raise ClientStop {
  let settings = configuration.settings
  guard self.journal is Some(actual_capture) &&
    physical_equal(actual_capture, capture) &&
    capture.original_host() is Some(actual_host) &&
    physical_equal(actual_host, host) &&
    self.runtime is Some(actual_runtime) &&
    physical_equal(actual_runtime, runtime.physical) &&
    self.run_observation is Some(_) &&
    self.saved_observation_business_disjoint() &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed &&
    self.primary is None else {
    stop("LocalRunObservationOriginalUnavailable")
  }
  // execute_adopted_command joined these same immutable configuration bytes
  // to this capture before dispatch. Observing the saved Run does not need
  // another JSON decode or Program Environment admission.
  let environment_name = configuration.environment_name
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
  if configuration.adopted_sdk() is Some(adopted) {
    // The same command Read already bound the packaged Runtime to the
    // admitted SDK compute and policy originals. Recheck that original
    // instead of requesting an operator-specific runtime.json file.
    guard adopted.policy.subjects() == (settings.principal, settings.connection) else {
      stop("LocalRunObservationOriginalUnavailable")
    }
    local_host_result(capture.check_current_in_original_read()) |> ignore
  } else {
    local_host_result(
      capture.bind_packaged_runtime_in_original_read(
        runtime.physical,
        settings.principal,
        settings.connection,
        environment_name,
        run_file,
        "runtime.json",
      ),
    )
    |> ignore
  }
  run_file
}

///|
// The original selected namespace and operation join the same installed Store.
fn LocalCommandPreparationOriginal::open_selected_run_observation_store(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  run_file : String,
  namespace_id : String,
) -> (@local_store.Store, @local_host.NativeLocalStoreOperation) raise ClientStop {
  let run = configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  if run.namespace_id != namespace_id {
    stop("LocalOriginalRunReferenceMismatch")
  }
  self.open_admitted_run_observation_store(capture, run)
}

///|
fn LocalCommandPreparationOriginal::open_admitted_run_observation_store(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  run : LocalRunInstallation,
) -> (@local_store.Store, @local_host.NativeLocalStoreOperation) raise ClientStop {
  guard self.run_observation is Some(observation) else {
    stop("LocalRunObservationOriginalUnavailable")
  }
  let managed = local_host_result(capture.managed_root_path_in_original_read()).unwrap_or_else(() => {
      stop("LocalManagedRootRequired")
    },
  )
  local_host_result(capture.check_current_in_original_read()) |> ignore
  guard self.host is Some(physical) && self.pair is Some(pair) else {
    stop("LocalRunObservationOriginalUnavailable")
  }
  let library = physical
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalRunObservationOriginalUnavailable"))
  (
    self.open_run_observation_store(library, managed, run),
    observation.operation,
  )
}

///|
fn LocalCommandPreparationOriginal::read_model_terminal_observation_state(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  authority : @local_host.NativeLocalPolicyAuthority,
  original : @local_host.NativeClientOriginalRunSelection,
  namespace_id : String,
) -> @local_host.NativeClientSavedRunState raise ClientStop {
  let run_file = self.bind_run_observation_runtime(
    host, capture, configuration, runtime,
  )
  let (store, operation) = self.open_selected_run_observation_store(
    capture, configuration, run_file, namespace_id,
  )
  match
    local_host_result(
      capture.restore_status_original_in_original_read(
        authority,
        original,
        @env.now().to_double(),
        model_store=Some((store, namespace_id, operation)),
      ),
    ) {
    Ok(value) => value
    Err(issue) => stop(local_saved_state_issue(issue))
  }
}

///|
// A saved continuation can select the existing physical execution facility,
// while this same command retains its distinct original observation Store.
// Never admit fresh Request/Compute state or a second business Store here.
fn LocalCommandPreparationOriginal::saved_observation_business_disjoint(
  self : Self,
) -> Bool {
  match self.business {
    None => true
    Some(business) =>
      (
        business.profile.kind == SavedEffectApply ||
        (
          business.profile.kind == SourceFreeCompute &&
          business.selected_profile is None &&
          business.domain is None &&
          business.execution is None &&
          business.operation is None &&
          business.request_intent is None &&
          business.request_body is None
        )
      ) &&
      business.request_input is None &&
      business.request_initial is None &&
      business.request_parent is None &&
      business.request_run is None &&
      business.effect_model is None &&
      business.values_work is None &&
      business.model_work.is_empty() &&
      business.store is None &&
      business.store_failure is None &&
      !business.active
  }
}
