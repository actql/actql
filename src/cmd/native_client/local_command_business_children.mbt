///|
// Reenter only the same retained execution to retire its original children.
fn LocalCommandBusinessOriginal::enter_children_cleanup(
  business : LocalCommandBusinessOriginal,
  host : @initial_arena.InstalledArenaHost,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard business.execution is Some(execution) else {
    return Err(CommandBusinessChildren)
  }
  let observed = match host.observe_domain_retained_execution_scope(execution) {
    Ok(value) => Ok(value)
    Err(_) => host.observe_domain_retained_execution_cleanup_scope(execution)
  }
  let scope = match observed {
    Ok(value) => value
    Err(primary) => {
      // A failed original entry can retain nominal active while no child C
      // frame was installed. Only its existing physical non-entry/unwind port
      // may reconcile that state; an error alone never clears this duty.
      match
        host.finish_domain_retained_execution_failed_entry_cleanup(execution) {
        Err(_) => return Err(CommandRetainedExecution(primary))
        Ok(_) => business.active = false
      }
      match host.observe_domain_retained_execution_cleanup_scope(execution) {
        Err(issue) => return Err(CommandRetainedExecution(issue))
        Ok(value) => value
      }
    }
  }
  match scope {
    @initial_bootstrap.BackedReadEntered => business.active = true
    @initial_bootstrap.BackedReadUnentered => {
      // Retain the original attempted entry even if its acknowledgement is
      // lost. Cleanup entry monotonically retires normal business access.
      business.active = true
      match host.enter_domain_retained_execution_cleanup(execution) {
        Err(issue) => return Err(CommandRetainedExecution(issue))
        Ok(_) => ()
      }
    }
  }
  Ok(())
}

///|
// Retain the exact constructor outcome before reporting an application error.
// Scope return or presentation failure cannot discard an acquired Work or a
// partially initialized occurrence. The parent retires these before Store.
fn LocalCommandBusinessPreparation::open_values_work(
  self : LocalCommandBusinessPreparation,
  run : LocalRunInstallation,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
) -> @local_host.NativeClientValuesWork raise ClientStop {
  guard self.original.business is Some(business) &&
    business.operation is Some(operation) &&
    business.values_work is None &&
    business.values_failure is None &&
    !self.original.closing &&
    !self.original.closed else {
    stop("LocalBusinessOriginalUnavailable")
  }
  guard @local_host.native_client_submitted_preparation(self.preparation)
    is Computation(prepared) else {
    stop("LocalValuesExecutionProfileNotSupported")
  }
  let requirements = (match business.model_run {
    Some(model) => model.requirements
    None => self.requirements
  }).unwrap_or_else(() => stop("LocalValuesExecutionProfileNotSupported"))
  let drive_task = business.model_run.map(model => {
    (task, operations) => {
      self.drive_configured_model_task(
        business, model, run, reference, task, operations,
      )
    }
  })
  let installed = run.source_free.unwrap_or_else(() => {
    stop("LocalValuesInstallationRequired")
  })
  let finalization_rounds = requirements
    .finalization_round_limit(prepared)
    .unwrap_or_else(() => stop("LocalValuesExecutionProfileNotSupported"))
  match
    self.host.open_original_values_work(
      operation,
      self.principal,
      self.connection,
      request,
      prepared,
      compiled,
      definition,
      self.installed_contracts,
      installed.values_body,
      installed.fragment_body,
      installed.ordered_body,
      16,
      finalization_rounds,
      requirements=Some(requirements),
      managed=business.request_run,
      drive_task~,
    ) {
    Ok(work) => {
      business.values_work = Some(work)
      work
    }
    Err(failure) => {
      local_values_command_diagnostic(
        @local_host.native_client_values_work_failure_issue(failure),
      )
      local_values_failure_tags(
        @local_host.native_client_values_work_failure_issue(failure),
        native_timing_amount,
      )
      business.values_failure = Some(failure)
      stop("LocalOriginalValuesWorkUnavailable")
    }
  }
}

///|
// Open only the Store selected by the same adopted installation, and bind its
// actual location to the accepted Run BEFORE first physical start. The existing
// Store operation retains every partial Root/SQLite/return responsibility.
fn LocalCommandBusinessPreparation::prepare_effect_store(
  self : LocalCommandBusinessPreparation,
  installation : LocalRunInstallation,
  request : @run_host.ClientRequestIdentity,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.operation is Some(operation) &&
    self.original.host is Some(host) &&
    self.original.pair is Some(pair) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let library = match host.borrow_local_host_sqlite(pair) {
    Ok(value) => value
    Err(issue) => {
      self.original.retain_primary(CommandPair(issue))
      stop("LocalOriginalStoreLibraryUnavailable")
    }
  }
  let managed = match self.capture.managed_root_path_in_original_read() {
    Ok(Some(value)) => value
    Ok(None) => stop("LocalManagedRootRequired")
    Err(issue) => {
      self.original.retain_primary(CommandAdoption(issue))
      stop("LocalManagedRootRequired")
    }
  }
  // The caller accepted these same Effect originals before this boundary.
  // Activate the retained route while its original Journal Read is current;
  // borrowing the SQLite original cannot stand in for that checked activation.
  command_preparation_result(
    operation.activate().map_err(issue => CommandStoreOperation(issue)),
    stage=Some("effect-store-activation"),
  )
  let store = self.open_store(library, managed, installation)
  let publication = match
    @local_host.install_native_client_cancellation_publication(
      store,
      installation.namespace_id,
      native_mock_effect_record_bytes(installation),
      8192,
      64,
    ) {
    Ok(value) => value
    Err(issue) => {
      self.original.retain_primary(
        CommandBusinessEffectAcceptance(@local_host.Journal(issue)),
      )
      stop("LocalPublicationBindingUnavailable")
    }
  }
  match
    self.capture.bind_installed_publication_in_original_read(
      self.principal,
      self.connection,
      request,
      publication,
    ) {
    Ok(_) => ()
    Err(issue) => {
      self.original.retain_primary(CommandAdoption(issue))
      stop("LocalPublicationBindingUnavailable")
    }
  }
}

///|
// The fixed coordinator and the original Library select the existing Store
// constructor. Neither failure nor missing original falls back to open_store.
fn LocalCommandBusinessPreparation::open_store(
  self : LocalCommandBusinessPreparation,
  library : @local_sqlite.Library,
  managed : String,
  run : LocalRunInstallation,
) -> @local_store.Store raise ClientStop {
  self.original.open_business_store(library, managed, run)
}

///|
fn LocalCommandPreparationOriginal::open_business_store(
  self : LocalCommandPreparationOriginal,
  library : @local_sqlite.Library,
  managed : String,
  run : LocalRunInstallation,
  existing? : Bool = false,
) -> @local_store.Store raise ClientStop {
  guard self.business is Some(business) &&
    business.operation is Some(operation) &&
    business.store is None &&
    business.store_failure is None &&
    business.store_parent is None &&
    business.store_parent_failure is None &&
    business.store_root is None &&
    business.store_root_failure is None &&
    business.store_root_operation is None &&
    !self.closing &&
    !self.closed else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let original = operation
    .sqlite_original()
    .unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable"))
  business.store_root_operation = Some(original)
  let path = self.prepare_business_store_path(
    managed,
    run.store_name,
    existing~,
  )
  match
    @local_store.open_original_local_store_with_custody(
      library,
      original,
      path,
      run.store_authority_cid,
      run.store_capacity_bytes,
      run.store_objects,
      run.store_record_bytes,
      existing~,
      diagnostic_ceiling=Some(self.profile.diagnostic_ceiling),
    ) {
    Ok(store) => {
      business.store = Some(store)
      store
    }
    Err(CleanupRequired(failure)) => {
      business.store_failure = Some(failure)
      stop("LocalResultStoreCleanupPending")
    }
    Err(RefusedBeforeAcquisition(_)) => stop("LocalResultStoreUnavailable")
  }
}

///|
// The command has one close after the physical children return. Each retained
// row and cell took a paid advancement of this lookup; each planned request
// and known key also took work before insertion. The original work therefore
// bounds these finite reclamation loops, which stop when their arrays empty.
// Active borrows and settlement refusal still return from the original owner.
fn finish_native_keyed_lookup_cleanup(
  lookup : @run_host.ClientKeyedLookupInput,
) -> Result[Bool, @run_host.ClientKeyedRequestIssue] {
  let work = @run_host.client_keyed_lookup_input_work(lookup)
  let quantum = Int64::max(1L, Int64::min(work, 2147483647L)).to_int()
  @run_host.cleanup_client_keyed_lookup_input(lookup, quantum)
}

///|
// Run only after the original borrowed command callback has returned. Compute
// cleanup uses its actual execution frame; Store cleanup uses its own original
// Read/SQL route. Their acknowledgements never substitute for each other.
fn LocalCommandPreparationOriginal::close_business_children(
  self : LocalCommandPreparationOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  native_timing_begin(17)
  defer native_timing_end(17)
  guard self.business is Some(business) else { return Ok(()) }
  if self.journal_read_open || self.phase_open {
    return Err(CommandBusinessChildren)
  }
  match business.close_result_children_after_return() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match business.close_publication_children() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match self.close_saved_effect_file_children() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // Store/file operations above can still own a pending Read return. Retire
  // those scopes before borrowing cleanup Read for the HTTP calls, then enter
  // the retained execution to observe the same physical ACKs in Core.
  if self.runtime is Some(runtime) {
    match runtime.close_model_http_calls() {
      Ok(_) => ()
      Err(issue) => return Err(CommandBusinessModelHttp(issue))
    }
  }
  // Drop request DATA only after the actual original file children retire.
  business.saved_effect_rows.clear()
  business.saved_effect_rows.shrink_to_fit()
  if !business.model_work.is_empty() || business.effect_model is Some(_) {
    guard self.host is Some(host) && business.execution is Some(execution) else {
      return Err(CommandBusinessChildren)
    }
    match business.enter_children_cleanup(host) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    // The File export can still borrow a Model result after an interrupted
    // publication. Its original execution scope must return that view first.
    if business.file_work is Some(file) && !file.retire_model_publication() {
      return Err(CommandBusinessPublication)
    }
    if business.effect_model is Some(state) {
      if state.source_review is Some(saved) {
        match saved.close() {
          Err(issue) => return Err(CommandBusinessModel(issue))
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => state.source_review = None
        }
      }
      for target in state.targets {
        match target.close() {
          Err(issue) => return Err(issue)
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => ()
        }
      }
      state.targets.clear()
      state.targets.shrink_to_fit()
      if state.computation is Some(computation) {
        if computation.issuer is Some(issuer) {
          issuer.cancel()
          computation.issuer = None
        }
        computation._retained_captured = None
        for output in computation.outputs {
          output.cancel()
        }
        for output in computation.managed_outputs {
          output.close()
        }
        state.computation = None
      }
      if state.preview is Some(preview) {
        // Preview borrows the SAME captured pins; proposals below are their
        // original release owner. Only retire its own verifier continuations.
        for verifier in preview.verifiers {
          @strategy.cancel_captured_effect_plan_verifier(verifier)
        }
        state.preview = None
      }
      // Sever this caller's output alias before the original Model releases it.
      // This is no physical ACK and does not clear any child obligation.
      if state.proposals is Some(proposals) {
        if !proposals.close() {
          return Err(CommandBusinessChildren)
        }
        state.proposals = None
      }
      if state.suffix_failure is Some(failure) {
        if !@local_values.retry_local_values_execution_failure_cleanup(failure) {
          return Err(CommandBusinessChildren)
        }
        state.suffix_failure = None
      }
      if state.suffix is Some(suffix) {
        if !suffix.close() {
          return Err(CommandBusinessChildren)
        }
        state.suffix = None
      }
      if business.request_run is Some(run) {
        match @local_values.retire_installed_effect_captured_consumers(run) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => ()
        }
      }
      state.effect_host = None
      state.effect_capture = None
      state.model_output = None
      // The observation issuer owns its original publication backing. Cut
      // this caller alias before Work retires that issuer and its reservation.
      state._retained_local_model_observation = None
      state._retained_local_model_dependencies = None
      if state.model_use is Some(held) {
        @infer.release_output(held) |> ignore
        state.model_use = None
      }
    }
    if business.model_run is Some(model) {
      for index, completion in model.completions {
        if completion is Some(held) {
          @infer.release_output(held) |> ignore
          model.completions[index] = None
        }
      }
    }
    for work in business.model_work {
      match work.close() {
        Err(issue) => return Err(CommandBusinessModel(issue))
        Ok(false) => return Err(CommandBusinessChildren)
        Ok(true) => ()
      }
    }
    // Only actual child acknowledgements sever these references. Unknown or
    // partial Model/Store/Journal duties keep the same originals for cleanup.
    business.model_work.clear()
    // Native clear only resets length. The removed Work slots still retain
    // the original Journal/Database until their backing buffer is released.
    // Every Work above has already acknowledged its own child retirement.
    business.model_work.shrink_to_fit()
    if business.model_run is Some(model) {
      model.whole_inputs = None
    }
    if business.effect_model is Some(state) {
      if !state.stop_mock_effect_direct_source_scan() {
        return Err(CommandBusinessChildren)
      }
      for failure in state.source_failures {
        match failure.retry_cleanup() {
          Err(issue) => return Err(CommandBusinessSource(issue))
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => ()
        }
      }
      state.source_failures.clear()
      state.source_failures.shrink_to_fit()
      if state.model_read is Some(held) && held.scan is Some(scan) {
        if !@query.cancel_captured_source_cell_identity(scan) {
          return Err(CommandBusinessChildren)
        }
        held.scan = None
      }
      if state.model_read is Some(held) {
        for index = held.roots.length() - 1; index >= 0; index = index - 1 {
          let root = held.roots[index]
          if root.child is Some(child) {
            @local_compute.cancel_managed_provider(child) |> ignore
            match @local_compute.cleanup_managed_provider(child) {
              Ok(true) => ()
              _ => return Err(CommandBusinessChildren)
            }
          }
          root.output = None
          root.completed = None
          root.child = None
          root.inputs.clear()
          root.inputs.shrink_to_fit()
          root.bindings.clear()
          root.bindings.shrink_to_fit()
        }
        held.roots.clear()
        held.roots.shrink_to_fit()
      }
      // Stop new assembly work without returning its backing. Raw envelopes
      // borrowed by Source/Store children remain funded by this SAME lookup
      // until those original physical children have retired and cut aliases.
      if state.lookup is Some(lookup) {
        @run_host.stop_client_keyed_lookup_input(lookup)
      }
      for source in state.sources {
        match source.close() {
          Err(issue) => return Err(CommandBusinessSource(issue))
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => ()
        }
      }
      if state.lookup is Some(lookup) {
        match finish_native_keyed_lookup_cleanup(lookup) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => state.lookup = None
        }
      }
      if state.prefix is Some(prefix) {
        let original = @local_values.client_original_composed_keyed_prefix_execution(
          prefix,
        )
        @local_values.cancel_client_serialization_prefix(original) |> ignore
        match @local_values.cleanup_client_serialization_prefix(original) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => state.prefix = None
        }
      }
      for read in state.source_reads {
        match @local_values.retire_installed_source_read(read) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(_) => ()
        }
      }
      for read in state.keyed_reads {
        match @local_values.retire_installed_keyed_source_read(read) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(_) => ()
        }
      }
      state.keyed_reads.clear()
      state.keyed_reads.shrink_to_fit()
      state.model_output = None
      if state.model_read is Some(held) {
        held.identities.clear()
        held.identities.shrink_to_fit()
        held.logicals.clear()
        held.logicals.shrink_to_fit()
        held.observations.clear()
        held.observations.shrink_to_fit()
        let read = held.read
        match
          @run_host.stop_client_model_read_checked(
            state.scope.unwrap(),
            read,
            state.first.model_compiled.unwrap(),
            state.first.definition,
            state.model_graph(),
          ) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(_) => ()
        }
        match
          @run_host.settle_client_model_read_checked(
            read,
            state.first.model_compiled.unwrap(),
            state.first.definition,
            state.model_graph(),
            true,
          ) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(_) => state.model_read = None
        }
      }
      state.source_reads.clear()
      state.source_reads.shrink_to_fit()
      if business.request_run is Some(run) {
        match @local_values.quiesce_installed_managed_run(run) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(_) => ()
        }
      }
      match state.retire_mock_effect_direct_sources() {
        Err(issue) => return Err(CommandBusinessSourceIdentity(issue))
        Ok(_) => ()
      }
      state.sources.clear()
      state.sources.shrink_to_fit()
      state.captured_inputs.clear()
      state.captured_inputs.shrink_to_fit()
      state.input_originals.clear()
      state.input_originals.shrink_to_fit()
      if state.scope is Some(scope) {
        match
          @run_host.finish_client_model_read_scope(
            scope,
            state.first.model_compiled.unwrap(),
            state.first.definition,
            state.model_graph(),
            true,
          ) {
          Err(_) => return Err(CommandBusinessChildren)
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => state.scope = None
        }
      }
      business.effect_model = None
    }
    match host.leave_domain_retained_execution(execution) {
      Err(issue) => return Err(CommandRetainedExecution(issue))
      Ok(_) => business.active = false
    }
  }
  if business.values_work is Some(_) ||
    business.values_failure is Some(_) ||
    business.file_work is Some(_) ||
    business.file_failure is Some(_) {
    guard self.host is Some(host) &&
      business.execution is Some(execution) &&
      business.operation is Some(_) &&
      !self.journal_read_open &&
      !self.phase_open else {
      return Err(CommandBusinessChildren)
    }
    match business.enter_children_cleanup(host) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    if business.file_work is Some(work) {
      if !work.close() {
        return Err(CommandBusinessChildren)
      }
      business.file_work = None
    }
    if business.file_failure is Some(failure) {
      if !failure.close() {
        return Err(CommandBusinessChildren)
      }
      business.file_failure = None
    }
    if business.values_work is Some(work) {
      if !work.close() {
        return Err(CommandBusinessChildren)
      }
      business.values_work = None
    }
    if business.values_failure is Some(failure) {
      if !failure.close() {
        return Err(CommandBusinessChildren)
      }
      business.values_failure = None
    }
    if !self.business_inventory_recorded && business.domain is Some(domain) {
      self.business_inventory_recorded = self.record_domain_inventory(
        host, domain, 14,
      )
    }
    match host.leave_domain_retained_execution(execution) {
      Err(issue) => return Err(CommandRetainedExecution(issue))
      Ok(_) => business.active = false
    }
  }
  if business.request_parent is Some(_) ||
    business.request_run is Some(_) ||
    business.request_body is Some(_) ||
    business.project_file_read is Some(_) ||
    business.project_file_projection is Some(_) ||
    business.project_file_construction is Some(_) {
    guard self.host is Some(host) && business.execution is Some(execution) else {
      return Err(CommandBusinessChildren)
    }
    match business.enter_children_cleanup(host) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    if business.project_file_projection is Some(projection) {
      if projection.lookup_content is Some(content) && content.suffix_entered {
        if content.review is Some(review) {
          match review.close() {
            Err(issue) => return Err(CommandBusinessModel(issue))
            Ok(false) => return Err(CommandBusinessChildren)
            Ok(true) => content.review = None
          }
        }
        match content.close_keyed_results() {
          Err(issue) => return Err(issue)
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => ()
        }
        if content.suffix_failure is Some(failure) {
          if !@local_values.retry_local_values_execution_failure_cleanup(
              failure,
            ) {
            return Err(CommandBusinessChildren)
          }
          content.suffix_failure = None
        }
        if content.suffix is Some(suffix) {
          if !suffix.close() {
            return Err(CommandBusinessChildren)
          }
          content.suffix = None
        }
        guard business.request_run is Some(run) else {
          return Err(CommandBusinessChildren)
        }
        match @local_values.retire_installed_effect_captured_consumers(run) {
          Err(issue) =>
            return Err(CommandBusinessEffectProposals(Managed(issue)))
          Ok(false) => return Err(CommandBusinessChildren)
          Ok(true) => ()
        }
        content.publication = None
        content.suffix_entered = false
      }
      match projection.close() {
        Err(issue) => return Err(CommandBusinessSource(issue))
        Ok(false) => return Err(CommandBusinessChildren)
        Ok(true) => business.project_file_projection = None
      }
    }
    if business.project_file_read is Some(read) {
      match @local_values.retire_installed_source_read(read) {
        Err(issue) => return Err(CommandBusinessSource(ManagedRead(issue)))
        Ok(_) => business.project_file_read = None
      }
    }
    if business.project_file_construction is Some(original) {
      match
        @initial_resources.settle_capacity(original.ledger, original.capacity) {
        Err(issue) => return Err(CommandSavedFileResource(issue))
        Ok(_) => business.project_file_construction = None
      }
    }
    if business.request_read_failure is Some(failure) {
      match failure.retry_cleanup() {
        Err(_) => return Err(CommandBusinessChildren)
        Ok(_) => business.request_read_failure = None
      }
    }
    if business.request_body is Some(holder) {
      match @local_host.return_native_client_submitted_request_body(holder) {
        Err(_) => return Err(CommandBusinessChildren)
        Ok(_) => business.request_body = None
      }
    }
    if business.model_run is Some(model) {
      if business.request_run is Some(run) {
        match @local_values.quiesce_installed_managed_run(run) {
          Err(issue) => return Err(CommandBusinessModelPlan(issue))
          Ok(_) => ()
        }
      }
      match model.finish_scopes() {
        Err(issue) => return Err(CommandBusinessModelPlan(ModelRead(issue)))
        Ok(false) => return Err(CommandBusinessChildren)
        Ok(true) => business.model_run = None
      }
    }
    if business.terminal_content_selected {
      guard business.request_run is Some(run) &&
        @local_values.cleanup_installed_managed_terminal_serialization(run)
        is Ok(true) else {
        return Err(CommandBusinessChildren)
      }
      business.terminal_content_selected = false
    }
    // Source preparation DATA is retained by this same caller only until its
    // logical children finish. Do not root it through physical C retirement.
    business.file_capacity = None
    // Logical cleanup intentionally stays pending until this SAME Native
    // initializer has observed its separate physical retirement and report.
    // The Native close below still refuses any outstanding live reservation.
    if business.request_run is Some(run) {
      ignore(@local_values.retire_installed_managed_run(run))
    } else if business.request_parent is Some(parent) {
      ignore(@local_values.abort_request_preparation_after_cleanup(parent))
    }
    business.request_retiring = true
    match host.leave_domain_retained_execution(execution) {
      Err(issue) => return Err(CommandRetainedExecution(issue))
      Ok(_) => business.active = false
    }
  }
  // A retained failed-open owner includes its own DB alias until the actual
  // return ACK. A successful physical child close alone cannot clear it here.
  if business.store_failure is Some(failure) {
    match failure.retry_cleanup() {
      Err(issue) => return Err(CommandBusinessStore(issue))
      Ok(_) => business.store_failure = None
    }
  }
  if business.store is Some(store) {
    match store.close() {
      Err(issue) => return Err(CommandBusinessStore(issue))
      Ok(_) => business.store = None
    }
  }
  self.close_business_store_roots()
}

///|
// Prepare in the existing Read; retain the exact outcome before scope entry.
fn LocalCommandBusinessPreparation::prepare_file_work_entry(
  self : Self,
  prepared : @run_host.PreparedClientProgram,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : @run_host.ClientRequestIdentity,
  publisher : @local_host.NativeLocalPublisherBinding,
) -> (@local_host.NativeClientRelationFileWorkEntry, Array[String]) raise ClientStop {
  guard self.original.business is Some(business) &&
    business.operation is Some(operation) &&
    business.execution is Some(execution) &&
    business.request_run is Some(managed) &&
    self.file_source is Some(selected_sources) &&
    business.file_entry is None &&
    business.file_failure is None else {
    stop("LocalBusinessOriginalUnavailable")
  }
  guard self.original.host is Some(physical) &&
    self.original.read is Some(read) &&
    @local_values.installed_managed_capture_publication_geometry_original(
      managed, prepared, request,
    )
    is Some((graph, _, _, _)) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let read_capacity = (match selected_sources {
    Whole(_, row) =>
      @local_host.native_relation_whole_file_entry_read_capacity(
        row._retained_selection,
        row.limits,
        row.provider,
        graph,
      )
    Query(sources) =>
      @local_host.native_relation_files_entry_read_capacity(sources, graph)
    WholeSet(sources) =>
      @local_host.native_relation_whole_files_entry_read_capacity(
        sources,
        graph,
        model=@run_host.client_compiled_run_has_infers(compiled),
      )
    Original(_, _) => None
  }).unwrap_or_else(() => stop("LocalSourceReadCapacityUnavailable"))
  let result_count = @strategy.graph_result_count(graph)
  let generation_capacity = local_file_generation_capacity(result_count).unwrap_or_else(() => {
      stop("LocalSourceReadCapacityUnavailable")
    },
  )
  let r = @execution.checked_preparation_add_product(
    @execution.execution_capacity_retained_bytes(read_capacity),
    generation_capacity,
    1L,
  ).unwrap_or_else(() => stop("LocalSourceReadCapacityUnavailable"))
  let e = @execution.checked_preparation_add_product(
    @execution.execution_capacity_execution_bytes(read_capacity),
    generation_capacity,
    1L,
  ).unwrap_or_else(() => stop("LocalSourceReadCapacityUnavailable"))
  let source_count = match selected_sources {
    Whole(_, _) => 1
    Query(sources) => sources.length()
    WholeSet(sources) => sources.length()
    Original(_, _) => 0
  }
  let raw = @local_host.native_relation_file_entries_read_raw_bytes(
    Int::max(source_count, result_count),
  ).unwrap_or_else(() => stop("LocalSourceReadPlacementUnavailable"))
  // The original consumer retains its finite base. Acquire actual backing on
  // that SAME Read before entry/provider/selection constructors; this neither
  // borrows the business debit nor increases either installed facility cap.
  command_preparation_result(
    physical
    .prepare_domain_original_read_construction(read, r, e, raw)
    .map_err(issue => CommandRead(issue)),
    stage=Some("file-entry-read"),
  )
  // Cover this exact Work on the same business child BEFORE the first
  // Journal-side canonical resize can request physical growth. The quote
  // and callback end before entry construction; no logical debit or Work
  // permission is issued by backing alone.
  {
    let work_capacity = (match selected_sources {
      Whole(_, row) =>
        @local_host.native_relation_whole_file_work_control_capacity(
          row._retained_selection,
          row.limits,
          row.provider,
          graph,
        )
      Query(sources) =>
        @local_host.native_relation_files_work_control_capacity(sources, graph)
      WholeSet(sources) =>
        @local_host.native_relation_whole_files_work_control_capacity(
          sources,
          graph,
          model=@run_host.client_compiled_run_has_infers(compiled),
        )
      Original(_, _) => None
    }).unwrap_or_else(() => stop("LocalSourceWorkCapacityUnavailable"))
    let admission = @local_values.installed_managed_preparation_admission_original(
      managed, prepared, request,
    ).unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable"))
    let retained = @execution.execution_capacity_retained_bytes(work_capacity)
    let working = @execution.execution_capacity_execution_bytes(work_capacity)
    let backed = self.original.with_business_request(self.capture, () => {
      let result = physical.prepare_domain_nonmodel_prepared_work_backing(
        execution, admission, prepared, retained, working,
      )
      if result is Err(primary) {
        // Retain the actual refusal before either original scope return can
        // fail. Cleanup may retain a secondary issue, never replace this one.
        self.original.retain_primary(CommandRetainedExecution(primary))
      }
      result
    })
    command_preparation_result(
      backed.map_err(issue => CommandRetainedExecution(issue)),
      stage=Some("file-work-backing"),
    )
  }
  // The same publisher samples once per checked Result while the Read is
  // still entered. The vector outlives this phase and remains charged above.
  let generations : Array[String] = []
  for _ in 0..<result_count {
    generations.push(
      publisher
      .sample_original_generation_cid()
      .unwrap_or_else(() => stop("LocalGenerationUnavailable")),
    )
  }
  let outcome = (match selected_sources {
    Whole(declaration, row) => {
      guard business.file_capacity is Some(capacity) else {
        stop("LocalBusinessOriginalUnavailable")
      }
      self.host.prepare_original_whole_relation_file_work_entry(
        operation,
        self.principal,
        self.connection,
        request,
        prepared,
        compiled,
        definition,
        declaration._retained_declaration,
        managed,
        capacity,
        row.provider,
        row._retained_selection,
        row.limits,
      )
    }
    Query(sources) =>
      self.host.prepare_original_managed_relation_files_work_entry(
        operation,
        self.principal,
        self.connection,
        request,
        prepared,
        compiled,
        definition,
        managed,
        sources,
      )
    WholeSet(sources) =>
      self.host.prepare_original_managed_whole_relation_files_work_entry(
        operation,
        self.principal,
        self.connection,
        request,
        prepared,
        compiled,
        definition,
        managed,
        sources,
      )
    Original(_, _) => None
  }).unwrap_or_else(() => stop("LocalSourceWorkEntryUnavailable"))
  match outcome {
    Ok(entry) => {
      business.file_entry = Some(entry)
      (entry, generations)
    }
    Err(failure) => {
      // Retain the actual typed primary before cleanup can clear its entry.
      let primary = failure.issue()
      business.file_failure = Some(failure)
      // A never-entered partial entry owns only Read-side construction.
      // Failure is retained if its original cancellation cannot finish here.
      if failure.close() {
        business.file_failure = None
      }
      stop(local_file_work_preparation_message(primary))
    }
  }
}

///|
fn LocalCommandBusinessPreparation::open_file_work(
  self : Self,
  entry : @local_host.NativeClientRelationFileWorkEntry,
  occurrence : String,
  run : LocalRunInstallation,
  reference : @local_host.NativeClientSubmissionReference,
) -> @local_host.NativeClientRelationFileWork raise ClientStop {
  guard self.original.business is Some(business) &&
    business.operation is Some(operation) &&
    business.file_entry is Some(original) &&
    physical_equal(original, entry) &&
    business.file_work is None &&
    business.file_failure is None &&
    !self.original.closing &&
    !self.original.closed else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let opened = match self.file_source {
    Some(Whole(_, _)) if business.model_run is None =>
      self.host.open_original_whole_relation_file_source_work(
        operation, entry, occurrence, 16, 100000, local_utc_now,
      )
    Some(Query(_) | WholeSet(_)) => {
      let drive_task = business.model_run.map(model => {
        (task, operations) => {
          self.drive_configured_model_task(
            business, model, run, reference, task, operations,
          )
        }
      })
      let retain_model_sources = business.model_run.map(model => {
        fn(sources : Array[@run_host.ClientInferComposedSources]) {
          guard business.model_run is Some(original) &&
            physical_equal(original, model) &&
            model.whole_inputs is None &&
            sources.length() == model.graphs.length() &&
            !self.original.closing &&
            !self.original.closed else {
            return false
          }
          for index, binding in sources {
            if !@run_host.client_infer_composed_whole_sources_original(
                binding,
                model.graphs[index].occurrence,
              ) {
              return false
            }
          }
          model.whole_inputs = Some({ sources, pending: None, })
          true
        }
      })
      let model_results = business.model_run.map(model => @local_host.NativeWholeModelResults::{
        scope: index => model.scopes.get(index),
        completed: index => {
          guard business.model_run is Some(original) &&
            physical_equal(original, model) &&
            !self.original.closing &&
            !self.original.closed else {
            return None
          }
          model.completions.get(index).bind(value => value)
        },
        retention: run.retention,
        retain: (task, results, fund) => {
          guard business.model_run is Some(original) &&
            physical_equal(original, model) &&
            model.whole_inputs is Some(inputs) &&
            inputs.pending is None &&
            !self.original.closing &&
            !self.original.closed else {
            return false
          }
          if !self.retain_model_output_dependencies(
              business, model, task, results, fund,
            ) ||
            !(business.model_run is Some(current) &&
            physical_equal(current, model)) ||
            !(model.whole_inputs is Some(current) &&
            physical_equal(current, inputs)) ||
            inputs.pending is Some(_) ||
            self.original.closing ||
            self.original.closed {
            return false
          }
          inputs.pending = Some((task, results))
          true
        },
      })
      self.host.open_original_managed_relation_files_source_work(
        operation,
        entry,
        occurrence,
        16,
        100000,
        local_utc_now,
        drive_task~,
        retain_model_sources~,
        model_results~,
      )
    }
    _ => stop("LocalBusinessOriginalUnavailable")
  }
  match opened {
    Ok(work) => {
      business.file_work = Some(work)
      work
    }
    Err(failure) => {
      let primary = failure.issue()
      business.file_failure = Some(failure)
      stop(local_file_open_failure_message(primary))
    }
  }
}

///|
// The same Request prepared and funded this immutable authoring context before
// any Plan borrow. Publication only reads it through its exact prepared owner.
fn LocalCommandBusinessPreparation::publication_authoring(
  self : LocalCommandBusinessPreparation,
  prepared : @run_host.PreparedClientProgram,
) -> @publication.RunEvidenceValue raise ClientStop {
  guard self.authoring is Some(original) else {
    stop("LocalAuthoringEvidenceUnavailable")
  }
  @run_host.prepared_client_authoring_context_evidence(
    prepared, original, 65536, 8192, 64,
  ).unwrap_or_else(() => stop("LocalAuthoringEvidenceUnavailable"))
}
