///|
type NodeCanonicalRootEntry

///|
extern "js" fn node_canonical_root_end(entry : NodeCanonicalRootEntry) -> Bool = "(entry) => entry === null"

///|
extern "js" fn node_canonical_root_name(
  entry : NodeCanonicalRootEntry,
) -> String = "(entry) => entry.name"

///|
extern "js" fn node_canonical_root_directory(
  entry : NodeCanonicalRootEntry,
) -> Bool = "(entry) => entry.isDirectory()"

///|
extern "js" fn node_canonical_root_file(entry : NodeCanonicalRootEntry) -> Bool = "(entry) => entry.isFile()"

///|
fn read_node_canonical_root_entry(
  read : () -> NodeCanonicalRootEntry,
) -> @startup.CanonicalRootEntry? {
  let entry = read()
  if node_canonical_root_end(entry) {
    None
  } else if node_canonical_root_directory(entry) {
    Some(Directory(node_canonical_root_name(entry)))
  } else if node_canonical_root_file(entry) {
    Some(File(node_canonical_root_name(entry)))
  } else {
    Some(Other)
  }
}

///|
#export_name("clientAdmitFreshCanonicalNodeRoot")
pub fn client_admit_fresh_canonical_node_root(
  read : () -> NodeCanonicalRootEntry,
  state_directory : String,
  require_state : Bool,
  require_publication : Bool,
  mock_account : String,
  has_mock_account : Bool,
  configuration_names : FixedArray[String],
) -> Bool {
  @startup.admit_fresh_canonical_root(
    () => read_node_canonical_root_entry(read),
    state_directory,
    require_state,
    require_publication,
    mock_account,
    has_mock_account,
    configuration_names,
  )
}

///|
#export_name("clientAdmitFreshCanonicalNodePublication")
pub fn client_admit_fresh_canonical_node_publication(
  read : () -> NodeCanonicalRootEntry,
  owner_artifact : (String) -> Bool,
) -> Bool {
  @startup.admit_fresh_canonical_publication(
    () => read_node_canonical_root_entry(read),
    owner_artifact,
  )
}
