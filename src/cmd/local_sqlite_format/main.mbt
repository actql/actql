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
  fields["reservation"] = Json::object({
    "readReservation": Json::string(@batch.SQLITE_READ_RESERVATION),
    "readCapacityUsage": Json::string(@batch.SQLITE_READ_CAPACITY_USAGE),
    "readStoreUsage": Json::string(@batch.SQLITE_READ_STORE_USAGE),
    "insertStoreUsage": Json::string(@batch.SQLITE_INSERT_STORE_USAGE),
    "insertReservation": Json::string(@batch.SQLITE_INSERT_RESERVATION),
    "replaceReservation": Json::string(@batch.SQLITE_REPLACE_RESERVATION),
    "deleteReservation": Json::string(@batch.SQLITE_DELETE_RESERVATION),
    "insertCapacityUsage": Json::string(@batch.SQLITE_INSERT_CAPACITY_USAGE),
    "replaceCapacityUsage": Json::string(@batch.SQLITE_REPLACE_CAPACITY_USAGE),
    "deleteCapacityUsage": Json::string(@batch.SQLITE_DELETE_CAPACITY_USAGE),
    "replaceStoreUsage": Json::string(@batch.SQLITE_REPLACE_STORE_USAGE),
  })
  println(roster.stringify())
}
