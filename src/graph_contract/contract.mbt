///|
pub(all) struct Limits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum Issue {
  InvalidLimits
  IncompleteGraph
  BudgetExceeded
}

///|
/// The sole admitted Graph schema uses definition-scoped typed keys.
struct CheckedContract {
  graph : @carrier.Graph
  cid : String
  bytes : Int32
  nodes : Int32
}

///|
pub fn admit_graph(
  graph : @carrier.Graph,
  limits : Limits,
) -> Result[CheckedContract, Issue] {
  admit(@carrier.graph_carrier(graph), limits)
}

///|
pub fn cid(c : CheckedContract) -> String {
  c.cid
}

///|
pub fn bytes(c : CheckedContract) -> Int32 {
  c.bytes
}

///|
pub fn nodes(c : CheckedContract) -> Int32 {
  c.nodes
}
