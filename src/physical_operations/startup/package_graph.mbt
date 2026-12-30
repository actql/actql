///|
pub(all) struct StartupPackageEdge {
  name : String
  index : () -> Int32
  local_link : () -> Bool
}

///|
/// Resolve a declared edge against its original package census. Node still
/// resolves the admitted name from the actual importer's directory.
pub fn startup_package_edge_index(
  count : Int32,
  edge : StartupPackageEdge,
  package_name : (Int32) -> String,
) -> Int32 {
  let index = (edge.index)()
  if index >= 0 && index < count && package_name(index) == edge.name {
    index
  } else {
    -1
  }
}

///|
/// Every package must either be captured by the physical loader or reachable
/// from a declared optional image that this opening does not load.
pub fn validate_startup_package_coverage(
  count : Int32,
  captured : (Int32) -> Bool,
  package_name : (Int32) -> String,
  dependencies : (Int32) -> FixedArray[StartupPackageEdge],
  unloaded_sdk : StartupPackageEdge?,
  public_node : FixedArray[StartupPackageEdge]?,
) -> Bool {
  let unloaded : Set[Int32] = Set([])
  fn mark(edge : StartupPackageEdge) -> Bool {
    let index = startup_package_edge_index(count, edge, package_name)
    guard index >= 0 else { return false }
    if unloaded.contains(index) {
      return true
    }
    unloaded.insert(index)
    for child in dependencies(index) {
      if edge.name == "@actql/provider-ai-sdk" &&
        child.name == "@actql/local-node" {
        guard (child.local_link)() else { return false }
      } else {
        guard mark(child) else { return false }
      }
    }
    true
  }
  if unloaded_sdk is Some(edge) {
    guard mark(edge) else { return false }
  }
  if public_node is Some(edges) {
    let mut has_local = false
    for edge in edges {
      if edge.name == "@actql/local-node" {
        guard (edge.local_link)() else { return false }
        has_local = true
      } else {
        guard mark(edge) else { return false }
      }
    }
    guard has_local else { return false }
  }
  for index in 0..<count {
    guard captured(index) || unloaded.contains(index) else { return false }
  }
  true
}
