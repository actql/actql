///|
#export_name("notionDatabaseReadSnapshotRelationSpecification")
pub fn notion_database_read_snapshot_relation_specification(
  snapshot : @catalog.NotionDatabaseReadSnapshot,
  resource : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.NotionReadSnapshotIssue] {
  @catalog.notion_database_read_snapshot_relation_specification(
    snapshot,
    resource,
    { max_bytes, max_nodes, max_depth, },
  )
}

///|
pub fn notion_database_read_snapshots_relation_specification(
  resources : Array[String],
  snapshots : Array[@catalog.NotionDatabaseReadSnapshot],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_views : Int32,
  max_alias_work : Int32,
) -> Result[String, @catalog.NotionReadSnapshotIssue] {
  if resources.length() != snapshots.length() {
    return Err(@catalog.InvalidSnapshot)
  }
  if max_views < 0 || max_alias_work < 0 {
    return Err(@catalog.InvalidLimits)
  }
  // Bound the temporary pair backing before constructing it. The Catalog
  // owner charges all alias occurrences and comparisons under the same cap.
  if resources.length() > max_views || resources.length() > max_alias_work {
    return Err(@catalog.BudgetExceeded)
  }
  let views = []
  for index in 0..<resources.length() {
    views.push((resources[index], snapshots[index]))
  }
  @catalog.notion_database_read_snapshots_relation_specification(
    views,
    { max_bytes, max_nodes, max_depth, },
    max_views,
    max_alias_work,
  )
}

///|
#export_name("notionDatabaseReadSnapshotsRelationSpecification")
pub fn notion_database_read_snapshots_relation_specification__js(
  js_arg_0 : FixedArray[String],
  js_arg_1 : FixedArray[@catalog.NotionDatabaseReadSnapshot],
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> Result[String, @catalog.NotionReadSnapshotIssue] {
  let js_boundary_export_result = notion_database_read_snapshots_relation_specification(
    Array::from_fixed_array(js_arg_0),
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
  )
  js_boundary_export_result
}
