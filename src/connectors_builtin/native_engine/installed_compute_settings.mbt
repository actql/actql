///|
pub(all) suberror RegisteredNativeComputeSettingsIssue {
  InvalidInstallation
  InvalidLimits
}

///|
/// The registered engine owns its admitted limits and their physical interpretation.
pub struct RegisteredNativeComputeSettings {
  registration : String
  library : String
  priv dispatch : @dispatch.TaskDispatchLimits
  priv estimates : Array[@dispatch.DispatchEstimateProfile]
  priv search : @strategy.SearchLimits
  priv imports : @driver.NativeComputeImportLimits
  priv transfer_bytes : Int64
  priv execution_bytes : Int64
}

///|
fn source_setting(
  object : @decode.ObjectView,
  name : String,
) -> @decode.Cursor raise RegisteredNativeComputeSettingsIssue {
  @decode.lookup(object, name).unwrap_or_else(() => raise InvalidInstallation)
}

///|
fn source_object(
  object : @decode.ObjectView,
  name : String,
  keys : Array[String],
) -> @decode.ObjectView raise RegisteredNativeComputeSettingsIssue {
  @decode.closed_object(source_setting(object, name), keys).unwrap_or_else(() => {
    raise InvalidInstallation
  })
}

///|
fn source_integer(
  object : @decode.ObjectView,
  name : String,
  maximum~ : Int64 = 2147483647L,
) -> Int64 raise RegisteredNativeComputeSettingsIssue {
  guard @decode.safe_integer(source_setting(object, name)) is Ok(value) &&
    value >= 0L &&
    value <= maximum else {
    raise InvalidLimits
  }
  value
}

///|
fn source_count(
  object : @decode.ObjectView,
  name : String,
) -> Int32 raise RegisteredNativeComputeSettingsIssue {
  source_integer(object, name).to_int()
}

///|
fn source_bytes(
  object : @decode.ObjectView,
  name : String,
) -> Int64 raise RegisteredNativeComputeSettingsIssue {
  source_integer(object, name, maximum=536870912L)
}

///|
fn source_text(
  object : @decode.ObjectView,
  name : String,
) -> String raise RegisteredNativeComputeSettingsIssue {
  guard @decode.text(source_setting(object, name)) is Ok(value) &&
    !value.is_empty() else {
    raise InvalidInstallation
  }
  value
}

///|
fn source_cid(
  object : @decode.ObjectView,
  name : String,
) -> String raise RegisteredNativeComputeSettingsIssue {
  let value = source_text(object, name)
  guard @connector.valid_content_cid(value) else { raise InvalidInstallation }
  value
}

///|
fn source_value_limits(
  object : @decode.ObjectView,
) -> @execution.ValueLimits raise RegisteredNativeComputeSettingsIssue {
  {
    max_nodes: source_count(object, "max_nodes"),
    max_text_bytes: source_count(object, "max_text_bytes"),
    max_depth: source_count(object, "max_depth"),
    max_work: source_count(object, "max_work"),
  }
}

///|
fn source_rates(
  cursor : @decode.Cursor,
) -> Array[@cost.WorkRate] raise RegisteredNativeComputeSettingsIssue {
  guard @decode.elements(cursor) is Ok(elements) else {
    raise InvalidInstallation
  }
  elements.map(element => {
    let object = @decode.closed_object(element, [
      "work_slots", "fixed_ms", "per_row_ms", "per_wire_byte_ms", "per_pair_ms",
    ]).unwrap_or_else(() => raise InvalidInstallation)
    guard @decode.elements(source_setting(object, "work_slots")) is Ok(slots) &&
      slots.length() <= 8 else {
      raise InvalidInstallation
    }
    let numbers : Array[Int32] = []
    for slot in slots {
      guard @decode.safe_integer(slot) is Ok(value) &&
        value >= 0L &&
        value < 8L &&
        !numbers.contains(value.to_int()) else {
        raise InvalidInstallation
      }
      numbers.push(value.to_int())
    }
    let coefficient = fn(
      name : String,
    ) -> Int64? raise RegisteredNativeComputeSettingsIssue {
      match @decode.lookup(object, name) {
        None => None
        Some(value) if @decode.is_null(value) => None
        Some(_) => Some(source_integer(object, name, maximum=9007199254740991L))
      }
    }
    {
      work_slots: numbers,
      fixed_ms: coefficient("fixed_ms"),
      per_row_ms: coefficient("per_row_ms"),
      per_wire_byte_ms: coefficient("per_wire_byte_ms"),
      per_pair_ms: coefficient("per_pair_ms"),
    }
  })
}

///|
fn source_dispatch_limits(
  object : @decode.ObjectView,
) -> @dispatch.TaskDispatchLimits raise RegisteredNativeComputeSettingsIssue {
  let capacity = source_object(object, "capacity", [
    "contract_cid", "max_rows", "max_value_bytes",
  ])
  let execution = source_object(object, "local_execution", [
    "rows", "max_work", "max_frames",
  ])
  let rows = source_object(execution, "rows", [
    "max_rows", "metadata_entries", "retained_entries", "operation_entries", "input_values",
    "output_values",
  ])
  let value_keys = ["max_nodes", "max_text_bytes", "max_depth", "max_work"]
  let guards = source_object(object, "guards", [
    "max_work", "max_bytes", "max_nodes", "max_depth",
  ])
  let query = source_object(object, "native_query", [
    "max_entries", "max_sql_bytes", "expressions",
  ])
  let expressions = source_object(query, "expressions", [
    "max_nodes", "max_work", "max_depth", "max_literal_nodes", "max_literal_text_bytes",
  ])
  let join = source_object(object, "join_validation", [
    "max_rows", "max_work", "max_entries",
  ])
  let native = source_object(object, "native", [
    "values", "demand", "physical", "retention", "metadata_work", "completion_entries",
    "completion_name_bytes",
  ])
  let wire_keys = ["max_work", "max_bytes", "max_nodes", "max_depth"]
  let values = source_object(native, "values", wire_keys)
  let demand = source_object(native, "demand", wire_keys)
  let physical = source_object(native, "physical", [
    "max_rows", "max_cells", "max_nodes", "max_text_bytes",
  ])
  let transport = source_object(object, "transport", [
    "max_bytes", "max_nodes", "max_rows", "max_text_bytes",
  ])
  {
    input_entries: source_count(object, "input_entries"),
    input_name_bytes: source_count(object, "input_name_bytes"),
    candidate_work: source_count(object, "candidate_work"),
    capacity: {
      contract_cid: source_cid(capacity, "contract_cid"),
      max_rows: source_count(capacity, "max_rows"),
      max_value_bytes: source_count(capacity, "max_value_bytes"),
      common_fragment: None,
    },
    local_execution: {
      rows: {
        max_rows: source_count(rows, "max_rows"),
        metadata_entries: source_count(rows, "metadata_entries"),
        retained_entries: source_count(rows, "retained_entries"),
        operation_entries: source_count(rows, "operation_entries"),
        input_values: source_value_limits(
          source_object(rows, "input_values", value_keys),
        ),
        output_values: source_value_limits(
          source_object(rows, "output_values", value_keys),
        ),
      },
      max_work: source_count(execution, "max_work"),
      max_frames: source_count(execution, "max_frames"),
    },
    guards: {
      max_work: source_count(guards, "max_work"),
      max_bytes: source_count(guards, "max_bytes"),
      max_nodes: source_count(guards, "max_nodes"),
      max_depth: source_count(guards, "max_depth"),
    },
    native_query: {
      max_entries: source_count(query, "max_entries"),
      max_sql_bytes: source_count(query, "max_sql_bytes"),
      expressions: {
        max_nodes: source_count(expressions, "max_nodes"),
        max_work: source_count(expressions, "max_work"),
        max_depth: source_count(expressions, "max_depth"),
        max_literal_nodes: source_count(expressions, "max_literal_nodes"),
        max_literal_text_bytes: source_count(
          expressions, "max_literal_text_bytes",
        ),
      },
    },
    join_validation: {
      max_rows: source_count(join, "max_rows"),
      max_work: source_count(join, "max_work"),
      max_entries: source_count(join, "max_entries"),
    },
    native: {
      values: {
        max_work: source_count(values, "max_work"),
        max_bytes: source_count(values, "max_bytes"),
        max_nodes: source_count(values, "max_nodes"),
        max_depth: source_count(values, "max_depth"),
      },
      demand: {
        max_work: source_count(demand, "max_work"),
        max_bytes: source_count(demand, "max_bytes"),
        max_nodes: source_count(demand, "max_nodes"),
        max_depth: source_count(demand, "max_depth"),
      },
      physical: {
        max_rows: source_count(physical, "max_rows"),
        max_cells: source_count(physical, "max_cells"),
        max_nodes: source_count(physical, "max_nodes"),
        max_text_bytes: source_count(physical, "max_text_bytes"),
      },
      retention: source_value_limits(
        source_object(native, "retention", value_keys),
      ),
      metadata_work: source_count(native, "metadata_work"),
      completion_entries: source_count(native, "completion_entries"),
      completion_name_bytes: source_count(native, "completion_name_bytes"),
    },
    transport: {
      max_bytes: source_count(transport, "max_bytes"),
      max_nodes: source_count(transport, "max_nodes"),
      max_rows: source_count(transport, "max_rows"),
      max_text_bytes: source_count(transport, "max_text_bytes"),
    },
  }
}

///|
pub fn read_registered_native_compute_settings(
  source : @decode.ObjectView,
  registration : String,
  library : String,
  planning_work : Int32,
) -> RegisteredNativeComputeSettings raise RegisteredNativeComputeSettingsIssue {
  let dispatch = source_dispatch_limits(
    source_object(source, "dispatch", [
      "input_entries", "input_name_bytes", "candidate_work", "capacity", "local_execution",
      "guards", "native_query", "join_validation", "native", "transport",
    ]),
  )
  let estimates = source_dispatch_estimates(source_setting(source, "estimates"))
  let search = source_object(source, "search", [
    "max_offers", "max_strategies", "max_work", "max_revisions",
  ])
  let defaults = @strategy.SearchLimits::from_planning_work(planning_work)
  let limit = (field, fallback) => {
    match @decode.field(search, field) {
      Missing | ExplicitNull => fallback
      Present(_) => source_count(search, field)
    }
  }
  let search : @strategy.SearchLimits = {
    max_offers: limit("max_offers", defaults.max_offers),
    max_strategies: limit("max_strategies", defaults.max_strategies),
    max_work: limit("max_work", defaults.max_work),
    max_revisions: limit("max_revisions", defaults.max_revisions),
  }
  let imports = source_object(source, "imports", [
    "max_rows", "max_cells", "max_parameters", "max_sql_bytes", "max_batch_rows",
  ])
  let imports : @driver.NativeComputeImportLimits = {
    max_rows: source_count(imports, "max_rows"),
    max_cells: source_count(imports, "max_cells"),
    max_parameters: source_count(imports, "max_parameters"),
    max_sql_bytes: source_count(imports, "max_sql_bytes"),
    max_batch_rows: source_count(imports, "max_batch_rows"),
  }
  let transfer_bytes = source_bytes(source, "transfer_bytes")
  let execution_bytes = source_bytes(source, "execution_bytes")
  {
    registration,
    library,
    dispatch,
    estimates,
    search,
    imports,
    transfer_bytes,
    execution_bytes,
  }
}

///|
fn source_dispatch_estimates(
  cursor : @decode.Cursor,
) -> Array[@dispatch.DispatchEstimateProfile] raise RegisteredNativeComputeSettingsIssue {
  guard @decode.elements(cursor) is Ok(profiles) else {
    raise InvalidInstallation
  }
  profiles.map(local_source_dispatch_estimate)
}

///|
fn local_source_dispatch_estimate(
  profile : @decode.Cursor,
) -> @dispatch.DispatchEstimateProfile raise RegisteredNativeComputeSettingsIssue {
  let profile = @decode.closed_object(profile, [
    "local_rates", "native_rates", "native_capacity", "output_rows_per_mille",
  ]).unwrap_or_else(() => raise InvalidInstallation)
  let capacity = source_object(profile, "native_capacity", [
    "transfer_bytes", "retained_bytes", "execution_bytes",
  ])
  let output_rows_per_mille = match
    @decode.lookup(profile, "output_rows_per_mille") {
    None => None
    Some(value) if @decode.is_null(value) => None
    Some(_) =>
      Some(
        source_integer(profile, "output_rows_per_mille", maximum=1000L).to_int(),
      )
  }
  {
    local_rates: source_rates(source_setting(profile, "local_rates")),
    native_rates: source_rates(source_setting(profile, "native_rates")),
    native_capacity: {
      transfer_bytes: source_bytes(capacity, "transfer_bytes"),
      retained_bytes: source_bytes(capacity, "retained_bytes"),
      execution_bytes: source_bytes(capacity, "execution_bytes"),
    },
    output_rows_per_mille,
  }
}

///|
pub fn RegisteredNativeComputeSettings::resident_configuration(
  self : Self,
  source : @source.ResidentSourceConfiguration,
  contracts : @local.ClientInstalledSequenceContracts,
) -> @source.ResidentSourceComputeConfiguration {
  let (values_body, _, _) = @local.installed_sequence_bodies(contracts)
  {
    source,
    installed_contracts: contracts,
    values_body,
    dispatch: self.dispatch,
    estimates: self.estimates,
    search: self.search,
    imports: self.imports,
    transfer_bytes: self.transfer_bytes,
    execution_bytes: self.execution_bytes,
    retained: None,
  }
}
