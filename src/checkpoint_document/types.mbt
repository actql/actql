///|
/// Finite pure-document parsing/emission controls. These are not Host resource
/// admission, current eligibility, a sealed Checkpoint or signing permission.
#derive(Eq, Debug)
pub(all) struct Limits {
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}
