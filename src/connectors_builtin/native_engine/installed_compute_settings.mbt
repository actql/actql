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
fn source_value_limits(
  object : @decode.ObjectView,
) -> @execution.ValueLimits raise @local.InstalledSourceSettingsIssue {
  {
    max_nodes: @local.installed_source_count(object, "max_nodes"),
    max_text_bytes: @local.installed_source_count(object, "max_text_bytes"),
    max_depth: @local.installed_source_count(object, "max_depth"),
    max_work: @local.installed_source_count(object, "max_work"),
  }
}

///|
fn source_rates(
  cursor : @decode.Cursor,
) -> Array[@cost.WorkRate] raise @local.InstalledSourceSettingsIssue {
  guard @decode.elements(cursor) is Ok(elements) else {
    raise @local.InstalledSourceSettingsIssue::InvalidInstallation
  }
  elements.map(element => {
    let object = @decode.closed_object(element, [
      "work_slots", "fixed_ms", "per_row_ms", "per_wire_byte_ms", "per_pair_ms",
    ]).unwrap_or_else(() => {
      raise @local.InstalledSourceSettingsIssue::InvalidInstallation
    })
    guard @decode.elements(
        @local.installed_source_setting(object, "work_slots"),
      )
      is Ok(slots) &&
      slots.length() <= 8 else {
      raise @local.InstalledSourceSettingsIssue::InvalidInstallation
    }
    let numbers : Array[Int32] = []
    for slot in slots {
      guard @decode.safe_integer(slot) is Ok(value) &&
        value >= 0L &&
        value < 8L &&
        !numbers.contains(value.to_int()) else {
        raise @local.InstalledSourceSettingsIssue::InvalidInstallation
      }
      numbers.push(value.to_int())
    }
    let coefficient = fn(
      name : String,
    ) -> Int64? raise @local.InstalledSourceSettingsIssue {
      match @decode.lookup(object, name) {
        None => None
        Some(value) if @decode.is_null(value) => None
        Some(_) =>
          Some(
            @local.installed_source_integer(
              object,
              name,
              maximum=9007199254740991L,
            ),
          )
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
) -> @dispatch.TaskDispatchLimits raise @local.InstalledSourceSettingsIssue {
  let capacity = @local.installed_source_object(object, "capacity", [
    "contract_cid", "max_rows", "max_value_bytes",
  ])
  let execution = @local.installed_source_object(object, "local_execution", [
    "rows", "max_work", "max_frames",
  ])
  let rows = @local.installed_source_object(execution, "rows", [
    "max_rows", "metadata_entries", "retained_entries", "operation_entries", "input_values",
    "output_values",
  ])
  let value_keys = ["max_nodes", "max_text_bytes", "max_depth", "max_work"]
  let guards = @local.installed_source_object(object, "guards", [
    "max_work", "max_bytes", "max_nodes", "max_depth",
  ])
  let query = @local.installed_source_object(object, "native_query", [
    "max_entries", "max_sql_bytes", "expressions",
  ])
  let expressions = @local.installed_source_object(query, "expressions", [
    "max_nodes", "max_work", "max_depth", "max_literal_nodes", "max_literal_text_bytes",
  ])
  let join = @local.installed_source_object(object, "join_validation", [
    "max_rows", "max_work", "max_entries",
  ])
  let native = @local.installed_source_object(object, "native", [
    "values", "demand", "physical", "retention", "metadata_work", "completion_entries",
    "completion_name_bytes",
  ])
  let wire_keys = ["max_work", "max_bytes", "max_nodes", "max_depth"]
  let values = @local.installed_source_object(native, "values", wire_keys)
  let demand = @local.installed_source_object(native, "demand", wire_keys)
  let physical = @local.installed_source_object(native, "physical", [
    "max_rows", "max_cells", "max_nodes", "max_text_bytes",
  ])
  let transport = @local.installed_source_object(object, "transport", [
    "max_bytes", "max_nodes", "max_rows", "max_text_bytes",
  ])
  {
    input_entries: @local.installed_source_count(object, "input_entries"),
    input_name_bytes: @local.installed_source_count(object, "input_name_bytes"),
    candidate_work: @local.installed_source_count(object, "candidate_work"),
    capacity: {
      contract_cid: @local.installed_source_cid(capacity, "contract_cid"),
      max_rows: @local.installed_source_count(capacity, "max_rows"),
      max_value_bytes: @local.installed_source_count(
        capacity, "max_value_bytes",
      ),
      common_fragment: None,
    },
    local_execution: {
      rows: {
        max_rows: @local.installed_source_count(rows, "max_rows"),
        metadata_entries: @local.installed_source_count(
          rows, "metadata_entries",
        ),
        retained_entries: @local.installed_source_count(
          rows, "retained_entries",
        ),
        operation_entries: @local.installed_source_count(
          rows, "operation_entries",
        ),
        input_values: source_value_limits(
          @local.installed_source_object(rows, "input_values", value_keys),
        ),
        output_values: source_value_limits(
          @local.installed_source_object(rows, "output_values", value_keys),
        ),
      },
      max_work: @local.installed_source_count(execution, "max_work"),
      max_frames: @local.installed_source_count(execution, "max_frames"),
    },
    guards: {
      max_work: @local.installed_source_count(guards, "max_work"),
      max_bytes: @local.installed_source_count(guards, "max_bytes"),
      max_nodes: @local.installed_source_count(guards, "max_nodes"),
      max_depth: @local.installed_source_count(guards, "max_depth"),
    },
    native_query: {
      max_entries: @local.installed_source_count(query, "max_entries"),
      max_sql_bytes: @local.installed_source_count(query, "max_sql_bytes"),
      expressions: {
        max_nodes: @local.installed_source_count(expressions, "max_nodes"),
        max_work: @local.installed_source_count(expressions, "max_work"),
        max_depth: @local.installed_source_count(expressions, "max_depth"),
        max_literal_nodes: @local.installed_source_count(
          expressions, "max_literal_nodes",
        ),
        max_literal_text_bytes: @local.installed_source_count(
          expressions, "max_literal_text_bytes",
        ),
      },
    },
    join_validation: {
      max_rows: @local.installed_source_count(join, "max_rows"),
      max_work: @local.installed_source_count(join, "max_work"),
      max_entries: @local.installed_source_count(join, "max_entries"),
    },
    native: {
      values: {
        max_work: @local.installed_source_count(values, "max_work"),
        max_bytes: @local.installed_source_count(values, "max_bytes"),
        max_nodes: @local.installed_source_count(values, "max_nodes"),
        max_depth: @local.installed_source_count(values, "max_depth"),
      },
      demand: {
        max_work: @local.installed_source_count(demand, "max_work"),
        max_bytes: @local.installed_source_count(demand, "max_bytes"),
        max_nodes: @local.installed_source_count(demand, "max_nodes"),
        max_depth: @local.installed_source_count(demand, "max_depth"),
      },
      physical: {
        max_rows: @local.installed_source_count(physical, "max_rows"),
        max_cells: @local.installed_source_count(physical, "max_cells"),
        max_nodes: @local.installed_source_count(physical, "max_nodes"),
        max_text_bytes: @local.installed_source_count(
          physical, "max_text_bytes",
        ),
      },
      retention: source_value_limits(
        @local.installed_source_object(native, "retention", value_keys),
      ),
      metadata_work: @local.installed_source_count(native, "metadata_work"),
      completion_entries: @local.installed_source_count(
        native, "completion_entries",
      ),
      completion_name_bytes: @local.installed_source_count(
        native, "completion_name_bytes",
      ),
    },
    transport: {
      max_bytes: @local.installed_source_count(transport, "max_bytes"),
      max_nodes: @local.installed_source_count(transport, "max_nodes"),
      max_rows: @local.installed_source_count(transport, "max_rows"),
      max_text_bytes: @local.installed_source_count(transport, "max_text_bytes"),
    },
  }
}

///|
pub fn read_registered_native_compute_settings(
  source : @decode.ObjectView,
  registration : String,
  library : String,
  planning_work : Int32,
) -> RegisteredNativeComputeSettings raise @local.InstalledSourceSettingsIssue {
  let dispatch = source_dispatch_limits(
    @local.installed_source_object(source, "dispatch", [
      "input_entries", "input_name_bytes", "candidate_work", "capacity", "local_execution",
      "guards", "native_query", "join_validation", "native", "transport",
    ]),
  )
  let estimates = source_dispatch_estimates(
    @local.installed_source_setting(source, "estimates"),
  )
  let search = @local.installed_source_object(source, "search", [
    "max_offers", "max_strategies", "max_work", "max_revisions",
  ])
  let defaults = @strategy.SearchLimits::from_planning_work(planning_work)
  let limit = (field, fallback) => {
    match @decode.field(search, field) {
      Missing | ExplicitNull => fallback
      Present(_) => @local.installed_source_count(search, field)
    }
  }
  let search : @strategy.SearchLimits = {
    max_offers: limit("max_offers", defaults.max_offers),
    max_strategies: limit("max_strategies", defaults.max_strategies),
    max_work: limit("max_work", defaults.max_work),
    max_revisions: limit("max_revisions", defaults.max_revisions),
  }
  let imports = @local.installed_source_object(source, "imports", [
    "max_rows", "max_cells", "max_parameters", "max_sql_bytes", "max_batch_rows",
  ])
  let imports : @driver.NativeComputeImportLimits = {
    max_rows: @local.installed_source_count(imports, "max_rows"),
    max_cells: @local.installed_source_count(imports, "max_cells"),
    max_parameters: @local.installed_source_count(imports, "max_parameters"),
    max_sql_bytes: @local.installed_source_count(imports, "max_sql_bytes"),
    max_batch_rows: @local.installed_source_count(imports, "max_batch_rows"),
  }
  let transfer_bytes = @local.installed_source_bytes(source, "transfer_bytes")
  let execution_bytes = @local.installed_source_bytes(source, "execution_bytes")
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
) -> Array[@dispatch.DispatchEstimateProfile] raise @local.InstalledSourceSettingsIssue {
  guard @decode.elements(cursor) is Ok(profiles) else {
    raise @local.InstalledSourceSettingsIssue::InvalidInstallation
  }
  profiles.map(local_source_dispatch_estimate)
}

///|
fn local_source_dispatch_estimate(
  profile : @decode.Cursor,
) -> @dispatch.DispatchEstimateProfile raise @local.InstalledSourceSettingsIssue {
  let profile = @decode.closed_object(profile, [
    "local_rates", "native_rates", "native_capacity", "output_rows_per_mille",
  ]).unwrap_or_else(() => {
    raise @local.InstalledSourceSettingsIssue::InvalidInstallation
  })
  let capacity = @local.installed_source_object(profile, "native_capacity", [
    "transfer_bytes", "retained_bytes", "execution_bytes",
  ])
  let output_rows_per_mille = match
    @decode.lookup(profile, "output_rows_per_mille") {
    None => None
    Some(value) if @decode.is_null(value) => None
    Some(_) =>
      Some(
        @local.installed_source_integer(
          profile,
          "output_rows_per_mille",
          maximum=1000L,
        ).to_int(),
      )
  }
  {
    local_rates: source_rates(
      @local.installed_source_setting(profile, "local_rates"),
    ),
    native_rates: source_rates(
      @local.installed_source_setting(profile, "native_rates"),
    ),
    native_capacity: {
      transfer_bytes: @local.installed_source_bytes(capacity, "transfer_bytes"),
      retained_bytes: @local.installed_source_bytes(capacity, "retained_bytes"),
      execution_bytes: @local.installed_source_bytes(
        capacity, "execution_bytes",
      ),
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
    query_receive: registered_native_query_receive(self).limits(),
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
