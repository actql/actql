///|
/// Record a test-only interval on the installed Node Host's existing physical
/// diagnostic boundary. A point carries no request or Source data.
pub extern "js" fn project_file_store_timing(
  point : String,
  edge : String,
) -> Unit =
  #| (point, edge) => { if (typeof projectFileStoreTiming === "function") projectFileStoreTiming(point, edge); }
