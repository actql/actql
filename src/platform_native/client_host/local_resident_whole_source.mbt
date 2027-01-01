///|
/// Physical inputs selected from the adopted installation for one Whole slot.
priv struct NativeLocalResidentWholeSource {
  source : @resident.ResidentSourceConfiguration
  transport : @native_engine.InstalledNativeWholeTransport
}

///|
async fn NativeLocalResidentWholeSource::read(
  self : Self,
  capacity : @local.ClientInstalledWholeSourceCapacity,
  input : NativeLocalSiteReadRequest,
) -> NativeLocalSiteReadOutcome noraise {
  let refused : NativeLocalSiteReadOutcome = {
    capture: None,
    close: () => true,
    stopped: true,
    failure: None,
  }
  guard input.occurrence is QuerySourceRead(prepared, slot) &&
    input.source == self.source.source_ref &&
    input.read_scope.whole is Some((reads, yield_turn)) else {
    return refused
  }
  let occurrence = slot.occurrence
  let request = input.identity
  let original = input.owner
  let ledger = input.ledger
  let current = input.current
  let transport_limits = self.transport.limits()
  guard @local.render_installed_catalog_source_sql(
      capacity,
      self.source.database_schema,
      self.source.table,
      transport_limits.max_sql_bytes,
    )
    is Ok(sql) &&
    @local.begin_installed_managed_catalog_whole_source_read(
      original,
      prepared,
      request,
      capacity,
      occurrence~,
    )
    is Ok((read, _, acquisition, _)) else {
    return refused
  }
  reads.push(read)
  let stopped = Ref(fn() { true })
  let settled = Ref(false)
  let limits = @rows.row_input_acquisition_limits(acquisition)
  guard @local.start_installed_whole_source_read_rows(
      read,
      acquisition,
      self.transport.acquisition_label(occurrence),
      _ => settled.val,
      transport_limits.transfer_bytes,
      self.source.memory_bytes,
      expected_ledger=Some(ledger),
    )
    is Ok(run) &&
    @rows.begin_row_run_with_page_limits(
      run,
      limits.page,
      transport_limits.max_rows,
    )
    is Ok(_) &&
    @local.InstalledWholeSourceResponses::open(run, acquisition, () => {
      (stopped.val)()
    })
    is Ok(responses) else {
    return refused
  }

  let transport = self.transport.read(
    self.source,
    sql,
    run,
    responses,
    current,
    stopped,
    source_read=read,
    capacity~,
  )
  let result = { ..refused, close: stopped.val, stopped: transport.returned, }
  if transport.failure is Some(issue) {
    return { ..result, failure: registered_acquisition_refusal(issue), }
  }
  if responses.consume_observation() is Err(_) || !current() {
    return result
  }
  match transport.selected {
    NoResponseSelected => return result
    OrderedInput(_) => {
      settled.val = true
      if transport.finish_ordered_query(run, acquisition, request) is Err(_) ||
        !current() {
        return result
      }
    }
    WholeInput(fallback) => {
      if fallback is OrderedFallback(steps, stopped_by) &&
        @local.retain_installed_source_order_fallback(
          read, run, steps, stopped_by,
        )
        is Err(_) {
        return result
      }
      if @rows.finish_row_run(run) is Err(_) {
        return result
      }
      settled.val = true
      if @rows.begin_row_capture(run) is Err(_) {
        return result
      }
      while true {
        match @rows.advance_row_capture(run, 64) {
          Ok((true, _)) => break
          Ok((false, _)) if yield_turn() && current() => ()
          _ => return result
        }
      }
    }
  }
  guard @local.capture_installed_whole_source_read(read) is Ok(capture) else {
    return result
  }
  { ..result, capture: Some(capture), }
}

///|
fn resident_whole_source_physical(
  settings : NativeLocalResidentSourceSettings,
  cooperative : @resident.ResidentCooperativeSourceRead?,
) -> Result[@resident.ResidentSourcePhysical, NativeLocalFilePreparationIssue] {
  match cooperative {
    Some(read) => Ok(@resident.Cooperative(read))
    None => {
      guard (settings.source_engine.load)(settings.compute.library)
        is Some(physical) else {
        return Err(Installation)
      }
      Ok(physical)
    }
  }
}

///|
priv struct NativeLocalRegisteredWholePlan {
  port : NativeRegisteredInput
  binding : NativeLocalResidentSourceBinding
  input : NativeRelationFileWholeSource
  contracts : @local.ClientInstalledSequenceContracts
  width : Int32
  transfer_bytes : Int64
  demand : @resident.ResidentSourceInstallationDemand
}

///|
fn NativeLocalRegisteredWholePlan::bind(
  self : Self,
) -> Result[NativeRelationFileWholeSource, NativeLocalFilePreparationIssue] {
  let open = match self.port.access {
    OpenRegisteredSource(open) => open
    RestoreRegisteredSource => return Ok(self.input)
    InspectRegisteredSource => return Err(Selection)
  }
  let (physical, root) = match open() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (_, fragment, _) = @local.installed_sequence_bodies(self.contracts)
  guard fragment is Some(fragment) else { return Err(MissingQueryContracts) }
  let settings = self.port.original.settings
  let acquisition = @local.installed_whole_source_acquisition(
    self.input.capacity,
  )
  let binding : NativeLocalResidentWholeSource = {
    source: self.binding.physical_source(settings, physical, root, fragment),
    transport: settings.compute.whole_transport(
      @rows.row_input_acquisition_limits(acquisition).max_rows,
      self.transfer_bytes,
      self.width,
    ),
  }
  let site = installed_engine_source(self.binding, input => {
    binding.read(self.input.capacity, input)
  })
  Ok({ ..self.input, read: Some(site.read), })
}

///|
fn prepare_resident_whole_plan(
  prepared : @host.PreparedClientProgram,
  port : NativeRegisteredInput,
  source : NativeLocalResidentSourceBinding,
  original : @sourceviews.SourceAcquisition,
  contracts : @local.ClientInstalledSequenceContracts,
  input_only~ : Bool,
  serialization~ : @host.ClientSerializationPlanGraph?,
) -> Result[NativeLocalRegisteredWholePlan, NativeLocalFilePreparationIssue] {
  let settings = port.original.settings
  let limits = settings.compute.whole_input_limits(
    settings.ledger.transfer_bytes,
  )
  let capacity = match
    @local.prepare_installed_materialized_catalog_capacity(
      prepared,
      original,
      contracts,
      settings.source_engine.registration,
      limits.max_rows,
      limits.page,
      input_only~,
      serialization~,
    ) {
    Err(issue) => return Err(WholeCapacity(issue))
    Ok(capacity) => capacity
  }
  let acquisition = @local.installed_whole_source_acquisition(capacity)
  let width = @schema.field_count(
    @rows.row_input_acquisition_schema(acquisition),
  )
  guard width > 0 else { return Err(Capacity) }
  let (retained_bytes, execution_bytes) = @local.installed_whole_source_capacity_bytes(
    capacity,
  )
  Ok({
    port,
    binding: source,
    contracts,
    width,
    input: {
      source_ref: source.source_ref,
      contract_cid: source.source_contract_cid,
      declaration: None,
      authority: None,
      capacity,
      provider: None,
      read: None,
    },
    transfer_bytes: limits.transfer_bytes,
    demand: {
      source_ref: source.source_ref,
      source_contract_cid: source.source_contract_cid,
      limits: settings.ledger,
      retained_bytes,
      execution_bytes,
      scratch_bytes: source.memory_bytes,
    },
  })
}
