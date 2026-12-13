///|
fn format_namespace(rows : Array[Json], binding : String) -> String {
  for row in rows {
    if row is Object(entry) &&
      entry.get("formatBinding") is Some(String(value)) &&
      value == binding &&
      entry.get("name") is Some(String(name)) {
      return name
    }
  }
  abort("missing SQLite namespace binding: " + binding)
}

///|
fn main {
  let roster = @storage_namespace.roster_json()
  guard roster is Object(fields) else {
    abort("invalid storage namespace roster")
  }
  fields["recordPoint"] = Json::object({
    "observeRecord": Json::string(@batch.buffered_point_header_sql(false)),
    "observeSingletonRecord": Json::string(
      @batch.buffered_point_header_sql(true),
    ),
    "copyExactRecord": Json::string(@batch.buffered_point_copy_sql(false)),
    "copyExactSingletonRecord": Json::string(
      @batch.buffered_point_copy_sql(true),
    ),
    "observeNextRecord": Json::string(@batch.buffered_scan_header_sql()),
    "copyExactNextRecord": Json::string(@batch.buffered_scan_copy_sql()),
    "matchExactRecord": Json::string(@batch.select_exact_guards(1)),
  })
  guard fields.get("namespaces") is Some(Array(rows)) else {
    abort("missing SQLite namespace roster")
  }
  let (extent, bodies) = @batch.checkpoint_linked_page_sql(
    format_namespace(rows, "EffectLedgerEntries"),
    format_namespace(rows, "Runs"),
  )
  fields["checkpointLinkedPage"] = Json::object({
    "extent": Json::string(extent),
    "bodies": Json::string(bodies),
  })
  println(roster.stringify())
}
