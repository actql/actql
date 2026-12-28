///|
// Called once all physical children have acknowledged return.
fn retire_managed_relation_file_rows(
  sources : Array[@row_file.NativeRelationFileCapture],
  reads : Array[@local.ClientInstalledSourceRead],
) -> Bool {
  for index = sources.length() - 1; index >= 0; index = index - 1 {
    if !(sources[index].close_with_input_cleanup(
        @local.whole_file_current_work(),
      )
      is Ok(true)) {
      return false
    }
  }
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
    ManagedRelationFiles(managed, _) =>
      @local.retire_installed_query_capture_ports(
        managed,
        prepared,
        access.base.request,
      )
    ManagedWholeRelationFiles(managed, _) =>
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
  decision_store~ : @publication_store.Store? = None,
  keyed_publisher~ : NativeLocalPublisherBinding? = None,
  project_file_site~ : NativeLocalSiteSources? = None,
  scheduled_model~ : @local.LocalScheduledModelDriver? = None,
  retain_model_sources~ : ((
    Array[@host.ClientInferComposedSources],
    NativeClientRelationFileWork,
  ) -> Bool)? = None,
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
    ManagedRelationFiles(owner, inputs) => (owner, inputs.length())
    ManagedWholeRelationFiles(owner, inputs) => (owner, inputs.length())
    _ => return entry.unavailable
  }
  let ledger = match entry.take_entered_ledger(self, operation) {
    None => return entry.unavailable
    Some(value) => value
  }
  let execution = match operation.receiver.domain {
    StoreBusinessDomain(value) => value
    StoreRunObservationDomain => return entry.unavailable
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
  let sources : Array[@row_file.NativeRelationFileCapture] = []
  let restored = []
  let catalog_reads : FixedArray[@resident.ResidentOpenedSourceInput?]? = match
    access.source {
    ManagedRelationFiles(_, inputs) if inputs.any(input => {
        input.physical is CatalogQuery(_)
      }) => Some(FixedArray::make(count, None))
    _ => None
  }
  let physical_children : Array[() -> Bool] = []
  let retain_physical_child = close => physical_children.push(close)
  let pending : Ref[@row_file.NativeRelationFileFailure?] = Ref(None)
  let close_physical_children = () => {
    close_managed_file_children(physical_children)
  }
  let close_sources = () => {
    if !close_physical_children() {
      return false
    }
    if pending.val is Some(failure) {
      if !(failure.retry_cleanup() is Ok(true)) {
        return false
      }
      pending.val = None
    }
    retire_managed_relation_file_rows(sources, reads) &&
    close_recovered_whole_file_captures(restored)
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
  let keyed = if access.source is ManagedRelationFiles(_, sources) &&
    sources.get(0) is Some({ physical: SiteRow(_, _, _, Some(plan)), .. }) {
    guard keyed_publisher is Some(publisher) else {
      return refuse(FileWorkSourceBinding)
    }
    Some((plan, publisher))
  } else {
    None
  }
  // The callback drives only an admitted Model. The retained File Plan's
  // exact compilation, not the presence of a callback, authorizes this route.
  let model_graphs = match
    (scheduled_model, retain_model_sources, model_results) {
    (None, None, None) if !@host.client_compiled_run_has_infers(compiled) =>
      None
    (Some(_), Some(_), Some(_)) => {
      guard access.source is ManagedWholeRelationFiles(_, _) &&
        @local.installed_managed_run_compilation_original(managed, prepared)
        is Some(@host.Tasks(compilation)) &&
        @host.client_compiled_run_matches_tasks(compiled, prepared, compilation) &&
        !compilation.infers.is_empty() else {
        return refuse(FileWorkSourceBinding)
      }
      Some(compilation.infers)
    }
    _ => return refuse(FileWorkSourceBinding)
  }
  let terminal = @local.terminal_serialization_run_matches(
    managed, request, prepared, compiled, definition,
  )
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
      recovery.snapshots.length() == count &&
      decision_store is Some(_) else {
      return refuse(FileWorkSourceBinding)
    }
  }
  let open_read = fn(
    index : Int32,
    open : (@rows.RowDeclaration) -> Result[
      @local.ClientInstalledOriginalSourceRead,
      @local.ClientInstalledManagedRunIssue,
    ],
  ) -> Result[@local.ClientInstalledSourceRead, NativeClientSourceWorkIssue] {
    match access.source {
      ManagedRelationFiles(_, inputs) => {
        let input = inputs[index]
        guard input.row is Some((declaration, original)) else {
          return Err(Configuration)
        }
        let (read, acquisition, capacity) = match open(declaration) {
          Err(issue) => return Err(InstalledRun(issue))
          Ok(OriginalQueryRead(read, _, acquisition, capacity)) =>
            (read, acquisition, capacity)
          Ok(_) => return Err(Configuration)
        }
        reads.push(read)
        guard input.physical is FileRow(provider, _, _) &&
          physical_equal(acquisition, original) &&
          @local.installed_provider_row_capture_capacity_matches(
            capacity,
            acquisition,
            provider.capacity(),
          ) else {
          return Err(Configuration)
        }
        Ok(read)
      }
      ManagedWholeRelationFiles(_, inputs) => {
        let input = inputs[index]
        guard input.declaration is Some(declaration) else {
          return Err(Configuration)
        }
        let (read, original, acquisition, capacity) = match open(declaration) {
          Err(issue) => return Err(InstalledRun(issue))
          Ok(OriginalWholeRead(read, original, acquisition, capacity)) =>
            (read, original, acquisition, capacity)
          Ok(_) => return Err(Configuration)
        }
        reads.push(read)
        guard physical_equal(capacity, input.capacity) &&
          physical_equal(
            original,
            @local.installed_whole_source_original(input.capacity),
          ) &&
          input.matches_capacity(acquisition) else {
          return Err(Configuration)
        }
        Ok(read)
      }
      _ => Err(Configuration)
    }
  }
  // The Model snapshot path prepares its original Reads before claim.
  // The pending DAG and terminal prefix open each Read at its selected slot.
  if resumed is None && model_graphs is Some(_) {
    for index in 0..<count {
      if access.source is ManagedWholeRelationFiles(_, inputs) &&
        inputs[index].physical is (CatalogInput(_) | SiteInput(_, _, _, _)) {
        continue
      }
      match
        open_read(index, declaration => {
          @local.begin_installed_original_source_read(
            managed, prepared, request, declaration, index,
          )
        }) {
        Err(issue) => return refuse(issue)
        Ok(_) => ()
      }
    }
  }
  let start = match resumed {
    None =>
      match access.claim() {
        Err(issue) => return refuse(OriginalOperation(issue))
        Ok(value) => {
          value.observe_managed_work_cleanup(managed, definition)
          FirstValuesStart(value)
        }
      }
    Some((recovery, namespace_id)) => {
      guard decision_store is Some(store) else { return refuse(Configuration) }
      match
        access.base.admit_resumed_model_values_start(
          recovery.owner,
          store,
          namespace_id,
          current_time,
          source=access.source,
          project_selection=recovery.project_listings.map(project => {
            project.selection
          }),
        ) {
        Err(issue) => return refuse(OriginalOperation(issue))
        Ok(value) => ResumedModelValuesStart(value)
      }
    }
  }
  let returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ] = []
  let pure_file = model_graphs is None &&
    (match access.source {
      ManagedRelationFiles(_, inputs) =>
        inputs.all(input => {
          match input.physical {
            FileRow(_, _, _) => true
            SiteRow(_, _, site, None) =>
              project_file_site is Some(original) &&
              physical_equal(site, original)
            SiteRow(_, _, _, Some(_)) | CatalogQuery(_) => false
          }
        })
      ManagedWholeRelationFiles(_, inputs) =>
        inputs.all(input => {
          match input.physical {
            FileInput(_, _, _, _) => true
            SiteInput(_, _, read, _) =>
              project_file_site is Some(original) &&
              physical_equal(read, original.read)
            CatalogInput(_) | CapturedCatalogInput(_, _) => false
          }
        })
      _ => false
    })
  let failed_start = (
    issue : NativeClientSourceWorkIssue,
    failure : NativeLocalSourceReadFailure?,
    placed : Bool,
    retain_failure : Bool,
  ) => {
    guard start is FirstValuesStart(original) else { return None }
    // A failed current read proves neither cancellation nor a failed Run.
    // Keep only the original start for a cancellation check after return.
    let cancel_only = if pure_file &&
      issue is OriginalOperation(Start(Journal(cause))) {
      guard cause is Physical(Busy | Collision) else { return None }
      true
    } else {
      false
    }
    guard cancel_only || retain_failure else { return None }
    Some(NativeLocalFailedSourceWork::{
      start: original,
      managed,
      failure,
      placed,
      cancel_only,
      returned_source_credentials,
    })
  }
  let refuse_after_start = (issue, diagnostic, retain_failure) => {
    Err(
      relation_file_work_failure(
        issue,
        access=Some(access.base),
        entry=Some(entry),
        cleanup=Some(cleanup),
        failed_acquisition=failed_start(
          issue, diagnostic, false, retain_failure,
        ),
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
    Some((recovery, _)) => recovery.snapshots[0].started
  }
  if current(false) is Err(issue) {
    return refuse_after_start(OriginalOperation(issue), None, false)
  }
  // Borrow the filesystem already supplied by the adopted Local Host.
  // Native can still open through the entered Read when it supplied no port.
  let root_primitives = access.base.host.session.root_primitives
  let acquire = fn(
    index : Int32,
    select_read : () -> Result[
      @local.ClientInstalledSourceRead,
      NativeClientSourceWorkIssue,
    ],
  ) -> Result[@rows.RowSourceCapture, NativeClientSourceWorkIssue] {
    guard start is FirstValuesStart(start) else { return Err(Configuration) }
    match access.require_start_current(start) {
      Err(issue) => return Err(OriginalOperation(issue))
      Ok(_) => ()
    }
    let read = match select_read() {
      Ok(read) => read
      Err(issue) => return Err(issue)
    }
    let outcome = match access.source {
      ManagedRelationFiles(_, inputs) => {
        let input = inputs[index]
        guard input.row is Some((declaration, acquisition)) &&
          input.physical is FileRow(provider, selection, limits) else {
          return Err(Configuration)
        }
        provider.open_managed_rows(
          entry.original.host,
          execution,
          declaration,
          read,
          QueryRows(acquisition),
          occurrence,
          selection,
          limits,
          root_primitives?,
        )
      }
      ManagedWholeRelationFiles(_, inputs) => {
        let input = inputs[index]
        match input.physical {
          FileInput(_, _, _, Some(listing)) =>
            @row_file.prepare_native_managed_relation_file_listing_capture(
              entry.original.host,
              execution,
              read,
              input.capacity,
              listing,
              occurrence,
              root_primitives?,
            )
          FileInput(provider, selection, limits, None) => {
            guard input.declaration is Some(declaration) else {
              return Err(Configuration)
            }
            provider.open_managed_rows(
              entry.original.host,
              execution,
              declaration,
              read,
              WholeRows(input.capacity),
              occurrence,
              selection,
              limits,
              root_primitives?,
            )
          }
          SiteInput(_, _, _, _)
          | CatalogInput(_)
          | CapturedCatalogInput(_, _) => return Err(Configuration)
        }
      }
      _ => return Err(Configuration)
    }
    let source = match outcome {
      Err(failure) => {
        retain_physical_child(() => {
          failure.close_transport_for_cleanup() is Ok(true)
        })
        pending.val = Some(failure)
        return Err(RelationFile(failure.issue()))
      }
      Ok(value) => value
    }
    sources.push(source)
    retain_physical_child(() => source.close_transport_for_cleanup() is Ok(true))
    access
    .advance_file_acquisition(start, source, definition, quantum, max_rounds)
    .bind(_ => source.capture().map_err(issue => RelationFile(issue)))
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
  let read_catalog = async fn(
    binding : NativeLocalResidentWholeSource,
    capacity : @local.ClientInstalledWholeSourceCapacity,
    occurrence : Int32,
    original : @local.ClientInstalledManagedRun,
    ledger : @resources.Ledger,
    current : () -> Bool,
  ) noraise {
    binding.read(
      capacity, prepared, request, occurrence, original, ledger, reads, current,
      yield_turn,
    )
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
      let scope = access.source_read_scope(retain_source_credential)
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
    let read : (async (() -> Bool) -> NativeLocalSiteReadOutcome noraise)? = match
      access.source {
      ManagedRelationFiles(_, inputs) =>
        match inputs[slot.occurrence].physical {
          SiteRow(source, _, site, _) =>
            Some(current => (site.read)(requested(source, current)))
          FileRow(_, _, _) | CatalogQuery(_) => None
        }
      ManagedWholeRelationFiles(_, inputs) => {
        let input = inputs[slot.occurrence]
        match input.physical {
          SiteInput(source, _, read, _) =>
            Some(current => read(requested(source, current)))
          CatalogInput(binding) =>
            Some(current => {
              read_catalog(
                binding,
                input.capacity,
                slot.occurrence,
                original,
                ledger,
                current,
              )
            })
          FileInput(_, _, _, _) | CapturedCatalogInput(_, _) => None
        }
      }
      _ => None
    }
    if read is Some(read) {
      guard start is FirstValuesStart(first) &&
        access.require_execution_current(first) is Ok(_) else {
        return Err(@local.Fenced)
      }
      let observed = read(() => access.require_execution_current(first) is Ok(_))
      retain_physical_child(observed.close)
      guard observed.capture is Some(capture) else {
        acquisition_failure = Some(
          (site_read_work_issue(observed.failure), observed.failure),
        )
        return Err(@local.Fenced)
      }
      return Ok(capture)
    }
    acquire(slot.occurrence, () => {
      open_read(slot.occurrence, declaration => {
        @local.begin_installed_original_source_read(
          original,
          prepared,
          request,
          declaration,
          slot.occurrence,
          coordinates=Some((slot.subject.stage, slot.subject.input, slot.task)),
        )
      })
    }).map_err(issue => {
      acquisition_failure = Some((issue, issue.file_read_failure()))
      @local.Fenced
    })
  }
  let captured_inputs : Array[@execution_query.CapturedInputSource] = []
  let pre_captured_rows : Array[@rows.RowSourceCapture] = []
  let pre_captured = if resumed is Some((recovery, _)) {
    guard access.source is ManagedWholeRelationFiles(_, inputs) else {
      return refuse(FileWorkSourceBinding)
    }
    let binding = @publication.publication_contract_identity(definition)
    // This closure is deliberately I/O-free. External currentness is
    // enforced at the resumed Work and scheduled task boundaries.
    let capture_current = () => access.base.primary is None
    for index, snapshot in recovery.snapshots {
      let input = inputs[index]
      let reference_issuer = recovery.project_listings.bind(project => {
        project.reference_issuer(input, request, capture_current)
      })
      match
        snapshot.restore(
          input.capacity,
          binding + "/" + index.to_string(),
          ledger,
          capture_current,
          reference_issuer?,
        ) {
        Err(_) => return refuse(FileWorkSourceBinding)
        Ok(capture) => {
          restored.push(capture)
          guard @local.accounted_client_source_capture_source(capture)
            is Some(input) else {
            return refuse(FileWorkSourceBinding)
          }
          captured_inputs.push(input)
        }
      }
    }
    Some((@resources.ledger_usage(ledger), recovery.snapshots[0].completed))
  } else if terminal {
    for index in 0..<count {
      guard @local.installed_terminal_source_slot(
          managed, request, prepared, compiled, definition, index,
        )
        is Some(slot) else {
        return refuse(FileWorkSourceBinding)
      }
      match acquire_task(slot, managed, ledger) {
        Ok(capture) => pre_captured_rows.push(capture)
        Err(_) => {
          let (issue, diagnostic) = acquisition_failure.unwrap_or(
            (NeedsOriginalReconciliation, None),
          )
          return refuse_after_start(issue, diagnostic, true)
        }
      }
    }
    match capture_finished() {
      Err(issue) => return refuse_after_start(issue, None, false)
      Ok(value) => Some(value)
    }
  } else if model_graphs is Some(_) {
    guard access.source is ManagedWholeRelationFiles(_, inputs) else {
      return refuse(Configuration)
    }
    let mut preopened = 0
    for index in 0..<count {
      let input = inputs[index]
      let capture = match input.physical {
        CatalogInput(binding) if start is FirstValuesStart(first) => {
          let observed = read_catalog(
            binding,
            input.capacity,
            index,
            managed,
            ledger,
            () => access.require_execution_current(first) is Ok(_),
          )
          retain_physical_child(observed.close)
          guard observed.capture is Some(capture) else {
            return refuse_after_start(Configuration, observed.failure, true)
          }
          capture
        }
        SiteInput(_, _, _, _) => {
          guard @local.installed_whole_source_slot(
              managed, request, prepared, index,
            )
            is Some(slot) else {
            return refuse(FileWorkSourceBinding)
          }
          match acquire_task(slot, managed, ledger) {
            Ok(capture) => capture
            Err(_) => {
              let (issue, diagnostic) = acquisition_failure.unwrap_or(
                (NeedsOriginalReconciliation, None),
              )
              return refuse_after_start(issue, diagnostic, true)
            }
          }
        }
        _ => {
          // Only physical File inputs were opened before claim. Site and
          // Catalog reads retain their own children during acquisition.
          let selected = reads.get(preopened)
          preopened += 1
          match
            acquire(index, () => {
              match selected {
                Some(read) => Ok(read)
                None => Err(Configuration)
              }
            }) {
            Ok(capture) => capture
            Err(issue) => return refuse(issue)
          }
        }
      }
      match @rows.row_capture_source(capture) {
        Err(issue) => return refuse(CaptureIdentity(issue))
        Ok(original) => {
          captured_inputs.push(original)
          pre_captured_rows.push(capture)
        }
      }
    }
    match capture_finished() {
      Err(issue) => return refuse_after_start(issue, None, false)
      Ok(value) => Some(value)
    }
  } else {
    None
  }
  let plan = if terminal {
    TerminalFileExecution(ledger)
  } else {
    guard @local.installed_managed_capture_publication_geometry_original(
        managed, prepared, request,
      )
      is Some((_, rows, entries, evidence_entries)) else {
      return refuse(Configuration)
    }
    ManagedSourceFileExecution(rows, entries, evidence_entries)
  }
  let registered : NativeLocalFileComputeBinding? = compute_engine.map(compute => {
    compute,
    installed: None,
  })
  let bind_compute : @local.ClientInstalledCaptureComputeBinding? = registered.map(selected => {
      (plan, run) => {
        let compute = selected.compute
        match compute.settings.bind_run(compute.physical, plan, run) {
          Ok(engine) => {
            selected.installed = Some(engine)
            retain_physical_child(() => engine.close())
            Ok(engine.configured())
          }
          Err(primary) => Err(@native_engine.Strategy(primary))
        }
      }
    },
  )
  let configured = if terminal {
    None
  } else {
    Some(
      if pre_captured is Some(_) {
        @local.open_installed_managed_capture_host(
          managed,
          prepared,
          request,
          captured_inputs,
          bind_compute~,
        )
      } else {
        @local.open_installed_managed_pending_capture_host(
          managed,
          prepared,
          request,
          keyed=keyed.map(value => value.0.acquisition),
          bind_compute~,
        )
      },
    ) catch {
      issue => return refuse(InstalledCapture(issue))
    }
  }
  let capture_at = fn(
    index : Int32,
  ) -> Result[NativeRelationSourceCapture, NativeClientSourceWorkIssue] {
    if pre_captured is Some(_) {
      guard pre_captured_rows.get(index) is Some(capture) else {
        return Err(FileWorkSourceBinding)
      }
      return Ok(RowCapture(capture))
    }
    if catalog_reads is Some(received) && received[index] is Some(capture) {
      return Ok(CatalogCapture(capture))
    }
    guard @local.installed_pending_source_capture_original(managed, index)
      is Some(capture) else {
      return Err(RelationFile(@row_file.Unavailable))
    }
    Ok(RowCapture(capture))
  }
  let mut received_count = 0
  let owner : NativeClientRelationFileWork = {
    access,
    start,
    prepared,
    compiled,
    definition,
    source: match resumed {
      Some((recovery, _)) => RestoredWhole(restored, recovery.snapshots)
      None =>
        Managed(
          () => if pre_captured is Some(_) { count } else { received_count },
          capture_at,
          close_sources,
        )
    },
    run: configured.map(value => value.1),
    source_usage: pre_captured.map(value => value.0).unwrap_or(diagnostic_usage),
    execution: None,
    compute: registered.bind(selected => selected.installed),
    placed_producer_closers: None,
    physical_children_closed: false,
    returned_source_credentials,
    plan,
    entry,
    output_bridges: None,
    capture_times: pre_captured.map(value => (started, value.1)),
    whole_evidence: None,
    model_content: None,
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
  guard configured is Some((setup, run, _)) &&
    plan is ManagedSourceFileExecution(_, entries, _) else {
    return Ok(owner)
  }
  if resumed is Some(_) && access.source is ManagedWholeRelationFiles(_, inputs) {
    for index, capture in restored {
      let task = native_whole_source_publication_task(
        prepared,
        @local.installed_whole_source_original(inputs[index].capacity),
      )
      if !(task is Some(task) &&
        @local.retain_accounted_client_source_capture_input(capture, run, task)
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
  if decision_store is Some(store) &&
    store.uses_combined_publication() &&
    !access.base.install_execution_decision_recorder(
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
  let mut prepare_task = None
  let mut retire_producer = None
  let mut model_failure_holder = None

  if model_graphs is Some(graphs) &&
    retain_model_sources is Some(retain) &&
    model_results is Some(configuration) &&
    access.source is ManagedWholeRelationFiles(_, originals) {
    guard relation_file_result_publication_control_bytes(result_count)
      is Some(result_controls) else {
      return Err(
        relation_file_work_failure(
          Configuration,
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(() => owner.close_children()),
        ),
      )
    }
    let admission = owner
      .prepare_managed_whole_source_evidence(
        managed,
        originals,
        65536,
        8192,
        result_controls,
        model_source_bindings=graphs.length(),
      )
      .bind(evidence => {
        owner.whole_evidence = Some(evidence)
        owner.admit_managed_whole_model_sources(
          graphs, captured_inputs, originals, evidence,
        )
      })
    let model_failure = Ref(None)
    model_failure_holder = Some(model_failure)
    let start_model = admission.bind(sources => {
      if !retain(sources, owner) {
        return Err(FileWorkSourceBinding)
      }
      let mut imports = 0L
      for plan in graphs {
        imports += @host.client_infer_occurrence_result_import_count(
          plan.occurrence,
        ).to_int64()
      }
      if imports > 0L {
        let units = @checked.unit_count(@strategy.graph_program(graph))
        guard sources.length() == graphs.length() &&
          units > 0 &&
          units <= entries &&
          imports <= entries.to_int64() &&
          native_whole_result_controls(
            @strategy.graph_task_count(@strategy.captured_dag_graph(run)),
            originals.length(),
            units,
            imports,
          )
          is Some(controls) &&
          owner.whole_model_producer_funding(managed, model_failure, controls)
          is Some(funding) else {
          return Err(model_failure.val.unwrap_or(FileWorkControlQuote))
        }
        let cached = FixedArray::make(units, None)
        prepare_task = Some((task, selection) => {
          match
            owner.stage_whole_model_results(
              managed, task, selection, graphs, sources, configuration, cached, quantum,
              max_rounds, entries, funding,
            ) {
            Err(issue) => {
              if model_failure.val is None {
                model_failure.val = Some(issue)
              }
              Err(@local.Fenced)
            }
            Ok(_) => Ok(())
          }
        })
        retire_producer = Some(() => retire_native_whole_model_producers(cached))
      }
      Ok(())
    })
    if start_model is Err(issue) {
      return Err(
        relation_file_work_failure(
          issue,
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(() => owner.close_children()),
        ),
      )
    }
  }
  let snapshots = native_local_carrier_snapshot_ports(
    decision_store,
    definition,
    @builtin.configured_local_module(@builtin.configured_host_modules(setup)),
    @host.prepared_client_has_graph_task_output(prepared),
    @local.input_stage_relation_snapshot_tasks(prepared),
  )
  let carrier_storage = snapshots.map(ports => ports.0)
  let retire = retire_producer
  let cleanup_ready = Some(() => {
    access.base.cleanup_entered() &&
    close_physical_children() &&
    snapshots.map(ports => (ports.1)()).unwrap_or(true) &&
    retire.map(close => close()).unwrap_or(true)
  })
  let catalog_query = match (catalog_reads, access.source) {
    (Some(received), ManagedRelationFiles(_, inputs)) =>
      Some(index => {
        guard inputs[index].physical is CatalogQuery(input) else { return None }
        Some(async fn(
          slot : @local.ClientInstalledPendingSourceSlot,
          ledger : @resources.Ledger,
        ) noraise {
          guard slot.occurrence == index &&
            start is FirstValuesStart(first) &&
            received[index] is None else {
            return Err(@local.Fenced)
          }
          let current = () => access.require_execution_current(first) is Ok(_)
          guard current() else { return Err(@local.Fenced) }
          let read = input.acquisition(
            ledger,
            occurrence + "-catalog-" + slot.occurrence.to_string(),
            current,
          )
          match read.acquire_cooperative() {
            Err((issue, close)) => {
              retain_physical_child(close)
              acquisition_failure = Some((Work(issue), None))
              Err(@local.Fenced)
            }
            Ok(opened) => {
              retain_physical_child(() => {
                opened.release_borrowed_capture(ledger)
              })
              guard opened.original_capture(ledger)
                is Ok((task, capture, holding)) &&
                task == slot.task else {
                acquisition_failure = Some((FileWorkSourceBinding, None))
                return Err(@local.Fenced)
              }
              received[index] = Some(opened)
              Ok((input.requirement(), capture, holding))
            }
          }
        })
      })
    _ => None
  }
  let refuse_capture = (issue : @local.ClientInstalledPendingCaptureIssue) => {
    let original = match issue {
      PendingCapturePlan | PendingCaptureRead =>
        NativeClientSourceWorkIssue::Configuration
      PendingQueryReceipt(issue) => SourceEvidence(issue)
      PendingWholeCapture(issue) => CaptureIdentity(issue)
      PendingWholeInput(issue) => InstalledCapture(issue)
    }
    acquisition_failure = Some((original, None))
    @local.Fenced
  }
  let capture_received = () => {
    received_count += 1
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
      @local.Fenced
    })
  }
  let on_first_compute_yield = if access.source
    is ManagedWholeRelationFiles(_, _) &&
    native_file_compute_observation_enabled() {
    Some(observe_whole_set_compute)
  } else {
    None
  }
  let keyed_input = keyed.map(value => {
    let (plan, publisher) = value
    @local.ClientInstalledPendingKeyedInput::{
      acquisition: plan.acquisition,
      receive: async fn(capture, ledger) noraise {
        let keyed_current = () => {
          access.base.require_execution_scope() is Ok(_) &&
          current(true) is Ok(_)
        }
        let http = access
          .source_read_scope(retain_source_credential)
          .values_http_access(start, keyed_current)
        let result = owner.receive_site_keyed_input(
          plan, managed, publisher, capture, ledger, quantum, keyed_current, http,
          yield_turn, retain_physical_child,
        )
        result
        .bind(lookup => {
          capture_finished().map(value => {
            owner.source_usage = value.0
            owner.capture_times = Some((started, value.1))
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
    model_graphs is None &&
    operation.receiver.source_control is Some({ stop_requested: true, .. })
  }
  let failed_source = (
    issue : NativeClientSourceWorkIssue,
    failure : NativeLocalSourceReadFailure?,
    deterministic_compute : Bool,
  ) => {
    failed_start(
      issue,
      failure,
      owner.placed_execution,
      acquisition_failure is Some(_) ||
      owner.placed_execution ||
      deterministic_compute ||
      cancellation_requested() ||
      (
        model_graphs is None &&
        issue is OriginalOperation(Start(NeedsOriginalReconciliation))
      ),
    )
  }
  let selected_compute = owner.compute.map(compute => {
    compute.tasks(() => current(true) is Ok(_))
  })
  let tasks = if pre_captured is Some(_) {
    @local.prepare_installed_whole_source_values_scope(
      managed,
      prepared,
      request,
      setup,
      quantum,
      max_rounds,
      () => {
        access.base.require_execution_scope() is Ok(_) && current(true) is Ok(_)
      },
      scheduled_model~,
      on_first_compute_yield~,
      cleanup_ready~,
      prepare_task~,
      carrier_storage~,
      select_placed=selected_site,
      observe_placed=observed_site,
      compute=selected_compute,
    )
  } else {
    @local.prepare_installed_pending_source_scope(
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
      catalog_query~,
      capture_received=Some(capture_received),
      cleanup_ready~,
      on_first_compute_yield~,
      keyed=keyed_input,
      carrier_storage~,
      select_placed=selected_site,
      observe_placed=observed_site,
      compute=selected_compute,
    )
  }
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
            model_failure_holder
            .bind(value => value.val)
            .unwrap_or(
              LocalExecution(
                @local.local_values_execution_failure_issue(failure),
              ),
            ),
            None,
          )
      }
      let compute_refusal = if model_graphs is None {
        original_source_compute_refusal(issue)
      } else {
        None
      }
      return Err(
        relation_file_work_failure(
          issue,
          access=Some(access.base),
          entry=Some(entry),
          failed_acquisition=failed_source(
            issue,
            match diagnostic {
              Some(_) => diagnostic
              None => compute_refusal
            },
            compute_refusal is Some(_) ||
            (
              model_graphs is None &&
              original_source_compute_failed(
                issue,
                @strategy.captured_dag_failure(run),
              )
            ),
          ),
          model_start=model_results.map(_ => start),
          failed_initial_model=if model_results is Some(_) &&
            start is FirstValuesStart(start) {
            Some(start)
          } else {
            None
          },
          cleanup=Some(() => {
            @local.retry_local_values_execution_failure_cleanup(failure) &&
            (if pre_captured is Some(_) {
              owner.close_children()
            } else {
              owner.close_placed_file_producers() &&
              close_sources() &&
              retire_managed_relation_file_ports(access, prepared)
            })
          }),
        ),
      )
    }
    Ok(value) => value
  }
  owner.execution = Some(computed)
  match owner.require_current() {
    Err(issue) =>
      Err(
        relation_file_work_failure(
          issue,
          access=Some(access.base),
          entry=Some(entry),
          failed_acquisition=failed_source(issue, None, false),
          cleanup=Some(() => owner.close_children()),
        ),
      )
    Ok(_) => Ok(owner)
  }
}

///|
fn original_source_compute_refusal(
  issue : NativeClientSourceWorkIssue,
) -> NativeLocalSourceReadFailure? {
  match issue {
    LocalExecution(
      Driver(Configuration(cause) | Execution(@strategy.Compute(cause))),
    ) if cause
      is (Execution(Rows(_, RowLimit)) | Guard(Execution(Rows(_, RowLimit)))) =>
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
    _ => None
  }
}

///|
// The running task recorded its Compute failure before cleanup. A refusal
// during preparation can surface the same driver issue without that record.
// Terminal retention still waits for the original Source and Compute to close.
fn original_source_compute_failed(
  issue : NativeClientSourceWorkIssue,
  primary : (Int32, @strategy.RunIssue)?,
) -> Bool {
  if issue is LocalExecution(Compute(@native_engine.Strategy(physical))) {
    return physical.is_data_rejection()
  }
  guard issue is LocalExecution(Driver(Configuration(Execution(_)))) else {
    return false
  }
  primary is Some((_, failure)) &&
  (
    failure.is_data_rejection() ||
    failure is Compute(@connector.Execution(@execution.Rows(_, RowLimit)))
  )
}
