///|
// Existing immutable implementation allowances; this is no Root/limit/grant.
pub fn native_file_effect_capacity_envelope(
  left : @execution.ExecutionCapacity,
  right : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity? {
  @execution.execution_capacity(
    Int64::max(
      @execution.execution_capacity_retained_bytes(left),
      @execution.execution_capacity_retained_bytes(right),
    ),
    Int64::max(
      @execution.execution_capacity_execution_bytes(left),
      @execution.execution_capacity_execution_bytes(right),
    ),
  )
}

///|
// SAME original owned Strings; no provider/document/transport is constructed
// by this pure JSON phase. The live Target has its own original reservation.
pub fn native_file_effect_request_json_capacity(
  target : String,
  changes : String,
  before : String,
  binding : String,
  mapping : String,
  version : String,
) -> @execution.ExecutionCapacity? {
  let mut units = 0L
  for text in [target, changes, before, binding, mapping, version] {
    guard @execution.checked_preparation_add_product(
        units,
        text.length().to_int64(),
        1L,
      )
      is Some(next) else {
      return None
    }
    units = next
  }
  guard @canonical_value.nfc_lf_retained_output_units(units) is Some(normalized) &&
    @execution.checked_preparation_add_product(128L + units, normalized, 6L)
    is Some(wire_bound) &&
    @execution.checked_preparation_add_product(128L, units, 4L)
    is Some(raw_bound) else {
    return None
  }
  let bytes = Int64::max(
    raw_bound,
    Int64::min(local_project_mock_relation_wire_bytes.to_int64(), wire_bound),
  )
  if bytes > 2147483647L {
    return None
  }
  let bytes = Int32::max(1, bytes.to_int())
  let empty = @execution.execution_capacity(0L, 0L).unwrap()
  // The original Native adapter normalizes through canonical.from_json.
  // Keep its existing normalizing/NFC peak, not the preserving-only quote.
  @local.installed_json_effect_response_construction_capacity(
    empty,
    bytes,
    bytes,
    Int32::min(bytes, local_project_mock_relation_wire_depth),
  )
}

///|
// check_update borrows the SAME ready Target document/writer allowance; it
// creates no second Reader, receive buffer or document. Its temporary field
// replacements and returned whole-document Bytes are additional. They die
// before the final request JSON phase. Keep original parser/admission guards.
pub fn native_file_effect_changes_input_capacity(
  page : @rows.RowPageLimits,
  writable_fields : Int32,
  changes : String,
  before : String,
  version : String,
  deleting~ : Bool = false,
) -> @execution.ExecutionCapacity? {
  if writable_fields < 0 ||
    (writable_fields == 0) != deleting ||
    writable_fields > page.max_nodes {
    return None
  }
  // DELETE needs the same bounded request input and target observation,
  // with no field conversion or replacement output on the preview child.
  let replacements = if deleting {
    @execution.execution_capacity(0L, 0L)
  } else {
    @execution.execution_capacity_inventory(
      [
        {
          unit: QuotedBytes,
          count: page.max_bytes.to_int64(),
          copies: writable_fields + 1,
        },
      ],
      [],
      RetainedAlongsideExecution,
    )
  }
  guard native_file_effect_request_json_capacity("", changes, "", "", "", "")
    is Some(json) &&
    replacements is Some(replacements) &&
    @execution.preparation_representation_cost({
      // Original input record H1/R4 + Some H1/R1/W1. The fixed
      // caller slot belongs to the same Plan controls_per_row for its lifetime.
      // Before/version transfer to this same request before Target retirement.
      record_headers: 2L,
      reference_slots: 5L,
      scalar_words: 1L,
      owned_utf16_units: before.length().to_int64() +
      version.length().to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(input) &&
    @execution.execution_capacity(input, input) is Some(input) &&
    @execution.add_execution_capacity(json, replacements) is Some(phase) else {
    return None
  }
  @execution.add_execution_capacity(phase, input)
}

///|
// Complete canonical request preimage, including the original full before.
// This bound funds construction before the existing later wire-size refusal.
pub fn native_file_effect_request_bytes(
  wire : @execution.RowWireLimits,
  page_bytes : Int32,
  binding : String,
  mapping : String,
) -> Int32? {
  let bytes = 2L * wire.max_bytes.to_int64() +
    page_bytes.to_int64() +
    6L * (binding.length().to_int64() + mapping.length().to_int64() + 71L) +
    128L
  if bytes > 2147483647L {
    None
  } else {
    Some(bytes.to_int())
  }
}

///|
// Same original constructor family as the existing file implementation, using
// the actual Native consumers' already selected bounds. In particular the raw
// saved response is Bytes, while its projected control is the closed Native
// receipt decoder. Program compilation limits cannot describe either one.
pub fn native_file_effect_recipe_capacities(
  wire : @execution.RowWireLimits,
  record_bytes : Int32,
  request_bytes : Int32,
  physical : @execution.ExecutionCapacity,
) -> Result[
  Array[@execution.ExecutionCapacity],
  @local.ClientInstalledManagedRunIssue,
] {
  let policy = @host.client_standard_effect_computation_limits().effects
  let stored = native_client_effect_storage_limits()
  @local.installed_physical_write_recipe_capacities(
    wire.max_bytes,
    wire.max_nodes,
    wire.max_depth,
    record_bytes,
    policy.max_admission_nodes,
    policy.max_admission_depth,
    request_bytes,
    record_bytes,
    stored.receipt.max_wire_bytes,
    stored.response_bytes,
    Int32::max(stored.ledger.max_nodes, stored.receipt.max_nodes),
    Int32::max(stored.ledger.max_depth, stored.receipt.max_depth),
    physical,
    control_wire_bytes=Some(
      Int32::max(stored.ledger.max_wire_bytes, stored.receipt.max_wire_bytes),
    ),
    request_construction=Some(physical),
  )
}

///|
// This Native caller decodes/projections one proposal at a time, returns its
// row Strings, and constructs Preview only after that loop has returned. Keep
// every row's retained output, but one maximum synchronous workspace alongside
// the fixed capture. Recovery retains its independently selected old recipe.
pub fn native_file_effect_serial_capture_recipe(
  original : Array[@execution.ExecutionCapacity],
) -> Array[@execution.ExecutionCapacity]? {
  if original.length() != 6 {
    return None
  }
  let fixed = original[0]
  let row = original[1]
  let retained = @execution.execution_capacity_retained_bytes(fixed)
  let workspace = Int64::max(
    @execution.execution_capacity_execution_bytes(fixed) - retained,
    @execution.execution_capacity_execution_bytes(row) -
    @execution.execution_capacity_retained_bytes(row),
  )
  guard @execution.checked_preparation_add_product(retained, workspace, 1L)
    is Some(execution) else {
    return None
  }
  let recipe = original.copy()
  recipe[0] = @execution.execution_capacity(retained, execution).unwrap()
  let row_retained = @execution.execution_capacity_retained_bytes(row)
  recipe[1] = @execution.execution_capacity(row_retained, row_retained).unwrap()
  Some(recipe)
}

///|
// Warm target observations close each physical child before the next row.
// The request operation owns the before/version input and returned request
// wire. Only its caller reference persists on this control for every row.
// Keep one full original constructor peak for the serial observation, even
// on failure. The Saved application funds its own response and receipt sinks
// after approval; no write response is retained by this warm control.
pub fn native_file_effect_target_control_capacity(
  original : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity? {
  guard @execution.preparation_representation_cost({
      record_headers: 0L,
      reference_slots: 1L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(slot) &&
    @execution.checked_preparation_add_product(
      slot,
      @execution.execution_capacity_execution_bytes(original),
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(slot, execution)
}
