///|
/// Both the retained Run and the Sample start are selected inside the
/// caller's authorized Journal Read.
#export_name("clientReadNodeCombinedRelationSampleStart")
pub fn client_read_node_combined_relation_sample_start(
  rows : @node_journal.ReadRows,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  include_lookup_expiry : Bool,
  current : () -> Bool,
  fund : (Int64) -> Bool,
) -> Result[@publication_host.ClientRelationSampleStartFacts, String] {
  guard current() else { return Err("ClientRelationSampleDenied") }
  let records = client_bind_node_publication_read(
    rows.record_reader(),
    fund,
    None,
  )
  let original = @publication_host.read_client_relation_sample_start(
    saved,
    (namespace_name, key, limit) => {
      records
      .point(namespace_name, key, limit)
      .map_err(issue => {
        match issue {
          ReadRefused(@node_sqlite.PointUnfunded) =>
            "ClientRelationSampleCapacity"
          _ => "ClientRelationSampleOriginalChanged"
        }
      })
    },
    "ClientRelationSampleOriginalChanged",
    include_lookup_expiry,
  )
  if current() {
    original
  } else {
    Err("ClientRelationSampleDenied")
  }
}
