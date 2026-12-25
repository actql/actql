///|
fn gcs_listing_query(
  prefix : String,
  items : Int32,
  cursor : String?,
) -> Array[(String, String)] {
  let query = [
    ("prefix", prefix),
    ("maxResults", items.to_string()),
    ("projection", "noAcl"),
  ]
  if cursor is Some(token) {
    query.push(("pageToken", token))
  }
  query
}
