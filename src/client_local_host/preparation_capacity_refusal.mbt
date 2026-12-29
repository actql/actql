///|
/// Immutable explanation DATA. It conveys no owner, reservation or authority.
#derive(Eq, Debug)
pub(all) struct ClientPreparationCapacityRefusal {
  phase : String
  dimension : String
  required_retention : Int64
  required_execution : Int64
  available_retention : Int64
  available_execution : Int64
}
