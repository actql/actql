///|
/// Fund the shared publication wrapper and optional index evaluator before
/// constructing either. Only Native requires a physical allocator span.
pub fn NativeStoreOperationOriginal::prepare_publication_scaffold(
  self : NativeStoreOperationOriginal,
  index~ : Bool = false,
) -> Result[Unit, NativeSqliteIssue] {
  let controls = @execution.preparation_representation_cost({
    record_headers: if index {
      32L + 448L
    } else {
      32L
    },
    reference_slots: if index {
      48L + 128L
    } else {
      48L
    },
    scalar_words: if index {
      64L + 1024L
    } else {
      64L
    },
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  let span = publication_construction_block_bound(0, 0, 0)
  self.prepare_publication_construction(controls, controls, span, false)
}
