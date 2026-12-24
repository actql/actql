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
          @local.accept_installed_duckdb_whole_source_page(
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
    return { ..result, failure: Some(DuckDB(issue)), }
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
pub enum NativeLocalResidentRequestIssue {
  QueryPlan(
    @local.ClientRequestCapturePlanIssue,
    NativeLocalResidentCaptureSelectionIssue?,
  )
  WholePlan(NativeLocalFilePreparationIssue)
  WholeInstallationCapacity(@resources.LedgerIssue)
}

///|
/// Use the existing Source selector under the submitted Request before either
/// plan is compiled. A failed Query never falls through to a Whole read.
pub fn[I] NativeLocalFileRun::prepare_resident_request(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  installed : NativeLocalResidentSourceSettingsOriginal,
  root : String,
  assets : @host.ClientLocalProductAssets,
  cooperative~ : @resident.ResidentCooperativeSourceRead? = None,
) -> Result[Unit, NativeLocalResidentRequestIssue] {
  let settings = installed.settings
  let contracts = settings.installed_contracts
  match
    @local.prepare_request_native_file_source_inputs(
      parent,
      input,
      request,
      None,
    ) {
    Err(issue) => Err(WholePlan(FileInputs(issue)))
    Ok(MissingQueryContracts(_)) =>
      prepare_native_local_resident_capture_module(
        parent,
        input,
        prepared,
        request,
        settings.sources.map(source => NativeLocalResidentSourceDeclaration::{
          source_ref: source.source_ref,
          source_contract_cid: source.source_contract_cid,
          database_schema: source.database_schema,
          table: source.table,
          memory_bytes: source.memory_bytes,
          ledger: settings.ledger,
          installed_duckdb_planning: source.acquisition_planning.map(planning => {
            (root + "/" + source.database_file, planning)
          }),
        }),
        contracts,
        settings.query_contract_body,
        settings.evidence_contract_body,
      ).map_err(issue => QueryPlan(issue.0, issue.1))
    Ok(WholeSourceInputs(_, originals)) =>
      resident_whole_source_physical(settings, cooperative)
      .map_err(issue => WholePlan(issue))
      .bind(physical => {
        self.prepare_resident_whole_inputs(
          parent, input, prepared, request, settings, physical, root, originals,
          assets, contracts,
        )
      })
    Ok(QuerySourceInputs(_, _)) => Err(WholePlan(Selection))
  }
}

///|
fn resident_whole_source_physical(
  settings : NativeLocalResidentSourceSettings,
  cooperative : @resident.ResidentCooperativeSourceRead?,
) -> Result[@resident.ResidentSourcePhysical, NativeLocalFilePreparationIssue] {
  match cooperative {
    Some(read) => Ok(@resident.Cooperative(read))
    None =>
      @duckdb.load_library(settings.duckdb_library)
      .map(@resident.native_resident_source_physical)
      .map_err(_ => Installation)
  }
}

///|
fn[I] NativeLocalFileRun::prepare_resident_whole_inputs(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  settings : NativeLocalResidentSourceSettings,
  physical : @resident.ResidentSourcePhysical,
  root : String,
  originals : Array[@sourceviews.SourceAcquisition],
  assets : @host.ClientLocalProductAssets,
  contracts : @local.ClientInstalledSequenceContracts,
) -> Result[Unit, NativeLocalResidentRequestIssue] {
  try {
    let (sources, capacities, transfer, scratch) = match
      @local.collect_request_native_capture_inputs(parent, input, prepared, () => {
        prepare_resident_whole_inputs(
          prepared,
          settings,
          Some((physical, root)),
          originals,
          contracts,
          issue => WholePlan(issue),
          issue => WholeInstallationCapacity(issue),
        )
      }) {
      Ok(inputs) => inputs
      Err(@local.CaptureInputRead(issue)) => return Err(issue)
      Err(_) => return Err(WholePlan(InputOriginalUnavailable))
    }
    let (_, _, ordered) = @local.installed_sequence_bodies(contracts)
    let source_assets = {
      ..assets,
      values: settings.values_body,
      fragment: settings.fragment_contract_body,
      ordered,
    }
    prepare_native_installed_capture_module(
      parent,
      input,
      prepared,
      request,
      @local.CaptureWholeInputs(capacities),
      transfer,
      scratch,
      contracts,
      source_assets,
      true,
    )
    self.sources = Some(WholeSet(sources))
    Ok(())
  } catch {
    FilePreparationStop(issue) => Err(WholePlan(issue))
  }
}

///|
fn[Issue] prepare_resident_whole_inputs(
  prepared : @host.PreparedClientProgram,
  settings : NativeLocalResidentSourceSettings,
  physical : (@resident.ResidentSourcePhysical, String)?,
  originals : Array[@sourceviews.SourceAcquisition],
  contracts : @local.ClientInstalledSequenceContracts,
  refuse : (NativeLocalFilePreparationIssue) -> Issue,
  refuse_capacity : (@resources.LedgerIssue) -> Issue,
  input_only~ : Bool = false,
  serialization~ : @host.ClientSerializationPlanGraph? = None,
) -> Result[
  (
    Array[NativeRelationFileWholeSource],
    Array[@local.ClientInstalledWholeSourceCapacity],
    Array[Int64],
    Array[Int64],
  ),
  Issue,
] {
  let sources = []
  let capacities = []
  let transfer = []
  let scratch = []
  let demands : Array[@resident.ResidentSourceInstallationDemand] = []
  for original in originals {
    guard @planning.source_acquisition_evidence_facts(original) is Some(facts) &&
      settings.sources
      .iter()
      .find_first(source => {
        source.source_ref == facts.source_ref &&
        source.source_contract_cid == facts.source_contract_cid
      })
      is Some(source) else {
      return Err(refuse(Selection))
    }
    let (selected, bytes, demand) = match
      prepare_resident_whole_input(
        prepared,
        settings,
        source,
        physical,
        original,
        contracts,
        input_only~,
        serialization~,
      ) {
      Ok(selection) => selection
      Err(issue) => return Err(refuse(issue))
    }
    sources.push(selected)
    capacities.push(selected.capacity)
    transfer.push(bytes)
    scratch.push(demand.scratch_bytes)
    demands.push(demand)
  }
  @resident.check_resident_source_installation_limits(demands)
  .map_err(refuse_capacity)
  .map(_ => (sources, capacities, transfer, scratch))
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
    @local.prepare_installed_duckdb_whole_source_capacity(
      prepared,
      @sourceviews.WholeInputRoute(original),
      contracts,
      "duckdb",
      physical_limits.max_rows,
      frame.max_bytes,
      frame.max_nodes,
      @duckdb_adapter.transport_column_frame_depth(),
      frame.max_rows,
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
      physical_limits.max_rows,
      physical_limits.max_cells / width,
    ),
  }
  let port = match physical {
    Some((physical, root)) =>
      CatalogInput({
        source: source.physical_source(settings, physical, root),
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
