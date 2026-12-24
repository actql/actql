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
) -> Result[ClientDuckDBCaptureCapacity, ClientDuckDBAcquisitionIssue] {
  match
    prepare_client_duckdb_acquisition_parts(
      requirement, database_schema, table, query_contract_body, evidence_contract_body,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let width = checked_query_transport_width(requirement)
  guard @duckdb_host.prepared_native_capacity(
      client_duckdb_native_limits(width),
    )
    is Some(native) else {
    return Err(Preparation)
  }
  guard @duckdb_host.prepared_broad_capacity(
      requirement,
      client_duckdb_broad_limits(width),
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
pub fn client_duckdb_capture_capacity_values(
  capacity : ClientDuckDBCaptureCapacity,
) -> Array[Int64] {
  [capacity.retained_bytes, capacity.execution_bytes]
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
  selected : @duckdb_host.CaptureConfiguration,
) -> Bool {
  duckdb_capture_capacity_accepts(
    envelope.requirement,
    envelope.retained_bytes,
    envelope.execution_bytes,
    selected,
  )
}

///|
/// The installed Plan retains this original envelope; borrowing it must not
/// recalculate a pending quote or turn a Row capacity into a DuckDB capacity.
pub fn installed_duckdb_capture_capacity_accepts(
  envelope : ClientInstalledCaptureCapacity,
  selected : @duckdb_host.CaptureConfiguration,
) -> Bool {
  !envelope.original_input &&
  envelope.acquisition is None &&
  envelope.provider is None &&
  duckdb_capture_capacity_accepts(
    envelope.requirement,
    envelope.retained_bytes,
    envelope.execution_bytes,
    selected,
  )
}

///|
fn duckdb_capture_capacity_accepts(
  requirement : @planning.QueryRequirement,
  retained_bytes : Int64,
  execution_bytes : Int64,
  selected : @duckdb_host.CaptureConfiguration,
) -> Bool {
  if @planning.query_requirement_cid(requirement) !=
    @planning.query_requirement_cid(
      @duckdb_host.configured_capture_requirement(selected),
    ) {
    return false
  }
  guard @duckdb_host.configured_capture_capacity(selected) is Some(capacity) else {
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
  let declared = @builtin.duckdb_source_compute_capability
  guard @connector.prepare_capability_registry([declared], 1, 6) is Ok(registry) &&
    @connector.capability_registration_for_key(registry, declared.name)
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
  limits? : @duckdb_host.NativeHostLimits,
) -> Result[@duckdb_host.NativeHostConfiguration, ClientDuckDBAcquisitionIssue] {
  let (contracts, preparation, registry, registration) = match
    prepare_client_duckdb_acquisition_parts(
      requirement, database_schema, table, query_contract_body, evidence_contract_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @duckdb_host.prepare_native_source_evidence_context(requirement)
    is Ok(context) &&
    @duckdb_host.source_evidence_context_supports(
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
  limits? : @duckdb_host.NativeHostLimits,
) -> @duckdb_host.NativeHostConfiguration {
  let limits = limits.unwrap_or_else(() => {
    client_duckdb_native_limits(checked_query_transport_width(requirement))
  })
  @duckdb_host.configure_native_host(
    contracts, requirement, choice, candidate, limits,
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
    query_source_capture_schema_columns(requirement).unwrap_or(0),
  )
}

///|
fn client_duckdb_receipt_nodes() -> Int32 {
  // Both physical receivers cumulatively charge nodes for every typed cell.
  // Queries admit a nonempty result schema, so this also bounds row indexes.
  1000
}

///|
fn client_duckdb_received_wire_bytes() -> Int32 {
  100000
}

///|
fn client_duckdb_native_limits(width : Int32) -> @duckdb_host.NativeHostLimits {
  let receipt_nodes = client_duckdb_receipt_nodes()
  let received_wire_bytes = client_duckdb_received_wire_bytes()
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_work: 100000,
    max_bytes: received_wire_bytes,
    max_nodes: 10000,
    max_depth: 100,
  }
  {
    physical: {
      max_rows: receipt_nodes,
      max_cells: 1000,
      max_nodes: receipt_nodes,
      max_text_bytes: 10000,
    },
    metadata_work: 10000,
    measurement,
    completion: {
      receipts: {
        max_columns: width,
        max_order_work: 10000,
        max_bytes: 100000,
        max_nodes: 10000,
        max_depth: 100,
      },
      max_received_rows: receipt_nodes,
      max_received_bytes: received_wire_bytes,
      max_retained_wire_bytes: 100000,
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
    retention: {
      max_nodes: 10000,
      max_text_bytes: 100000,
      max_depth: 100,
      max_work: 1000000,
    },
    output_rows: receipt_nodes,
    output_entries: 100,
    output_name_bytes: 10000,
    transport: {
      max_bytes: received_wire_bytes,
      max_nodes: 10000,
      max_columns: width,
      max_rows: receipt_nodes,
      max_text_bytes: 100000,
    },
  }
}

///|
/// Prepare the existing bounded broad-receipt realization before any I/O.
/// This is selection material, not an execution-time retry or read grant.
pub fn prepare_client_duckdb_broad_acquisition(
  requirement : @planning.QueryRequirement,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
) -> Result[@duckdb_host.BroadHostConfiguration, ClientDuckDBAcquisitionIssue] {
  guard @duckdb_host.prepare_native_source_evidence_context(requirement)
    is Ok(context) &&
    @duckdb_host.source_evidence_context_supports(
      context,
      @planning.query_evidence_contract_identity(),
    ) else {
    return Err(InvalidContracts)
  }
  let (contracts, preparation, registry, registration) = match
    prepare_client_duckdb_acquisition_parts(
      requirement, database_schema, table, query_contract_body, evidence_contract_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let candidate = match
    @duckdb_query.duckdb_broad_candidate(
      registration,
      preparation,
      [{ work_slots: [0, 1, 2, 3, 4, 5, 6, 7], milliseconds: None, }],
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
  Ok(configure_client_duckdb_broad(requirement, contracts, choice, candidate))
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
) -> @duckdb_host.BroadHostConfiguration {
  @duckdb_host.configure_broad_host(
    contracts,
    requirement,
    choice,
    candidate,
    client_duckdb_broad_limits(checked_query_transport_width(requirement)),
  )
}

///|
fn client_duckdb_broad_limits(width : Int32) -> @duckdb_host.BroadHostLimits {
  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 100000,
    max_depth: 100,
    max_work: 1000000,
  }
  let receipt_nodes = client_duckdb_receipt_nodes()
  let received_wire_bytes = client_duckdb_received_wire_bytes()
  {
    physical: {
      max_rows: receipt_nodes,
      max_cells: 1000,
      max_nodes: receipt_nodes,
      max_text_bytes: 10000,
    },
    metadata_work: 10000,
    retention: values,
    completion: {
      execution: {
        rows: {
          max_rows: receipt_nodes,
          metadata_entries: 10000,
          retained_entries: 10000,
          operation_entries: 10000,
          input_values: values,
          output_values: values,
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
        received_wire_bytes,
        retained_wire_bytes: 100000,
        measurement: {
          max_columns: width,
          max_order_work: 10000,
          max_bytes: 100000,
          max_nodes: 10000,
          max_depth: 100,
        },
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
    transport: {
      max_bytes: received_wire_bytes,
      max_nodes: 10000,
      max_columns: width,
      max_rows: receipt_nodes,
      max_text_bytes: 100000,
    },
  }
}
