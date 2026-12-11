///|
// Native raw allocations remain target-specific. The Run/request/Definition
// logical constructor recipe is shared by the Run reader and Effect recovery.
pub fn journal_run_decode_working(
  stage : @host.ClientRunJournalConstruction,
) -> (Int64, Int64, Int64)? {
  guard @host.client_run_journal_decode_construction(stage)
    is Some((retained, execution)) else {
    return None
  }
  let (bytes, normalized_input, writer_bytes, nodes) = match stage {
    @host.RunJournalParse(bytes) => (bytes, 0L, 0L, 32L)
    @host.RunJournalCanonical(bytes, _, _, _)
    | @host.RunJournalRetained(bytes, _, _, _) => (bytes, 256L, 4096L, 32L)
    @host.RunJournalDefinition(bytes, _, longest, nodes, _) =>
      (
        bytes,
        Int64::min(65536L, 4L * longest.to_int64()),
        65536L,
        Int64::max(32L, nodes.to_int64()),
      )
  }
  let (header, unit, terminator, array_header, pointer) = @bootstrap.native_managed_value_layout()
  if header <= 0L || unit != 2L || terminator != unit || pointer < 4L {
    return None
  }
  // Pinned UTF16 builder doubling; normalization's largest text is <=4U.
  // Canonical decomposition uses <=4U scalars, each <=pointer bytes. Its
  // Array old/new growth bound12+3N also bounds any single allocation.
  let max_text = Int64::max(
    Int64::max(bytes.to_int64(), writer_bytes),
    4L * normalized_input,
  )
  let mut capacity = 1L
  while capacity < max_text {
    capacity *= 2L
  }
  let scalar_items = 12L + 3L * 4L * normalized_input
  // The full Map bucket/backing bound18+11N covers a single allocation too;
  // these are actual pointer slots, not an R/E quantity recast as raw bytes.
  let map_items = 18L + 11L * nodes
  let raw = Int64::max(
    header + (capacity + 1L) * unit,
    array_header + Int64::max(scalar_items, map_items) * pointer,
  )
  Some((retained, execution, raw))
}
