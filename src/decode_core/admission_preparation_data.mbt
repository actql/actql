///|
/// Dimensions retained during the original admission's existing node/key
/// visits. One immutable record belongs to the whole admitted tree, shared by
/// child cursors. No per-node cache, reparse or estimate-only tree walk.
#derive(Eq, Debug)
pub(all) struct AdmissionPreparationData {
  fields : Int32
  texts : Int32
  max_key_utf16 : Int32
  total_utf16 : Int64
}

///|
pub fn admission_preparation_data(cursor : Cursor) -> AdmissionPreparationData {
  cursor.preparation
}
