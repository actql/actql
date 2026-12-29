///|
/// One carrier generation is backed by the original provider holding. The
/// builders charge actual encoded and retained bytes as each input arrives.
/// This ceiling is not multiplied by the number of rows.
priv struct CarrierBudget {
  bytes : Int32
  slots : Int32
  work : Int32
}

///|
fn carrier_budget(capacity : @execution.ExecutionCapacity) -> CarrierBudget {
  let bytes = Int64::min(capacity.retained_bytes, 2147483647L)
  let slots = Int64::min(
    capacity.execution_bytes / @execution.execution_capacity_node_bytes(),
    2147483647L,
  )
  // An encoded node consumes at least one canonical byte. The remaining
  // construction visits are the fields, keys and record roots retained in
  // the slot inventory. The execution's own work guard still applies.
  {
    bytes: bytes.to_int(),
    slots: slots.to_int(),
    work: Int64::min(bytes + slots, 2147483647L).to_int(),
  }
}

///|
fn selected_graph_limits(
  budget : CarrierBudget,
  snapshot : @local_sga_provider.SnapshotPolicy,
) -> @graph_storage.Limits {
  {
    max_input_rows: budget.slots,
    max_nodes: budget.slots,
    max_edges: budget.slots,
    max_value_bytes: budget.bytes,
    max_total_value_bytes: budget.bytes,
    max_retained_value_bytes: budget.bytes,
    // The ledger bounds all retained graph records. Composition stages price
    // one value's encoding and recheck against the installed snapshot policy.
    max_value_nodes: Int32::min(
      budget.slots,
      snapshot.serialization.value_limits.max_nodes,
    ),
    max_value_depth: snapshot.serialization.value_limits.max_depth,
    max_contract_work: budget.slots,
    max_work: budget.work,
    max_workspace_slots: budget.slots,
  }
}

///|
fn selected_record_limits(budget : CarrierBudget) -> @record_storage.Limits {
  {
    max_input_records: budget.slots,
    max_records: budget.slots,
    max_fields_per_record: budget.slots,
    max_value_bytes: budget.bytes,
    max_total_value_bytes: budget.bytes,
    max_retained_value_bytes: budget.bytes,
    max_value_nodes: budget.slots,
    max_value_depth: 100,
    max_contract_work: budget.slots,
    max_work: budget.work,
    max_workspace_slots: budget.slots,
  }
}

///|
/// Snapshot buffers are installed resource ceilings, not persisted authority.
/// The provider adds the complete private envelope before task selection.
fn selected_graph_snapshot_policy() -> @local_sga_provider.SnapshotPolicy {
  {
    serialization: {
      max_workspace_slots: 10000,
      max_identity_bytes: 1048576,
      max_identity_nodes: 100000,
      max_identity_depth: 100,
      value_limits: { max_nodes: 10000, max_depth: 100, max_text_bytes: 10000, },
    },
    read: {
      max_nodes: 100000,
      max_depth: 100,
      max_string_bytes: 1048576,
      max_total_string_bytes: 1048576,
    },
    maximum_bytes: 1048576,
    maximum_frame_bytes: 1048576,
    workspace_bytes: 67108864L,
  }
}

///|
/// Delta input conversion and application use the installed Graph provider.
/// These are private runtime ceilings/reservations, not a count law, a saved
/// admission receipt, or a machine-independent total-memory proof.
fn selected_graph_delta_policy(
  snapshot : @local_sga_provider.SnapshotPolicy,
) -> @local_sga_provider.DeltaPolicy {
  {
    limits: {
      max_workspace_slots: 2000000,
      max_output_nodes: 10000,
      max_output_text_bytes: 10000,
      max_output_depth: 100,
      max_identity_bytes: snapshot.serialization.max_identity_bytes,
      // Base-body and complete-before decoding coexist with input conversion
      // and staged output. Delta uses the smaller installed value-node ceiling
      // rather than borrowing the larger standalone snapshot read ceiling.
      max_identity_nodes: snapshot.serialization.value_limits.max_nodes,
      max_identity_depth: snapshot.serialization.max_identity_depth,
      value_limits: snapshot.serialization.value_limits,
    },
    workspace_bytes: 67108864L,
  }
}

///|
/// Union's typed record append/order cursors coexist with a private previous
/// fold generation. Reserve the installed scratch before task selection; the
/// ordinary Graph input/value/work ceilings remain unchanged.
fn selected_graph_union_policy() -> @local_sga_provider.UnionPolicy {
  { max_workspace_slots: 2000000, workspace_bytes: 67108864L, }
}

///|
// One compiled composition declaration owns both the installed order and its
// pre-construction container extent. It contains no provider or kernel body.
priv enum InstalledClientFamily {
  Graph
  Events
  TimeSeries
  CalendarSeries
  CalendarBucket
  IntervalJoin
  AsofJoin
  SequenceMatch
  Vectors
}

///|
let installed_client_family_composition : Array[InstalledClientFamily] = [
  Graph,
  Events,
  TimeSeries,
  CalendarSeries,
  CalendarBucket,
  IntervalJoin,
  AsofJoin,
  SequenceMatch,
  Vectors,
]

///|
/// Check can select Graph only on a product with the original installed recipe.
pub fn has_graph() -> Bool {
  installed_client_family_composition.any(family => family is Graph)
}

///|
fn construct_graph_family(
  capacity : @execution.ExecutionCapacity,
) -> @local.ManagedProvider {
  let budget = carrier_budget(capacity)
  let snapshot = selected_graph_snapshot_policy()
  @local_sga_provider.provider(
    selected_graph_limits(budget, snapshot),
    budget.bytes.to_int64(),
    capacity,
    snapshot_policy=Some(snapshot),
    delta_policy=Some(selected_graph_delta_policy(snapshot)),
    union_policy=Some(selected_graph_union_policy()),
    mean_policy=Some(selected_graph_mean_policy()),
  )
}

///|
/// The common Local Host enables Graph without adopting unrelated families.
pub fn graph_only_providers(
  capacity : @execution.ExecutionCapacity,
) -> Array[@local.ManagedProvider] {
  if has_graph() {
    [construct_graph_family(capacity)]
  } else {
    []
  }
}

///|
fn construct_installed_client_family(
  family : InstalledClientFamily,
  records : @record_storage.Limits,
  capacity : @execution.ExecutionCapacity,
) -> @local.ManagedProvider {
  match family {
    Graph => construct_graph_family(capacity)
    Events =>
      @local_tea_provider.provider(
        records,
        records.max_retained_value_bytes.to_int64(),
        capacity,
        bounded_constructor=true,
      )
    TimeSeries => @local_tea_provider.time_series_provider(records, capacity)
    CalendarSeries =>
      @local_tea_provider.calendar_series_provider(records, capacity)
    CalendarBucket =>
      @local_tea_provider.calendar_bucket_provider(records, capacity)
    // The common module binds these constructor recipes to its original
    // execution/measurement policy. No legacy Host default is substituted.
    IntervalJoin =>
      @local_tea_provider.interval_join_provider(
        records,
        capacity,
        bounded_constructor=true,
      )
    AsofJoin =>
      @local_tea_provider.asof_join_provider(
        records,
        capacity,
        bounded_constructor=true,
      )
    SequenceMatch =>
      @local_tea_provider.sequence_match_provider(
        records,
        capacity,
        bounded_constructor=true,
      )
    Vectors =>
      @local_veca_provider.provider(
        records,
        records.max_retained_value_bytes.to_int64(),
        capacity,
        bounded_constructor=true,
      )
  }
}

///|
pub fn providers(
  capacity : @execution.ExecutionCapacity,
) -> Array[@local.ManagedProvider] {
  let records = selected_record_limits(carrier_budget(capacity))
  installed_client_family_composition.map(family => {
    construct_installed_client_family(family, records, capacity)
  })
}

///|
// Same compiled composition before constructing its original providers.
pub fn provider_count() -> Int32 {
  installed_client_family_composition.length()
}

///|
pub fn graph_providers(
  generated : Array[@execution.GeneratedSequence],
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> Array[@local.ManagedProvider]? {
  let mut retained_bytes = 0L
  let mut execution_bytes = 0L
  for sequence in generated {
    guard @execution.generated_sequence_capacity(
        sequence, execution, measurement,
      )
      is Some(sequence_capacity) else {
      return None
    }
    let retained = @execution.execution_capacity_retained_bytes(
      sequence_capacity,
    )
    let executing = @execution.execution_capacity_execution_bytes(
      sequence_capacity,
    )
    if retained > retained_bytes {
      retained_bytes = retained
    }
    if executing > execution_bytes {
      execution_bytes = executing
    }
  }
  match @execution.execution_capacity(retained_bytes, execution_bytes) {
    Some(sequence_capacity) => Some([construct_graph_family(sequence_capacity)])
    None => None
  }
}

///|
/// Exact mean uses a finite list and coefficient envelope on the existing
/// provider. Scratch is separate from the unchanged output/value quotas.
fn selected_graph_mean_policy() -> @local_sga_provider.MeanPolicy {
  {
    limits: {
      max_samples: 64,
      max_exact_operations: 100000,
      max_coefficient_bits: 8192,
      max_temporary_bytes: 36400,
    },
    max_workspace_slots: 2000000,
    workspace_bytes: 67108864L,
  }
}
