///|
// The selected non-HTTP writer supplies its actual construction original.
// Common retains it unchanged and adds only its existing JSON/capture/control
// constructors. Neither the quote nor transfer bound admits a physical attempt.
pub fn installed_physical_write_recipe_capacities(
  body_bytes : Int32,
  body_nodes : Int32,
  body_depth : Int32,
  preview_bytes : Int32,
  preview_nodes : Int32,
  preview_depth : Int32,
  request_bytes : Int32,
  recovery_bytes : Int32,
  response_bytes : Int32,
  stored_bytes : Int32,
  stored_nodes : Int32,
  stored_depth : Int32,
  physical : @execution.ExecutionCapacity,
  control_wire_bytes~ : Int32? = None,
  request_construction~ : @execution.ExecutionCapacity? = None,
) -> Result[Array[@execution.ExecutionCapacity], ClientInstalledManagedRunIssue] {
  let control_bytes = control_wire_bytes.unwrap_or(stored_bytes)
  if control_bytes < 1 ||
    control_bytes > stored_bytes ||
    stored_bytes < response_bytes ||
    response_bytes < 1 {
    return Err(Unsupported)
  }
  guard installed_standard_host_capture_row_capacity(
      body_bytes, body_nodes, body_depth,
    )
    is Some(capture_row) &&
    installed_physical_write_preview_capacity(
      preview_bytes, preview_nodes, preview_depth,
    )
    is Some(preview) &&
    local_file_store_json_capacity(recovery_bytes, preview_nodes, preview_depth)
    is Some(recovery) &&
    standard_create_sequence_pair_capacity(preview, recovery)
    is Some(capture_fixed) &&
    local_file_store_json_capacity(body_bytes, body_nodes, body_depth)
    is Some(input) &&
    local_file_store_json_capacity(request_bytes, body_nodes, body_depth)
    is Some(immutable_request) &&
    standard_create_saved_control_capacity(
      control_bytes, stored_nodes, stored_depth,
    )
    is Some(saved) &&
    local_file_store_json_capacity(response_bytes, stored_nodes, stored_depth)
    is Some(projected) &&
    @execution.execution_capacity_inventory(
      [{ unit: QuotedBytes, count: stored_bytes.to_int64(), copies: 2, }],
      [],
      RetainedAlongsideExecution,
    )
    is Some(stored_buffers) &&
    standard_create_sum_capacities(
      [saved, stored_buffers, projected],
      sequential_workspace=true,
    )
    is Some(controls) else {
    return Err(Unsupported)
  }
  let no_additional_effect_id = @execution.execution_capacity(0L, 0L).unwrap()
  let request = match request_construction {
    Some(original) => {
      // The installed file child reads the selected row and detaches its
      // bounded record. The member capture owns Preview decoding and saved
      // material through cleanup; this row child never parses a Preview.
      guard standard_create_sequence_pair_capacity(input, immutable_request)
        is Some(row) &&
        @execution.add_execution_capacity(row, original) is Some(combined) else {
        return Err(Unsupported)
      }
      combined
    }
    None => {
      // Keep the original complete request envelope for existing callers.
      // Only the member capture retains the whole Preview after construction.
      guard standard_create_sum_capacities(
          [input, preview, immutable_request],
          sequential_workspace=true,
        )
        is Some(envelope) &&
        @execution.execution_capacity(
          @execution.execution_capacity_retained_bytes(envelope) -
          @execution.execution_capacity_retained_bytes(preview),
          @execution.execution_capacity_execution_bytes(envelope),
        )
        is Some(capacity) else {
        return Err(Unsupported)
      }
      capacity
    }
  }
  Ok([
    capture_fixed, capture_row, request, physical, controls, no_additional_effect_id,
  ])
}

///|
/// Geometry of the Preview document alone. A staged Native capture can
/// combine it with its retained inputs before entering the warm constructor.
/// Recovery remains a separate document on the installed recovery route.
pub fn installed_physical_write_preview_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  local_file_store_json_capacity(bytes, nodes, depth)
}

///|
// A guarded file Effect constructs a span-free immutable request/response.
// Its original Bytes/parser/cursors do not escape that constructor. Preserve
// their complete construction/failure peak as workspace beside the provider's
// actual returned values; completion is still the SAME operation token's duty.
pub fn installed_file_effect_constructor_capacity(
  provider : @execution.ExecutionCapacity,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[@execution.ExecutionCapacity, ClientInstalledManagedRunIssue] {
  guard installed_json_effect_request_construction_capacity(
      provider, bytes, nodes, depth,
    )
    is Some(complete) &&
    @execution.execution_capacity(
      @execution.execution_capacity_retained_bytes(provider),
      @execution.execution_capacity_execution_bytes(complete),
    )
    is Some(capacity) else {
    return Err(Unsupported)
  }
  Ok(capacity)
}
