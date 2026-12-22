///|
/// Constructor geometry for the registered DELETE recipe. Common reserves
/// the physical receive, credential and durable control storage separately.
pub fn object_delete_construction_capacity(
  phase : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  entries : Int32,
  path_bytes : Int32,
  projection_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard bytes >= 0 &&
    nodes >= 1 &&
    depth >= 1 &&
    entries >= 0 &&
    entries <= 16 &&
    path_bytes >= 1 &&
    projection_bytes >= 1 else {
    return None
  }
  let path = path_bytes.to_int64()
  let output = projection_bytes.to_int64()
  let length = bytes.to_int64()
  let n = Int32::max(1, Int32::min(bytes, nodes))
  let d = Int32::min(n, depth)
  let zero : @execution.PreparationRepresentationUnits = {
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  let (retained, workspace) = match phase {
    "request" =>
      // Borrow the logical selector. The request, WeakMap record, fence,
      // and CID remain live; the path and identity writer do not.
      (
        {
          ..zero,
          record_headers: 8L,
          reference_slots: 16L,
          owned_utf16_units: 71L,
        },
        {
          ..zero,
          record_headers: 32L,
          reference_slots: 48L,
          owned_utf16_units: 12L * path,
          owned_wire_bytes: 6L * path,
        },
      )
    "target" | "restore" => {
      guard @decode.preserving_json_admission_construction_inventory(
          Int32::max(1, bytes),
          n,
          d,
        )
        is Some(parse) &&
        upload_emission_inventory(
          3L * (n.to_int64() + 36L),
          projection_bytes,
          n + 36,
          4L * output + 8L * path,
          2L * output + length,
          Int32::max(4, d),
        )
        is Some(emit) else {
        return None
      }
      (
        // Conditional request, metadata fields, typed before projection
        // and their tags. The raw target bytes remain owned by Common.
        {
          record_headers: 48L + 8L * entries.to_int64(),
          reference_slots: 96L + 16L * entries.to_int64(),
          scalar_words: 48L,
          owned_utf16_units: 4L * path + length + 2L * output,
          owned_wire_bytes: 0L,
        },
        {
          record_headers: parse.record_headers + emit.record_headers,
          reference_slots: parse.reference_slots + emit.reference_slots,
          scalar_words: parse.scalar_words + emit.scalar_words,
          owned_utf16_units: parse.owned_utf16_units + emit.owned_utf16_units,
          owned_wire_bytes: emit.owned_wire_bytes,
        },
      )
    }
    "reply" =>
      // The opaque body remains on the receive side. Only the status and
      // the closed typed response are projected by the connector.
      (
        {
          ..zero,
          record_headers: 12L,
          reference_slots: 24L,
          owned_utf16_units: 256L,
        },
        {
          ..zero,
          record_headers: 40L,
          reference_slots: 80L,
          owned_utf16_units: 1024L,
          owned_wire_bytes: 256L,
        },
      )
    _ => return None
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}
