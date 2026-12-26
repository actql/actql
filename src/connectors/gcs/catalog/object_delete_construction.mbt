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
  let zero : @execution.PreparationRepresentationUnits = @execution.empty_preparation_units()
  let (retained, workspace) = match phase {
    "request" => {
      // Borrow the logical selector. The request, fence and CID remain
      // live. Path and identity encoding finish inside this phase.
      guard @execution.preparation_layout_units(
          [Records(1L, headers=32L, references=48L, words=0L)],
          [OwnedText(path, copies=12L), OwnedWire(path, copies=6L)],
        )
        is Some(work) else {
        return None
      }
      (
        {
          ..zero,
          record_headers: 8L,
          reference_slots: 16L,
          owned_utf16_units: 71L,
        },
        work,
      )
    }
    "target" | "restore" => {
      guard @execution.preparation_json_input_units(
          Int32::max(1, bytes),
          n,
          d,
          PreservingAdmission,
        )
        is Some(parse) &&
        @execution.preparation_data_json_emission_units(
          [(n.to_int64(), 3L), (36L, 3L)],
          projection_bytes,
          n + 36,
          [
            OwnedText(output, copies=4L),
            OwnedText(path, copies=8L),
            OwnedWire(output, copies=2L),
            OwnedWire(length, copies=1L),
          ],
          Int32::max(4, d),
        )
        is Some(emit) &&
        @execution.compose_preparation_representation([parse, emit])
        is Some(work) &&
        // Common keeps the target bytes. Only the conditional request,
        // metadata fields, before projection and their tags escape.
        @execution.preparation_layout_units(
          [
            Records(1L, headers=48L, references=96L, words=48L),
            Records(entries.to_int64(), headers=8L, references=16L, words=0L),
          ],
          [
            OwnedText(path, copies=4L),
            OwnedText(length, copies=1L),
            OwnedText(output, copies=2L),
          ],
        )
        is Some(kept) else {
        return None
      }
      (kept, work)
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
  @execution.preparation_storage_capacity({ retained, workspace, })
}
