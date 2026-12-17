///|
/// A managed constructor still pays the logical quote, but has no Native span.
pub fn publication_construction_block_bound(
  slots : Int32,
  nodes : Int32,
  bytes : Int32,
) -> Int64 {
  if slots >= 0 && nodes >= 0 && bytes >= 0 {
    0L
  } else {
    -1L
  }
}
