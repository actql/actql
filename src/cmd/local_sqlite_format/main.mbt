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
  })
  println(roster.stringify())
}
