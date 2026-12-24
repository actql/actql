///|
/// Physical inputs selected from the adopted installation for one Whole slot.
pub struct NativeLocalResidentWholeSource {
  source : @resident.ResidentSourceConfiguration
  frame : @duckdb_adapter.TransportColumnLimits
  bounds : @duckdb_host.CooperativePhysicalBounds
  execution_bytes : Int64
  width : Int32
}

///|
async fn NativeLocalResidentWholeSource::read(
  self : Self,
  capacity : @local.ClientInstalledWholeSourceCapacity,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  occurrence : Int32,
  original : @local.ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  reads : Array[@local.ClientInstalledSourceRead],
  current : () -> Bool,
  yield_turn : async () -> Bool noraise,
) -> NativeLocalSiteReadOutcome noraise {
  let refused : NativeLocalSiteReadOutcome = {
    capture: None,
    close: () => true,
    stopped: true,
    failure: None,
  }
  guard @local.render_installed_catalog_source_sql(
      capacity,
      self.source.database_schema,
      self.source.table,
      self.bounds.max_sql_bytes,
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
      "duckdb-whole-" + occurrence.to_string(),
      _ => settled.val,
      self.bounds.transfer_bytes,
      self.execution_bytes,
      expected_ledger=Some(ledger),
    )
    is Ok(run) &&
    @rows.begin_row_run_with_page_limits(
      run,
      limits.page,
      self.bounds.result.max_rows,
    )
    is Ok(_) &&
    @local.InstalledWholeSourceResponses::open(run, acquisition, () => {
      (stopped.val)()
    })
    is Ok(responses) else {
    return refused
  }

  let physical = match self.source.physical {
    Native(operations) => operations.cooperative_read()
    Cooperative(read) => @source_native.cooperative_source_with_failures(read)
  }
  stopped.val = () => false
  let transport = physical(
    self.source.database_path,
    self.source.memory_bytes,
    self.frame,
    self.bounds,
    async fn(command) noraise {
      let mut fields : String? = None
      let accept = (columns : String, rows : Int32) => {
        guard fields is Some(header) else { return false }
        responses.accept(ticket => {
          @native_engine.accept_installed_duckdb_whole_source_page(
            run, acquisition, ticket, header, columns, rows,
          )
        })
        is Ok(_)
      }
      let statement : @duckdb_host.NativeSourceStatement = {
        sql,
        parameters: [],
        max_rows: self.bounds.result.max_rows,
      }
      if !command(
          statement,
          header => {
            fields = Some(header)
            true
          },
          (rows, columns) => accept(columns, rows),
        ) {
        return false
      }
      if responses.has_charge() {
        // Empty streams still owe one schema validation on the charged header.
        let empty_columns = Json::array(
          Array::make(self.width, Json::array([])),
        ).stringify()
        return accept(empty_columns, 0)
      }
      fields is Some(_)
    },
    current,
    {
      start: () => responses.start() is Ok(_),
      charge: bytes => responses.meter(bytes) is Ok(_),
    },
  )
  stopped.val = transport.closed
  let result = {
    ..refused,
    close: transport.closed,
    stopped: (transport.closed)(),
  }
  if @source_native.finish_cooperative_source_read(
      transport,
      None,
      current,
      returned=result.stopped,
    )
    is Err((issue, _)) {
    let failure = if issue.observed_row_limit() {
      NativeLocalSourceReadFailure::RowLimit(
        "The Source read exceeded its row limit",
      )
    } else {
      NativeLocalSourceReadFailure::SourceUnavailable
    }
    return { ..result, failure: Some(failure), }
  }
  if responses.consume_observation() is Err(_) ||
    @rows.finish_row_run(run) is Err(_) {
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
  {
    ..result,
    capture: @local.capture_installed_whole_source_read(read).to_option(),
  }
}

///|
fn resident_whole_source_physical(
  settings : NativeLocalResidentSourceSettings,
  cooperative : @resident.ResidentCooperativeSourceRead?,
) -> Result[@resident.ResidentSourcePhysical, NativeLocalFilePreparationIssue] {
  match cooperative {
    Some(read) => Ok(@resident.Cooperative(read))
    None => {
      guard @native_engine.installed_native_source_engine(
          settings.engine_registration,
        )
        is Some(load) &&
        load(settings.engine_library) is Some(physical) else {
        return Err(Installation)
      }
      Ok(physical)
    }
  }
}

///|
fn prepare_resident_whole_input(
  prepared : @host.PreparedClientProgram,
  settings : NativeLocalResidentSourceSettings,
  source : NativeLocalResidentSourceBinding,
  physical : (@resident.ResidentSourcePhysical, String)?,
  original : @sourceviews.SourceAcquisition,
  contracts : @local.ClientInstalledSequenceContracts,
  input_only~ : Bool = false,
  serialization~ : @host.ClientSerializationPlanGraph? = None,
) -> Result[
  (
    NativeRelationFileWholeSource,
    Int64,
    @resident.ResidentSourceInstallationDemand,
  ),
  NativeLocalFilePreparationIssue,
] {
  let frame = settings.dispatch.transport
  let physical_limits = settings.dispatch.native.physical
  // Use the installed physical limits. The standard accepted Row codec applies
  // its own prepared retention and schema bounds after each measured frame.
  let read_bytes = Int64::min(
    settings.transfer_bytes,
    settings.ledger.transfer_bytes,
  )
  let capacity = match
    @local.prepare_installed_materialized_catalog_capacity(
      prepared,
      original,
      contracts,
      settings.engine_registration,
      physical_limits.max_rows,
      {
        max_bytes: frame.max_bytes,
        max_nodes: frame.max_nodes,
        max_depth: @duckdb_adapter.transport_column_frame_depth(),
        max_rows: frame.max_rows,
      },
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
  let limits = {
    ..physical_limits,
    max_rows: Int32::min(
      @rows.row_input_acquisition_limits(acquisition).max_rows,
      physical_limits.max_cells / width,
    ),
  }
  let port = match physical {
    Some((physical, root)) => {
      let (_, fragment, _) = @local.installed_sequence_bodies(contracts)
      guard fragment is Some(fragment) else {
        return Err(MissingQueryContracts)
      }
      CatalogInput({
        source: source.physical_source(settings, physical, root, fragment),
        frame: frame.for_width(width),
        bounds: {
          result: limits,
          max_parameters: 0,
          max_sql_bytes: settings.imports.max_sql_bytes,
          transfer_bytes: read_bytes,
        },
        execution_bytes: source.memory_bytes,
        width,
      })
    }
    None => CapturedCatalogInput(source.source_ref, source.source_contract_cid)
  }
  let (retained_bytes, execution_bytes) = @local.installed_whole_source_capacity_bytes(
    capacity,
  )
  Ok(
    (
      { declaration: None, capacity, physical: port, },
      read_bytes,
      {
        source_ref: source.source_ref,
        source_contract_cid: source.source_contract_cid,
        limits: settings.ledger,
        retained_bytes,
        execution_bytes,
        scratch_bytes: source.memory_bytes,
      },
    ),
  )
}
