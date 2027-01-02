///|
// Called once all physical children have acknowledged return.
fn retire_managed_relation_file_reads(
  reads : Array[@local.ClientInstalledSourceRead],
) -> Bool {
  for index = reads.length() - 1; index >= 0; index = index - 1 {
    if !(@local.retire_installed_source_read(reads[index]) is Ok(_)) {
      return false
    }
  }
  true
}

///|
fn retire_managed_relation_file_ports(
  access : NativeLocalRelationOriginalAccess,
  prepared : @host.PreparedClientProgram,
) -> Bool {
  match access.source {
    ManagedRelationFiles(managed, _, _) =>
      @local.retire_installed_query_capture_ports(
        managed,
        prepared,
        access.base.request,
      )
    ManagedWholeRelationFiles(managed, _, _) =>
      @local.retire_installed_whole_source_ports(
        managed,
        prepared,
        access.base.request,
      )
    _ => false
  }
}

///|
// Each child owns an independent release. Return them in reverse acquisition
// order and keep each child whose release still needs acknowledgement.
fn close_managed_file_children(held : Array[() -> Bool]) -> Bool {
  for index = held.length() - 1; index >= 0; index = index - 1 {
    if held[index]() {
      ignore(held.remove(index))
    }
  }
  held.is_empty()
}

///|
priv struct NativeLocalFileComputeBinding {
  compute : NativeLocalFileCompute
  mut installed : @native_engine.InstalledNativeComputeRun?
}

///|
/// Return this run's installed engine before stopping its common task scope.
fn NativeLocalFileComputeBinding::close(self : Self) -> Bool {
  if self.installed is Some(engine) {
    if !engine.close() {
      return false
    }
    self.installed = None
  }
  true
}

///|
/// Execute the complete original finite Query prefix with one Work/claim and
/// one Common DAG. Each actual pending physical child remains cleanup-owned.
pub async fn NativeLocalHostConnection::open_original_managed_relation_files_source_work(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  entry : NativeClientRelationFileWorkEntry,
  occurrence : String,
  quantum : Int32,
  max_rounds : Int32,
  current_time : () -> String,
  scheduled_content~ : (
    NativeLocalScheduledContent,
    (NativeLocalValuesPublicationStage) -> Unit,
  )?,
  decision_store~ : @publication_store.Store,
  keyed_publisher~ : NativeLocalPublisherBinding? = None,
  project_file_site~ : NativeLocalSiteInventory? = None,
  scheduled_model~ : @local.LocalScheduledModelDriver? = None,
  model_reads~ : NativeLocalModelReadOwnership? = None,
  model_results~ : NativeWholeModelResults? = None,
  yield_turn~ : async () -> Bool noraise = () => true,
  resumed~ : (NativeRecoveredWholeModelFiles, String)? = None,
  select_placed~ : NativeLocalFileTaskPlacement? = None,
  compute_engine~ : NativeLocalFileCompute? = None,
) -> Result[NativeClientRelationFileWork, NativeClientRelationFileWorkFailure] noraise {
  guard entry.access is Some(access) &&
    entry.payload is Some((prepared, compiled, definition)) else {
    return entry.unavailable
  }
  let (managed, count) = match access.source {
    ManagedRelationFiles(owner, inputs, _) => (owner, inputs.length())
    ManagedWholeRelationFiles(owner, inputs, _) => (owner, inputs.length())
    _ => return entry.unavailable
  }
  let ledger = match entry.take_entered_ledger(self, operation) {
    None => return entry.unavailable
    Some(value) => value
  }
  guard operation.receiver.domain is StoreBusinessDomain(_) else {
    return entry.unavailable
  }
  let diagnostic_usage = @resources.ledger_usage(ledger)
  native_file_capacity_observation(
    ledger,
    0,
    diagnostic_usage.live_reservations,
    0L,
    0L,
    0L,
    diagnostic_usage.reserved_execution_bytes,
  )
  defer native_file_capacity_observation(ledger, 1, 0, 0L, 0L, 0L, 0L)
  let reads : Array[@local.ClientInstalledSourceRead] = []
  let restored : FixedArray[@local.ClientAccountedSourceCapture?]? = resumed.map(_ => {
      FixedArray::make(count, None)
    },
  )
  let borrowed_reads : FixedArray[@resident.ResidentOpenedSourceInput?]? = match
    access.source {
    ManagedRelationFiles(_, inputs, _) if inputs.any(input => {
        input.input is BorrowInput(_)
      }) => Some(FixedArray::make(count, None))
    _ => None
  }
  let registered : NativeLocalFileComputeBinding? = compute_engine.map(compute => {
    compute,
    installed: None,
  })
  let physical_children : Array[() -> Bool] = []
  let retain_physical_child = close => physical_children.push(close)
  let close_physical_children = () => {
    registered.map_or(true, NativeLocalFileComputeBinding::close) &&
    close_managed_file_children(physical_children)
  }
  let close_sources = () => {
    if !close_physical_children() {
      return false
    }
    retire_managed_relation_file_reads(reads) &&
    restored.map(close_recovered_whole_file_captures).unwrap_or(true)
  }
  let cleanup = () => {
    close_physical_children() &&
    retire_managed_relation_file_ports(access, prepared) &&
    close_sources()
  }
  let refuse = issue => {
    Err(
      relation_file_work_failure(
        issue,
        access=Some(access.base),
        entry=Some(entry),
        cleanup=Some(cleanup),
      ),
    )
  }
  let request = access.base.request
  let keyed_plan = access.source.managed_keyed_source()
  let keyed = match keyed_plan {
    None => None
    Some(plan) => {
      guard keyed_publisher is Some(publisher) else {
        return refuse(FileWorkSourceBinding)
      }
      Some((plan, publisher))
    }
  }
  // The callback drives only an admitted Model. The retained File Plan's
  // exact compilation, not the presence of a callback, authorizes this route.
  let model_graphs = match (scheduled_model, model_reads, model_results) {
    (None, None, None) if !@host.client_compiled_run_has_infers(compiled) =>
      None
    (Some(_), Some(_), Some(_)) => {
      guard @local.installed_managed_run_compilation_original(managed, prepared)
        is Some(@host.Tasks(compilation)) &&
        @host.client_compiled_run_matches_tasks(compiled, prepared, compilation) &&
        !compilation.infers.is_empty() else {
        return refuse(FileWorkSourceBinding)
      }
      Some(compilation.infers)
    }
    _ => return refuse(FileWorkSourceBinding)
  }
  let graph = @host.prepared_client_graph(prepared)
  let result_count = @strategy.graph_result_count(graph)
  if quantum <= 0 ||
    max_rounds <= 0 ||
    !entry.arena.matches_business_scope(false) ||
    !managed_relation_file_originals_match(access.source, prepared, request) ||
    result_count <= 0 ||
    @strategy.graph_program_has_effects(graph) {
    return refuse(Configuration)
  }
  if !access.current() {
    return refuse(
      OriginalOperation(access.base.primary.unwrap_or(AuthorizationDenied)),
    )
  }
  if !relation_file_prepared_binding_current(
      self.journal,
      request,
      prepared,
      compiled,
      definition,
    ) {
    return refuse(OriginalRunNotCurrent)
  }
  match
    self.journal.validate_prepared_run_binding(
      request, prepared, compiled, definition,
    ) {
    Err(issue) => return refuse(Journal(issue))
    Ok(_) => ()
  }
  let store = decision_store
  guard store.uses_combined_publication() &&
    operation.sqlite_original() is Ok(store_original) &&
    store.matches_original_operation(store_original) else {
    return refuse(Configuration)
  }
  if resumed is None {
    match access.lookup() {
      Ok(Retained(record)) if @publication.publication_contract_identity(
          record.definition,
        ) ==
        @publication.publication_contract_identity(definition) &&
        !record.physical_start_claimed &&
        !record.cancellation_requested() &&
        record.checkpoint is None => ()
      Ok(_) => return refuse(NeedsOriginalReconciliation)
      Err(issue) => return refuse(OriginalOperation(issue))
    }
  } else {
    guard model_graphs is Some(_) &&
      resumed is Some((recovery, _)) &&
      recovery.snapshots.length() == count else {
      return refuse(FileWorkSourceBinding)
    }
  }
  guard @local.installed_managed_file_work_graph(
      managed, prepared, request, compiled, definition,
    )
    is Some(source_graph) &&
    source_graph.bound_source_decisions() is Ok(source_decisions) else {
    return refuse(Configuration)
  }
  let start = match resumed {
    None =>
      match access.claim(definition, source_decisions) {
        Err(issue) => return refuse(OriginalOperation(issue))
        Ok(value) => FirstValuesStart(value)
      }
    Some((recovery, namespace_id)) =>
      match
        access.base.admit_resumed_model_values_start(
          recovery.owner,
          store,
          namespace_id,
          current_time,
          source=access.source,
          project_selection=recovery.listings.project.map(project => {
            project.selection
          }),
        ) {
        Err(issue) => return refuse(OriginalOperation(issue))
        Ok(value) => ResumedModelValuesStart(value)
      }
  }
  start
  .journal()
  .observe_managed_work_cleanup(managed, start.request(), definition)
  let returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ] = []
  let whole_file = (input : NativeRelationFileWholeSource) => {
    input.authority is Some(authority) &&
    (
      authority.file_locator is Some(_) ||
      (
        project_file_site is Some(original) &&
        input.read is Some(read) &&
        original.candidates.any(candidate => {
          candidate.1 is Some(port) && physical_equal(read, port.read)
        })
      )
    )
  }
  let local_file = keyed_plan is None &&
    (match access.source {
      ManagedRelationFiles(_, inputs, _) =>
        inputs.all(input => {
          if input.input is SupplyRows(source) {
            return whole_file(source)
          }
          input.input is ReadRows({ authority, site, .. }) &&
          (
            authority.file_locator is Some(_) ||
            (
              project_file_site is Some(original) &&
              original.candidates.any(candidate => {
                site is Some(reader) &&
                candidate.1 is Some(port) &&
                physical_equal(reader, port)
              })
            )
          )
        })
      ManagedWholeRelationFiles(_, inputs, _) => inputs.all(whole_file)
      _ => false
    })
  let failed_start = (
    issue : NativeClientSourceWorkIssue,
    observed : NativeSourceWorkExit?,
    placed : Bool,
  ) => {
    let exit = match (issue, observed) {
      (
        _,
        Some(ReturnedSourceFailure(ExternalOutcomeUnconfirmed, _, _) as unknown),
      ) => unknown
      (OriginalOperation(Start(NeedsOriginalReconciliation)), _) =>
        ObserveSourceCancellation
      (OriginalOperation(Start(Journal(cause))), _) if local_file => {
        guard cause is Physical(Busy | Collision) else { return None }
        ObserveSourceCancellation
      }
      (_, Some(exit)) => exit
      (_, None) if operation.receiver.source_control
        is Some({ stop_requested: true, .. }) => ObserveSourceCancellation
      _ => return None
    }
    // Recovered Work must still prove its current claim and settled/unsent
    // census in the original Write. Unknown and cancel have their own proof.
    guard start is FirstValuesStart(_) ||
      exit is ReturnedSourceFailure(ConfirmedWorkFailure, _, _) else {
      return None
    }
    Some(NativeLocalFailedSourceWork::{
      start,
      managed,
      exit,
      placed,
      returned_source_credentials,
    })
  }
  let refuse_after_start = (issue, observed) => {
    Err(
      relation_file_work_failure(
        issue,
        access=Some(access.base),
        entry=Some(entry),
        cleanup=Some(cleanup),
        failed_acquisition=failed_start(issue, observed, false),
      ),
    )
  }
  let current = (observe_fresh_run : Bool) => {
    access.base.require_work_current(
      start,
      source=access.source,
      observe_fresh_run~,
    )
  }
  let started = match resumed {
    None => current_time()
    Some((recovery, _)) =>
      recovery.snapshots
      .iter()
      .find_first(value => value is Some(_))
      .bind(value => value)
      .map_or_else(current_time, snapshot => snapshot.wires().2)
  }
  if current(false) is Err(issue) {
    return refuse_after_start(OriginalOperation(issue), None)
  }
  let capture_finished = fn() -> Result[
    (@resources.LedgerUsage, String),
    NativeClientSourceWorkIssue,
  ] {
    let usage = @resources.ledger_usage(ledger)
    native_file_capacity_observation(
      ledger,
      2,
      0,
      0L,
      0L,
      0L,
      usage.reserved_execution_bytes,
    )
    let completed = current_time()
    current(true)
    .map(_ => (usage, completed))
    .map_err(issue => OriginalOperation(issue))
  }
  let mut acquisition_failure : (
    NativeClientSourceWorkIssue,
    NativeLocalSourceReadFailure?,
  )? = None
  let retain_source_credential = grant => {
    returned_source_credentials.push(grant)
  }
  let acquire_task = async fn(
    slot : @local.ClientInstalledPendingSourceSlot,
    original : @local.ClientInstalledManagedRun,
    ledger : @resources.Ledger,
  ) noraise {
    let requested = (source, current) => {
      let scope = access.source_read_scope(
        retain_source_credential,
        whole=Some((reads, yield_turn)),
      )
      let http = scope.values_http_access(start, current)
      NativeLocalSiteReadRequest::{
        source,
        occurrence: QuerySourceRead(prepared, slot),
        identity: request,
        definition,
        owner: original,
        ledger,
        live: http.live,
        current: http.current,
        read_scope: scope,
      }
    }
    guard access.require_execution_current(start) is Ok(_) else {
      return Err(@local.Fenced)
    }
    let current = () => access.require_execution_current(start) is Ok(_)
    let index = slot.occurrence
    guard source_decisions.direct_entry(index) is Ok((ordinal, decision)) &&
      decision.occurrence_address() ==
      @strategy_view.DirectInput(
        stage=slot.subject.stage,
        input=slot.subject.input,
      ) else {
      return Err(@local.Fenced)
    }
    let entry : Ref[NativeBoundSourceStart?] = Ref(None)
    let enter = () => {
      match access.enter_source_acquisition(start, source_decisions, ordinal) {
        Ok(acknowledged) => {
          entry.val = Some(acknowledged)
          true
        }
        Err(issue) => {
          acquisition_failure = Some((OriginalOperation(issue), None))
          false
        }
      }
    }
    let observed = match access.source {
      ManagedRelationFiles(_, inputs, _) =>
        match inputs[index].input {
          ReadRows(row) => {
            guard row.site is Some(site) && enter() else {
              return Err(@local.Fenced)
            }
            (site.read)(requested(row.source_ref, current))
          }
          SupplyRows(input) => {
            guard input.read is Some(read) && enter() else {
              return Err(@local.Fenced)
            }
            read(requested(input.source_ref, current))
          }
          RestoredQuery(_) => return Err(@local.Fenced)
          BorrowInput(input) => {
            guard borrowed_reads is Some(received) && received[index] is None else {
              return Err(@local.Fenced)
            }
            let read = input.original.acquisition(
              ledger,
              occurrence + "-catalog-" + index.to_string(),
              current,
              authorize_start=enter,
            )
            match (input.acquire)(read) {
              Err((issue, close)) => {
                retain_physical_child(close)
                if acquisition_failure is None {
                  acquisition_failure = Some((Work(issue), None))
                }
                return Err(@local.Fenced)
              }
              Ok(opened) => {
                retain_physical_child(() => {
                  opened.release_borrowed_capture(ledger)
                })
                guard opened.original_capture(ledger)
                  is Ok((task, capture, holding)) &&
                  entry.val is Some(acknowledged) &&
                  task == slot.task else {
                  acquisition_failure = Some((FileWorkSourceBinding, None))
                  return Err(@local.Fenced)
                }
                received[index] = Some(opened)
                return Ok(
                  (
                    @local.BorrowedInput(
                      input.original.requirement(),
                      capture,
                      holding,
                    ),
                    acknowledged,
                  ),
                )
              }
            }
          }
        }
      ManagedWholeRelationFiles(_, inputs, _) => {
        let input = inputs[index]
        guard input.read is Some(read) && enter() else {
          return Err(@local.Fenced)
        }
        read(requested(input.source_ref, current))
      }
      _ => return Err(@local.Fenced)
    }
    retain_physical_child(observed.close)
    guard observed.capture is Some(capture) && entry.val is Some(acknowledged) else {
      acquisition_failure = Some(
        (site_read_work_issue(observed.failure), observed.failure),
      )
      return Err(@local.Fenced)
    }
    Ok((@local.OriginalRows(capture), acknowledged))
  }
  let mut received_count = 0
  let mut last_receipt = None
  if resumed is Some((recovery, _)) && restored is Some(original) {
    let binding = @publication.publication_contract_identity(definition)
    // The restored row borrows this Work only. Each receiving Task still
    // enters the ordinary currentness and Source-receipt boundary.
    let capture_current = () => access.base.primary is None
    for index, entry in recovery.snapshots {
      guard entry is Some(snapshot) else { continue }
      match
        snapshot.restore(
          binding + "/" + index.to_string(),
          ledger,
          capture_current,
          request,
          recovery.listings,
        ) {
        Err(issue) => {
          let cause = RestoredSourceCapture(issue)
          match restored_capture_refusal(issue) {
            Some(refusal) =>
              return refuse_after_start(
                cause,
                Some(
                  ReturnedSourceFailure(
                    ConfirmedWorkFailure,
                    Some(refusal),
                    None,
                  ),
                ),
              )
            None => return refuse(cause)
          }
        }
        Ok(capture) => {
          original[index] = Some(capture)
          received_count += 1
          let completed = snapshot.wires().3
          if last_receipt.map_or(true, latest => completed >= latest) {
            last_receipt = Some(completed)
          }
        }
      }
    }
  }
  guard @local.installed_managed_capture_publication_geometry_original(
      managed, prepared, request,
    )
    is Some((_, rows, entries, evidence_entries)) else {
    return refuse(Configuration)
  }
  let plan = ManagedSourceFileExecution(rows, entries, evidence_entries)
  let bind_compute : @local.ClientInstalledCaptureComputeBinding? = registered.map(selected => {
      (plan, run) => {
        let compute = selected.compute
        match compute.settings.bind_run(compute.physical, plan, run) {
          Ok(engine) => {
            selected.installed = Some(engine)
            Ok(engine.configured())
          }
          Err(primary) => Err(@native_engine.Strategy(primary))
        }
      }
    },
  )
  let (setup, run, _) = @local.open_installed_managed_pending_capture_host(
    managed,
    prepared,
    request,
    keyed=keyed.map(value => value.0.acquisition),
    bind_compute~,
  ) catch {
    issue => return refuse(InstalledCapture(issue))
  }
  let capture_at = fn(
    index : Int32,
  ) -> Result[NativeRelationSourceCapture, NativeClientSourceWorkIssue] {
    guard index >= 0 && index < count else { return Err(FileWorkSourceBinding) }
    if restored is Some(original) &&
      original[index] is Some(capture) &&
      resumed is Some((recovery, _)) &&
      recovery.snapshots[index] is Some(snapshot) {
      return Ok(RestoredCapture(capture, snapshot))
    }
    if borrowed_reads is Some(received) && received[index] is Some(capture) {
      return Ok(BorrowedCapture(capture))
    }
    guard @local.installed_pending_source_capture_original(managed, index)
      is Some(capture) else {
      return Err(RelationFile(@row_file.Unavailable))
    }
    Ok(RowCapture(capture))
  }
  let owner : NativeClientRelationFileWork = {
    access,
    start,
    prepared,
    compiled,
    definition,
    source: {
      count: () => received_count,
      capture: capture_at,
      close: close_sources,
    },
    run: Some(run),
    source_usage: @resources.ledger_usage(ledger),
    execution: None,
    compute: registered.bind(selected => selected.installed),
    placed_producer_closers: None,
    physical_children_closed: false,
    returned_source_credentials,
    plan,
    entry,
    output_bridges: None,
    source_started_at: started,
    capture_times: last_receipt.map(completed => (started, completed)),
    source_receipts: Map([]),
    whole_evidence: None,
    model_content: scheduled_content.map(value => value.0),
    keyed_lookup: None,
    publication_original: None,
    publication: None,
    identity_scan: None,
    publication_basis: None,
    publication_growing: false,
    publication_identity_issue: None,
    stopping: false,
    placed_execution: false,
  }
  if restored is Some(original) {
    for index in 0..<count {
      guard original[index] is Some(capture) else { continue }
      if !(source_decisions.direct_entry(index) is Ok((ordinal, _)) &&
        @local.install_restored_pending_source_capture(
          managed, run, index, ordinal, capture,
        )
        is Ok(_)) {
        return Err(
          relation_file_work_failure(
            FileWorkSourceBinding,
            access=Some(access.base),
            entry=Some(entry),
            cleanup=Some(() => owner.close_children()),
          ),
        )
      }
    }
  }
  if !access.base.install_execution_decision_recorder(
      run,
      definition,
      source=access.source,
      resumption=match start {
        ResumedModelValuesStart(original) => Some(original)
        FirstValuesStart(_) | ResumedTargetReadValuesStart(_) => None
      },
    ) {
    return Err(
      relation_file_work_failure(
        Configuration,
        access=Some(access.base),
        entry=Some(entry),
        cleanup=Some(() => owner.close_children()),
      ),
    )
  }
  // The Work already owns the original captures and DAG. All failures in
  // this pre-compute handoff retire that same Work in its actual scope.
  let model_failure_holder = Ref(None)
  let mut retire_producer = None
  let mut stage_model_dependencies = None
  if model_graphs is Some(graphs) &&
    model_reads is Some(reads) &&
    model_results is Some(configuration) {
    let units = @checked.unit_count(@strategy.graph_program(graph))
    guard reads.bind_file_work(owner) &&
      units > 0 &&
      units <= entries &&
      native_model_predecessor_units(graph, graphs) is Some(dependencies) else {
      return Err(
        relation_file_work_failure(
          FileWorkSourceBinding,
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(() => owner.close_children()),
        ),
      )
    }
    let imports = dependencies.count
    let mut needs_dependencies = false
    for index in 0..<graphs.length() {
      if (configuration.requires_dependencies)(index) {
        needs_dependencies = true
        break
      }
    }
    if imports > 0L || needs_dependencies {
      guard owner.whole_model_producer_funding(managed, model_failure_holder)
        is Some(funding) else {
        return Err(
          relation_file_work_failure(
            model_failure_holder.val.unwrap_or(FileWorkControlQuote),
            access=Some(access.base),
            entry=Some(entry),
            cleanup=Some(() => owner.close_children()),
          ),
        )
      }
      let original = match
        NativeWholeModelResultStage::new(
          managed,
          graphs[:],
          Some(owner),
          count,
          configuration,
          dependencies,
          entries,
          funding,
        ) {
        Ok(value) => value
        Err(issue) =>
          return Err(
            relation_file_work_failure(
              issue,
              access=Some(access.base),
              entry=Some(entry),
              cleanup=Some(() => owner.close_children()),
            ),
          )
      }
      stage_model_dependencies = Some((task, selection) => {
        original
        .stage_model_result_dependencies(task, selection, quantum, max_rounds)
        .map_err(issue => {
          if model_failure_holder.val is None {
            model_failure_holder.val = Some(issue)
          }
          @local.Fenced
        })
      })
      retire_producer = Some(() => {
        retire_native_whole_model_producers(original.producers)
      })
    }
  }
  let bind_model_receipts = (task, _) => {
    if model_reads is Some(reads) && model_results is Some(configuration) {
      let index = match reads.model_index_for_task(task) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if index is Some(index) {
        guard configuration.works.get(index) is Some(work) else {
          return Err(@local.Fenced)
        }
        match
          owner.bind_file_model_source_receipts(
            managed, reads, work, index, result_count,
          ) {
          Ok(_) => ()
          Err(issue) => {
            acquisition_failure = Some((issue, None))
            return Err(@local.Fenced)
          }
        }
      }
    }
    Ok(())
  }
  let snapshots = native_local_carrier_snapshot_ports(
    Some(store),
    definition,
    @builtin.configured_local_module(@builtin.configured_host_modules(setup)),
    @host.prepared_client_has_graph_task_output(prepared),
    @local.input_stage_relation_snapshot_tasks(prepared),
  )
  let carrier_storage = snapshots.map(ports => ports.0)
  // Source reads are returned by File Work after this Task scope stops.
  // An ordered row companion still borrows its original DAG output here.
  let cleanup_ready = Some(() => {
    access.base.cleanup_entered() &&
    registered.map_or(true, NativeLocalFileComputeBinding::close) &&
    snapshots
    .map(ports => {
      ports.1.retry_cleanup_in_original_operation(access.base.operation)
    })
    .unwrap_or(true) &&
    retire_producer.map(close => close()).unwrap_or(true)
  })
  let refuse_capture = (issue : @local.ClientInstalledPendingCaptureIssue) => {
    let original = match issue {
      PendingCapturePlan | PendingCaptureRead =>
        NativeClientSourceWorkIssue::Configuration
      PendingQueryReceipt(issue) => SourceEvidence(issue)
      PendingWholeCapture(issue) => CaptureIdentity(issue)
      PendingWholeInput(issue) => InstalledCapture(issue)
      PendingRestoredInput(issue) => RestoredSourceCapture(issue)
    }
    acquisition_failure = Some((original, None))
    @local.Fenced
  }
  let capture_received = (
    slot : @local.ClientInstalledPendingSourceSlot,
    entry : NativeBoundSourceStart,
  ) => {
    guard source_decisions.direct_entry(slot.occurrence)
      is Ok((ordinal, decision)) &&
      entry.ordinal == ordinal &&
      entry.address == decision.occurrence_address() &&
      entry.revision > 0L else {
      return Err(@local.Fenced)
    }
    let completed = current_time()
    let receipt = match source_graph.source_receipt_requires_body(ordinal) {
      Ok(false) => Ok((None, None))
      Ok(true) =>
        capture_at(slot.occurrence)
        .bind(opened => {
          owner.seal_received_file_source(
            managed,
            slot,
            opened,
            started,
            completed,
            model_source_bindings=model_graphs.map_or(0, graphs => {
              graphs.length()
            }),
          )
        })
        .map(received => (Some(received.0), Some(received.1)))
      Err(_) => Err(FileWorkSourceBinding)
    }
    let saved = receipt.bind(received => {
      let (capture, proof) = received
      access
      .save_source_receipt(start, source_decisions, { entry, capture, }, store)
      .map(_ => proof)
    })
    match saved {
      Err(issue) => {
        acquisition_failure = Some((issue, None))
        return Err(@local.Fenced)
      }
      Ok(Some(proof)) => owner.source_receipts[slot.occurrence] = proof
      Ok(None) => ()
    }
    received_count += 1
    let latest = owner.capture_times.map_or(completed, previous => {
      if previous.1 > completed {
        previous.1
      } else {
        completed
      }
    })
    owner.capture_times = Some((started, latest))
    owner.source_usage = @resources.ledger_usage(ledger)
    if received_count != count {
      return Ok(())
    }
    capture_finished()
    .map(value => {
      owner.source_usage = value.0
      owner.capture_times = Some((started, value.1))
    })
    .map_err(issue => {
      acquisition_failure = Some((issue, None))
      match issue {
        OriginalOperation(_) => @local.Fenced
        _ => @local.MissingOutput
      }
    })
  }
  let on_first_compute_yield = if access.source
    is ManagedWholeRelationFiles(_, _, _) &&
    native_file_compute_observation_enabled() {
    Some(observe_whole_set_compute)
  } else {
    None
  }
  let keyed_input = keyed.map(value => {
    let (plan, publisher) = value
    @local.ClientInstalledPendingKeyedInput::{
      acquisition: plan.acquisition,
      compiled,
      definition,
      original: index => {
        if restored is Some(original) && original[index] is Some(capture) {
          @local.accounted_client_source_capture_input(capture)
        } else {
          @local.installed_pending_source_capture_original(managed, index).bind(
            @rows.row_capture_input,
          )
        }
      },
      receive: async fn(left, captures, ledger) noraise {
        let model = if model_results is Some(results) {
          guard results.works
            .iter()
            .find_first(work => {
              physical_equal(work.compiled, compiled) &&
              @host.client_infer_plan_native_keyed_acquisition(work.graph)
              is Some(acquisition) &&
              physical_equal(acquisition, plan.acquisition)
            })
            is Some(work) &&
            @local.installed_managed_capture_plan(managed, prepared, request)
            is Ok(original) else {
            acquisition_failure = Some((FileWorkSourceBinding, None))
            return Err(@local.Fenced)
          }
          let receipt = match (start, resumed) {
            (FirstValuesStart(first), None) if work.bind_lookup_first_start(
                first,
              ) => LiveLookupReceipt
            (ResumedModelValuesStart(original), Some((recovery, _))) if recovery.lookup
              is Some(_) =>
              match
                native_saved_lookup_read_work(
                  work,
                  results.works,
                  original.owner,
                  access.base.connection,
                ) {
                Some(reader) => SavedLookupReceipt(recovery, reader)
                None => {
                  acquisition_failure = Some((FileWorkSourceBinding, None))
                  return Err(@local.Fenced)
                }
              }
            (ResumedModelValuesStart(original), Some((recovery, _))) if original.owner.permits_source_entry() &&
              recovery.lookup is None => LiveLookupReceipt
            _ => {
              acquisition_failure = Some((FileWorkSourceBinding, None))
              return Err(@local.Fenced)
            }
          }
          Some(NativeLocalModelLookupOriginal::{
            work,
            retention: results.retention,
            issuer: self.adoption_cid(),
            plan: original,
            receipt,
          })
        } else {
          None
        }
        let result = match model {
          Some({ receipt: SavedLookupReceipt(_, _), .. } as original) =>
            owner.receive_saved_keyed_input(
              plan,
              publisher,
              left,
              captures,
              ledger,
              quantum,
              original,
              () => {
                access.base.require_execution_scope() is Ok(_) &&
                current(true) is Ok(_)
              },
              retain_physical_child,
            )
          _ => {
            let (keyed_current, with_response_read) = access.keyed_response_read_scope(
              operation.receiver.capture,
              start,
              outside_read=() => access.base.require_execution_scope() is Ok(_),
            )
            let http = access
              .source_read_scope(retain_source_credential)
              .values_http_access(start, keyed_current)
            owner.receive_site_keyed_input(
              plan, publisher, left, captures, ledger, quantum, keyed_current, http,
              yield_turn, retain_physical_child, model, with_response_read,
            )
          }
        }
        result
        .bind(lookup => {
          capture_finished().map(value => {
            owner.source_usage = value.0
            if model is None {
              owner.capture_times = Some((started, value.1))
            }
            lookup
          })
        })
        .map_err(issue => {
          let failure = match issue {
            SiteReadFailure(original) => Some(original)
            _ => None
          }
          acquisition_failure = Some((issue, failure))
          @local.Fenced
        })
      },
      refuse: issue => {
        acquisition_failure = Some((KeyedSource(issue), None))
        @local.Fenced
      },
    }
  })
  let observed_site = select_placed.map(placement => {
    async fn(task) noraise { (placement.observe)(owner, task) }
  })
  let selected_site = select_placed.map(placement => {
    (task, local_estimate) => {
      let selected = (placement.select)(owner, task, local_estimate)
      if selected is Ok(Some(_)) {
        owner.placed_execution = true
      }
      selected
    }
  })
  let cancellation_requested = () => {
    operation.receiver.source_control is Some({ stop_requested: true, .. })
  }
  let selected_compute = owner.compute.map(compute => {
    compute.tasks(() => current(true) is Ok(_))
  })
  let driver = match scheduled_content {
    Some((content, retain)) => {
      guard model_graphs is None &&
        scheduled_model is None &&
        keyed_publisher is Some(publisher) else {
        return refuse(FileWorkSourceBinding)
      }
      Some(
        content.with_model_driver((_, _) => None, () => {
          content.finish_captured_generation(owner, publisher, retain)
        }),
      )
    }
    None => scheduled_model
  }
  let tasks = @local.prepare_installed_pending_source_scope(
    managed,
    prepared,
    request,
    setup,
    quantum,
    max_rounds,
    () => {
      access.base.require_execution_scope() is Ok(_) && current(true) is Ok(_)
    },
    (slot, original, ledger) => acquire_task(slot, original, ledger),
    refuse_capture,
    capture_received~,
    cleanup_ready~,
    on_first_compute_yield~,
    keyed=keyed_input,
    scheduled_model=driver,
    prepare_source_predecessors=scheduled_model.bind(_ =>
      stage_model_dependencies),
    prepare_task=scheduled_model.map(_ => bind_model_receipts),
    carrier_storage~,
    select_placed=selected_site,
    observe_placed=observed_site,
    compute=selected_compute,
  )
  let progress = match tasks {
    Err(failure) => Err(failure)
    Ok(scope) =>
      @local.drive_scheduled_local_tasks(
        scope,
        fn(_) -> Result[Unit, Unit] { Ok(()) },
        () => 0.0,
        async fn() noraise { yield_turn() && !cancellation_requested() },
      )
      .map(value => value.0)
      .map_err(issue => issue.0)
  }
  let computed = match progress {
    Err(failure) => {
      let (issue, diagnostic) = match
        (access.base.primary, acquisition_failure) {
        (Some(SourceAccountDenied as issue), Some(_)) =>
          (
            NativeClientSourceWorkIssue::OriginalOperation(issue),
            Some(NativeLocalSourceReadFailure::AccountDenied),
          )
        (Some(issue), _) =>
          (NativeClientSourceWorkIssue::OriginalOperation(issue), None)
        (None, Some(failure)) => failure
        (None, None) =>
          (
            owner.model_content
            .bind(content => content.model_issue)
            .unwrap_or_else(() => {
              model_failure_holder.val.unwrap_or(
                LocalExecution(
                  @local.local_values_execution_failure_issue(failure),
                ),
              )
            }),
            None,
          )
      }
      let observed = if source_provider_outcome_unresolved(diagnostic) {
        Some(
          ReturnedSourceFailure(ExternalOutcomeUnconfirmed, diagnostic, None),
        )
      } else if issue is LocalExecution(local_issue) &&
        selected_local_task_failed(
          local_issue,
          @local.local_values_execution_failure_task(failure),
          @strategy.captured_dag_failure(run),
        ) {
        let source = original_source_compute_refusal(issue)
        Some(
          ReturnedSourceFailure(
            ConfirmedWorkFailure,
            source,
            if source is None {
              Some(confirmed_values_work_diagnostic(Execution(local_issue)))
            } else {
              None
            },
          ),
        )
      } else if acquisition_failure is Some(_) ||
        issue is SiteReadFailure(_) ||
        resident_source_compute_data_rejected(issue) {
        Some(
          ReturnedSourceFailure(
            ConfirmedWorkFailure,
            match diagnostic {
              Some(_) => diagnostic
              None => original_source_compute_refusal(issue)
            },
            None,
          ),
        )
      } else {
        None
      }
      return Err(
        relation_file_work_failure(
          issue,
          access=Some(access.base),
          entry=Some(entry),
          failed_acquisition=failed_start(
            issue,
            observed,
            owner.placed_execution,
          ),
          model_start=model_results.map(_ => start),
          cleanup=Some(() => {
            @local.retry_local_values_execution_failure_cleanup(failure) &&
            owner.close_children()
          }),
        ),
      )
    }
    Ok(value) => value
  }
  owner.execution = Some(computed)
  // The terminal issuer will bind every Source from the completed Run,
  // independently of the narrower evidence each Model Read used.
  if model_graphs is Some(graphs) {
    let finished = match
      relation_file_result_publication_control_bytes(result_count) {
      Some(controls) =>
        owner.prepare_managed_whole_source_evidence(
          managed,
          Array::makei(count, index => index),
          65536,
          8192,
          controls,
          model_source_bindings=graphs.length(),
        )
      None => Err(Configuration)
    }
    match finished {
      Ok(evidence) => owner.whole_evidence = Some(evidence)
      Err(issue) =>
        return Err(
          relation_file_work_failure(
            issue,
            access=Some(access.base),
            entry=Some(entry),
            failed_acquisition=failed_start(issue, None, owner.placed_execution),
            cleanup=Some(() => owner.close_children()),
          ),
        )
    }
  }
  match owner.require_current() {
    Err(issue) =>
      Err(
        relation_file_work_failure(
          issue,
          access=Some(access.base),
          entry=Some(entry),
          failed_acquisition=failed_start(issue, None, owner.placed_execution),
          cleanup=Some(() => owner.close_children()),
        ),
      )
    Ok(_) => Ok(owner)
  }
}

///|
fn source_compute_row_limit(
  cause : @connector.FixedComputeIssue,
) -> @execution.RowIssue? {
  match cause {
    Execution(Rows(_, row)) | Guard(Execution(Rows(_, row))) if @execution.row_failure_is_row_limit(
        row,
      ) => Some(row)
    _ => None
  }
}

///|
pub fn native_local_driver_row_limit(
  issue : @local_driver.LocalDispatchIssue,
) -> Bool {
  driver_row_limit(issue) is Some(_)
}

///|
fn driver_row_limit(
  issue : @local_driver.LocalDispatchIssue,
) -> @execution.RowIssue? {
  match issue {
    Configuration(cause) | Execution(@strategy.Compute(cause)) =>
      source_compute_row_limit(cause)
    _ => None
  }
}

///|
fn original_source_compute_refusal(
  issue : NativeClientSourceWorkIssue,
) -> NativeLocalSourceReadFailure? {
  match issue {
    LocalExecution(@local.ReturnAfterFailure(original, _)) =>
      original_source_compute_refusal(LocalExecution(original))
    SiteReadFailure(ModelUnitInvocation(issue)) =>
      model_unit_invocation_refusal(issue)
    // The limit is a diagnostic. The original Work and Journal must
    // separately prove which attempts entered and which children returned.
    LocalExecution(
      Driver(
        Configuration(@connector.ModelItemLimit)
        | Execution(@strategy.Compute(@connector.ModelItemLimit)),
      ),
    ) => Some(ModelItemLimit)
    LocalExecution(Driver(driver)) if native_local_driver_row_limit(driver) =>
      Some(ComputeRowLimit)
    LocalExecution(
      Driver(
        Configuration(Execution(Rows(_, Signed64SumOutOfRange)))
        | Execution(
          @strategy.Compute(Execution(Rows(_, Signed64SumOutOfRange))),
        ),
      ),
    ) => Some(ComputeSigned64SumOutOfRange)
    LocalExecution(execution) if original_values_terminal_failure(
        Execution(execution),
      )
      is ValuesCapacityExceeded(message) => Some(ComputeCapacity(message))
    LocalExecution(Compute(@native_engine.Strategy(physical))) =>
      match source_compute_import_limit(issue) {
        None if physical.is_signed64_sum_out_of_range() =>
          Some(ComputeSigned64SumOutOfRange)
        Some(refusal) => Some(refusal)
        None if physical.is_missing_task_offer() => Some(ComputeUnsupported)
        None => physical.search_refusal().bind(source_compute_search_limit)
      }
    Work(_) =>
      match source_compute_import_limit(issue) {
        Some(_) as refusal => refusal
        None => resident_source_search_limit(issue)
      }
    _ => None
  }
}
