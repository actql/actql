///|
/// A required value in a tagged wire envelope.
pub(all) struct TaggedListValue {
  path : Array[String]
  tag_field : String
  tag : String
  value_field : String
  nullable : Bool
}

///|
/// An array member's original identity and its nested field count.
pub(all) struct ListArrayKey {
  field : String
  accepts : (String) -> Bool
  members_field : String
  members_count : Int32
}

///|
/// Counts for the original wire shape, independent of emitted logical values.
pub(all) struct ListWireProjectionLimits {
  tagged_cells : Int32
  keyed_array_items : Int32
}

///|
priv struct ListWireProjectionBudget {
  mut tagged_cells : Int32?
  mut keyed_array_items : Int32?
}

///|
fn ListWireProjectionBudget::charge_tagged_cell(self : Self) -> Bool {
  if self.tagged_cells is Some(remaining) {
    guard remaining > 0 else { return false }
    self.tagged_cells = Some(remaining - 1)
  }
  true
}

///|
fn ListWireProjectionBudget::charge_array_items(
  self : Self,
  count : Int32,
) -> Bool {
  if self.keyed_array_items is Some(remaining) {
    guard count <= remaining else { return false }
    self.keyed_array_items = Some(remaining - count)
  }
  true
}

///|
fn read_tagged_list_value(
  column : Column,
  envelope : @decode.Cursor,
  wire : TaggedListValue,
  budget : ListWireProjectionBudget,
) -> Result[@decode.Cursor, ListIssue] {
  guard budget.charge_tagged_cell() else { return Err(BudgetExceeded) }
  guard @decode.open_object(envelope) is Ok(object) &&
    @decode.lookup(object, wire.tag_field) is Some(tag) &&
    @decode.text(tag) == Ok(wire.tag) &&
    @decode.lookup(object, wire.value_field) is Some(value) &&
    (wire.nullable || !@decode.is_null(value)) else {
    return Err(InvalidCell(column.name))
  }
  Ok(value)
}
