///|
pub let duckdb_source_compute_capability : @connector.CapabilityDescription = {
  name: "duckdb",
  acquisition: true,
  fixed_compute: true,
  effect: false,
}

///|
pub(all) enum ClientDuckDBAcquisitionIssue {
  InvalidSource
  InvalidContracts
  Preparation
  Registration
  Candidate
  Selection
  Deferred
  NoCandidates
}

///|
/// A checked pending-source budget, independent of AcquisitionChoice. The
/// componentwise maximum covers both installed realizations, while
/// the opaque owner binds the budget to the original checked requirement.
struct ClientDuckDBCaptureCapacity {
  requirement : @planning.QueryRequirement
  retained_bytes : Int64
  execution_bytes : Int64
}

///|
/// Prepare capacity before read approval without choosing Native or Broad.
/// Both installed realizations are bounded conservatively, including paths
/// the later selector may exclude. No estimate, preference, candidate choice,
/// permit or read is manufactured, and eligibility remains the selector's job.
pub fn prepare_client_duckdb_capture_capacity(
  requirement : @planning.QueryRequirement,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
  receive~ : ClientQueryReceiveLimits,
) -> Result[ClientDuckDBCaptureCapacity, ClientDuckDBAcquisitionIssue] {
  match
    prepare_client_duckdb_acquisition_parts(
      requirement, database_schema, table, query_contract_body, evidence_contract_body,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let width = checked_query_transport_width(requirement)
  guard prepared_native_capacity(client_duckdb_native_limits(width, receive~))
    is Some(native) else {
    return Err(Preparation)
  }
  guard prepared_broad_capacity(
      requirement,
      client_duckdb_broad_limits(width, receive~),
    )
    is Some(broad) else {
    return Err(Preparation)
  }
  let retained_bytes = if native.retained_bytes > broad.retained_bytes {
    native.retained_bytes
  } else {
    broad.retained_bytes
  }
  let execution_bytes = if native.execution_bytes > broad.execution_bytes {
    native.execution_bytes
  } else {
    broad.execution_bytes
  }
  Ok({ requirement, retained_bytes, execution_bytes, })
}

///|
pub fn client_duckdb_capture_capacity_parts(
  capacity : ClientDuckDBCaptureCapacity,
) -> (@planning.QueryRequirement, Int64, Int64) {
  (capacity.requirement, capacity.retained_bytes, capacity.execution_bytes)
}

///|
pub fn client_duckdb_capture_capacity_size(
  capacity : ClientDuckDBCaptureCapacity,
) -> (Int64, Int64) {
  (capacity.retained_bytes, capacity.execution_bytes)
}

///|
pub fn client_duckdb_capture_capacity_values(
  capacity : ClientDuckDBCaptureCapacity,
) -> Array[Int64] {
  let (retained, execution) = client_duckdb_capture_capacity_size(capacity)
  [retained, execution]
}

///|
/// Requirement identity is a capacity/custody binding, never read authority.
pub fn client_duckdb_capture_capacity_matches_requirement(
  capacity : ClientDuckDBCaptureCapacity,
  requirement : @planning.QueryRequirement,
) -> Bool {
  @planning.query_requirement_cid(capacity.requirement) ==
  @planning.query_requirement_cid(requirement)
}

///|
/// Before an approved read starts, check its real selected configuration
/// against the pending budget already used by the shared Run ledger.
pub fn client_duckdb_capture_capacity_accepts(
  envelope : ClientDuckDBCaptureCapacity,
  selected : CaptureConfiguration,
) -> Bool {
  duckdb_capture_capacity_accepts(
    envelope.requirement,
    envelope.retained_bytes,
    envelope.execution_bytes,
    selected,
  )
}

///|
pub fn duckdb_capture_capacity_accepts(
  requirement : @planning.QueryRequirement,
  retained_bytes : Int64,
  execution_bytes : Int64,
  selected : CaptureConfiguration,
) -> Bool {
  if @planning.query_requirement_cid(requirement) !=
    @planning.query_requirement_cid(configured_capture_requirement(selected)) {
    return false
  }
  guard configured_capture_capacity(selected) is Some(capacity) else {
    return false
  }
  capacity.retained_bytes >= 0L &&
  capacity.execution_bytes >= 0L &&
  capacity.retained_bytes <= retained_bytes &&
  capacity.execution_bytes <= execution_bytes
}

///|
/// Bind one checked source requirement to the installed DuckDB realization.
/// This single-candidate API has exactly one implementation; its explicit singleton Host
/// preference needs no duration estimate and makes no cheapest-route claim.
/// The trusted Host supplies the physical table and file grant separately;
/// Program text cannot select a local file or replace evidence contracts.
fn prepare_client_duckdb_acquisition_parts(
  requirement : @planning.QueryRequirement,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
  admitted? : @planning.QueryEvidenceContracts,
) -> Result[
  (
    @planning.QueryEvidenceContracts,
    @duckdb_query.DuckDBQueryPreparation,
    @connector.CapabilityRegistry,
    @connector.CapabilityRegistration,
  ),
  ClientDuckDBAcquisitionIssue,
] {
  if database_schema.is_empty() || table.is_empty() {
    return Err(InvalidSource)
  }
  let contracts = match admitted {
    Some(contracts) => contracts
    None => {
      let query_contract = @identity.from_json(
        @json.parse(query_contract_body),
        10000,
        100,
        100000,
      ) catch {
        _ => return Err(InvalidContracts)
      }
      let evidence_contract = @identity.from_json(
        @json.parse(evidence_contract_body),
        10000,
        100,
        100000,
      ) catch {
        _ => return Err(InvalidContracts)
      }
      match
        @planning.admit_query_evidence_contracts(
          query_contract,
          evidence_contract,
          { max_bytes: 100000, max_nodes: 10000, max_depth: 100, },
        ) {
        Ok(value) => value
        Err(_) => return Err(InvalidContracts)
      }
    }
  }
  let preparation = match
    @duckdb_query.prepare_duckdb_query(
      requirement,
      database_schema,
      table,
      checked_query_transport_width(requirement),
      {
        max_entries: 100,
        max_sql_bytes: 10000,
        expressions: {
          max_nodes: 1000,
          max_work: 10000,
          max_depth: 100,
          max_literal_nodes: 1000,
          max_literal_text_bytes: 10000,
        },
      },
    ) {
    Ok(value) => value
    Err(_) => return Err(Preparation)
  }
  guard @connector.prepare_capability_registry(
      [duckdb_source_compute_capability],
      1,
      6,
    )
    is Ok(registry) &&
    @connector.capability_registration_for_key(
      registry,
      duckdb_source_compute_capability.name,
    )
    is Some(registration) else {
    return Err(Registration)
  }
  Ok((contracts, preparation, registry, registration))
}

///|
/// Trusted Host limits bound the same installed receiver and its declared
/// capacity. They grant no Source authority and are enforced on actual evidence;
/// callers must reserve the selected configuration before physical acquisition.
pub fn prepare_client_duckdb_acquisition(
  requirement : @planning.QueryRequirement,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
  limits? : NativeHostLimits,
  receive~ : ClientQueryReceiveLimits,
) -> Result[NativeHostConfiguration, ClientDuckDBAcquisitionIssue] {
  let (contracts, preparation, registry, registration) = match
    prepare_client_duckdb_acquisition_parts(
      requirement, database_schema, table, query_contract_body, evidence_contract_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard prepare_native_source_evidence_context(requirement) is Ok(context) &&
    source_evidence_context_supports(
      context,
      @planning.query_evidence_contract_identity(),
    ) else {
    return Err(Candidate)
  }
  let candidate = match
    @duckdb_query.duckdb_native_candidate(
      registration,
      preparation,
      [{ work_slots: [0, 1, 2, 3, 4, 5, 6], milliseconds: None, }],
      { transfer_bytes: None, retained_bytes: None, money_units: None, },
      100,
    ) {
    Ok(value) => value
    Err(_) => return Err(Candidate)
  }
  guard @planning.choose_acquisition_candidate(
      registry,
      requirement,
      [@planning.prepared_acquisition_candidate(candidate)],
      Some([0]),
      100,
    )
    is Ok(@planning.Proposed(choice)) else {
    return Err(Selection)
  }
  Ok(
    configure_client_duckdb_native(
      requirement,
      contracts,
      choice,
      candidate,
      limits?,
      receive~,
    ),
  )
}

///|
fn configure_client_duckdb_native(
  requirement : @planning.QueryRequirement,
  contracts : @planning.QueryEvidenceContracts,
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement],
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBNativePreparation,
  ],
  limits? : NativeHostLimits,
  receive~ : ClientQueryReceiveLimits,
) -> NativeHostConfiguration {
  let limits = limits.unwrap_or_else(() => {
    client_duckdb_native_limits(
      checked_query_transport_width(requirement),
      receive~,
    )
  })
  configure_native_host(contracts, requirement, choice, candidate, limits)
}

///|
/// Quote the same native receiver against the checked acquisition width.
/// Compound work can preserve its own capture limits around this receiver.
pub fn ClientQueryReceiveLimits::native_acquisition_limits(
  self : Self,
  requirement : @planning.QueryRequirement,
) -> NativeHostLimits {
  client_duckdb_native_limits(
    checked_query_transport_width(requirement),
    receive=self,
  )
}

///|
fn checked_query_transport_width(
  requirement : @planning.QueryRequirement,
) -> Int32 {
  let sequence = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  let input = @lower.preparation_input_schema(
      @lower.bound_preparation(@query.query_sequence_owner(sequence)),
      0,
    )
    .map(@schema.field_count)
    .unwrap_or(0)
  Int32::max(
    input,
    @planning.query_source_capture_schema_columns(requirement).unwrap_or(0),
  )
}

///|
/// The selected Source supplies the limits for both acquisition receivers.
/// Transport bounds describe one frame; physical limits charge the whole receipt.
pub(all) struct ClientQueryReceiveLimits {
  max_rows : Int32
  physical : @duckdb.PhysicalResultLimits
  transport : @duckdb.TransportFrameBudget
  received_bytes : Int32
  receipt_nodes : Int32
  retention : @execution.ValueLimits
}

///|
/// The output requirement and receipt share the selected Source's limits.
/// The receipt still counts every physical row and cell before projection.
pub fn ClientQueryReceiveLimits::from_source(
  output_rows : Int32,
  physical : @duckdb.PhysicalResultLimits,
  transport : @duckdb.TransportFrameBudget,
  retention : @execution.ValueLimits,
) -> Self {
  {
    max_rows: Int32::min(output_rows, physical.max_rows),
    physical,
    transport,
    received_bytes: transport.max_bytes,
    receipt_nodes: transport.max_nodes,
    retention,
  }
}

///|
/// Carry the installed Node driver's cumulative and batched limits through
/// the same receipt owner. A frame's node bound follows its column arrays
/// and scalar cells. The receipt counts the complete row representation.
pub fn ClientQueryReceiveLimits::from_node_source(
  rows : Int32,
  cells : Int32,
  bytes : Int32,
  columns : Int32,
  frame_rows : Int32,
  frame_bytes : Int32,
) -> Self {
  let node_count = value => Int64::min(value, 2147483647L).to_int()
  let frame_rows = Int32::min(rows, frame_rows)
  let frame_bytes = Int32::min(bytes, frame_bytes)
  let frame_cells = Int64::min(
    cells.to_int64(),
    frame_rows.to_int64() * columns.to_int64(),
  )
  {
    max_rows: rows,
    physical: {
      max_rows: rows,
      max_cells: cells,
      max_nodes: cells,
      max_text_bytes: bytes,
    },
    transport: {
      max_bytes: frame_bytes,
      max_nodes: node_count(1L + columns.to_int64() + frame_cells),
      max_rows: frame_rows,
      max_text_bytes: frame_bytes,
    },
    received_bytes: bytes,
    receipt_nodes: node_count(1L + rows.to_int64() + cells.to_int64()),
    retention: {
      max_nodes: cells,
      max_text_bytes: bytes,
      max_depth: 100,
      max_work: 1000000,
    },
  }
}

///|
fn ClientQueryReceiveLimits::row_wire(
  self : Self,
  width : Int32,
) -> @execution.RowWireLimits {
  {
    max_columns: width,
    max_order_work: 10000,
    max_bytes: self.received_bytes,
    max_nodes: self.receipt_nodes,
    max_depth: 100,
  }
}

///|
fn client_duckdb_native_limits(
  width : Int32,
  receive~ : ClientQueryReceiveLimits,
) -> NativeHostLimits {
  let wire = receive.row_wire(width)
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: wire.max_bytes,
    max_nodes: wire.max_nodes,
    max_depth: 100,
  }
  {
    physical: receive.physical,
    metadata_work: 10000,
    measurement,
    completion: {
      receipts: wire,
      max_received_rows: receive.physical.max_rows,
      max_received_bytes: wire.max_bytes,
      max_retained_wire_bytes: wire.max_bytes,
      records: {
        max_work: 1000000,
        max_fields: 100,
        max_parameters: 100,
        max_bytes: 1000000,
        max_nodes: 100000,
        max_depth: 100,
      },
      capture: { max_bytes: 1000000, max_nodes: 100000, max_depth: 100, },
    },
    retention: receive.retention,
    output_rows: receive.max_rows,
    output_entries: 100,
    output_name_bytes: 10000,
    transport: receive.transport.for_width(width),
  }
}

///|
fn configure_client_duckdb_broad(
  requirement : @planning.QueryRequirement,
  contracts : @planning.QueryEvidenceContracts,
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement],
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBQueryPreparation,
  ],
  receive~ : ClientQueryReceiveLimits,
) -> BroadHostConfiguration {
  configure_broad_host(
    contracts,
    requirement,
    choice,
    candidate,
    client_duckdb_broad_limits(
      checked_query_transport_width(requirement),
      receive~,
    ),
  )
}

///|
fn client_duckdb_broad_limits(
  width : Int32,
  receive~ : ClientQueryReceiveLimits,
) -> BroadHostLimits {
  let wire = receive.row_wire(width)
  {
    physical: receive.physical,
    metadata_work: 10000,
    retention: receive.retention,
    completion: {
      execution: {
        rows: {
          // The residual imports the whole receipt before applying the checked
          // QueryRequirement output guard.
          max_rows: receive.physical.max_rows,
          metadata_entries: 10000,
          retained_entries: 10000,
          operation_entries: 10000,
          input_values: receive.retention,
          output_values: receive.retention,
        },
        max_work: 1000000,
        max_frames: 10000,
      },
      guards: {
        max_work: 100000,
        max_bytes: 100000,
        max_nodes: 10000,
        max_depth: 100,
      },
      retention: {
        received_wire_bytes: wire.max_bytes,
        retained_wire_bytes: wire.max_bytes,
        measurement: wire,
      },
      records: {
        max_work: 1000000,
        max_fields: 100,
        max_parameters: 100,
        max_bytes: 1000000,
        max_nodes: 100000,
        max_depth: 100,
      },
      capture: { max_bytes: 1000000, max_nodes: 100000, max_depth: 100, },
    },
    transport: receive.transport.for_width(width),
  }
}
