///|
#export_name("notionCaptureDatabaseReadSnapshot")
pub fn notion_capture_database_read_snapshot(
  selection : @catalog.NotionReadSourceSelection,
  source : @catalog.NotionDataSourceCatalog,
  read_contracts : @catalog.NotionDataSourceReadContracts,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @catalog.NotionDatabaseReadSnapshot,
  @catalog.NotionReadSnapshotIssue,
] {
  @catalog.capture_notion_database_read_snapshot(
    selection,
    source,
    read_contracts,
    { max_bytes, max_nodes, max_depth, },
  )
}

///|
#export_name("notionDatabaseReadSnapshotWire")
pub fn notion_database_read_snapshot_wire(
  snapshot : @catalog.NotionDatabaseReadSnapshot,
) -> Result[String, @catalog.NotionReadSnapshotIssue] {
  @catalog.notion_database_read_snapshot_wire(snapshot)
}
