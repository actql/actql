///|
#derive(Eq, Debug)
pub(all) enum EntityKind {
  Nodes
  Edges
}

///|
priv struct CheckedScope {
  fields : @carrier.Knowledge
  usage : Usage
}
