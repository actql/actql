///|
/// Forecast supported in-memory Relation work using existing value and cursor
/// unit prices. The enclosing Run's I/O and retained Result are outside this
/// estimate. Admission still uses its existing complete execution envelope.
fn[T] estimate_local_managed_resource_peaks(
  sequence : @execution.GeneratedSequence,
  inputs : Array[LocalManagedRelationInput[T]],
) -> @cost.TaskResourcePeaks {
  let mut sort = false
  let modeled = @execution.generated_sequence_all_row_kernels(sequence, body => {
    match body {
      @lower.Select(_) | @lower.Filter(_) | @lower.Limit(_, _, _) => true
      @lower.StableSort(_) => {
        sort = true
        true
      }
      _ => false
    }
  })
  if !modeled || inputs.length() != 1 {
    return @cost.estimate_task_resource_peaks([])
  }
  let (rows, usage) = match inputs[0] {
    SuppliedRelationInput(value) =>
      (
        @execution.supplied_relation_read_row_count(value),
        Some(@execution.supplied_relation_read_capture_usage(value)),
      )
    ManagedRelationInput(_, value) =>
      (
        @execution.managed_producer_read_row_count(value),
        Some(@execution.managed_producer_read_capture_usage(value)),
      )
    OrdinaryRelationInput(value) =>
      (@execution.producer_read_row_count(value), None)
  }
  estimate_in_memory_relation_peaks(rows, usage, sort)
}

///|
fn estimate_in_memory_relation_peaks(
  rows : Int32,
  usage : @execution.ValueUsage?,
  sort : Bool,
) -> @cost.TaskResourcePeaks {
  let values = if rows == 0 {
    Some(0L)
  } else {
    usage.bind(value => {
      @execution.execution_capacity_inventory_add(
        0L,
        ValueNodeSlots,
        value.nodes.to_int64(),
        1,
      ).bind(nodes => {
        @execution.execution_capacity_inventory_add(
          nodes,
          DecodedTextBytes,
          value.text_bytes.to_int64(),
          1,
        )
      })
    })
  }
  let base : @cost.EstimatedResourceBuffer = {
    count: values,
    bytes_per_item: Some(1L),
  }
  // A reordered Relation keeps its input while building two merge indexes.
  // The byte model is for logical backing, not allocator or process RSS.
  let workspace = if sort {
    @execution.execution_capacity_inventory_add(
      0L,
      CursorRootSlots,
      rows.to_int64(),
      2,
    )
  } else {
    Some(0L)
  }
  @cost.estimate_task_resource_peaks([
    {
      memory: [base, { count: workspace, bytes_per_item: Some(1L), }],
      temporary_disk: [],
    },
    { memory: [base, base], temporary_disk: [], },
  ])
}
