///|
/// The first link is the Run. The page key ends in the Checkpoint CID, so its
/// companion rows use the same read through their primary-key range.
pub fn checkpoint_linked_page_sql(
  effect_entries : String,
  runs : String,
) -> (String, String) {
  let page_prefix =
    #|WITH checkpoint_links AS (
    #|SELECT p.record_key, p.revision, p.body AS pointer, link.key AS position,
    #|  o.namespace AS owner_namespace, o.record_key AS owner_key,
    #|  o.revision AS owner_revision, o.body AS owner_body
    #|FROM (
    #|  SELECT record_key, revision, body FROM main.actql_records
    #|  WHERE namespace = ? AND record_key > ? ORDER BY record_key LIMIT ?
    #|) AS p
    #|LEFT JOIN json_each(CASE WHEN length(p.body) <= 4096 AND json_valid(CAST(p.body AS TEXT))
    #|  THEN CASE WHEN json_array_length(CAST(p.body AS TEXT)) BETWEEN 1 AND 5 THEN CAST(p.body AS TEXT) END END) AS link
    #|LEFT JOIN main.actql_records AS o
    #|  ON o.namespace = CASE WHEN link.type = 'array' THEN json_extract(link.value, '$[0]') END
    #| AND o.record_key = CASE WHEN link.type = 'array' THEN json_extract(link.value, '$[1]') END
    #|), checkpoint_rows AS (
    #|  SELECT * FROM checkpoint_links
    #|  UNION ALL
    #|  SELECT p.record_key, p.revision, NULL, 5,
    #|    e.namespace, e.record_key, e.revision, e.body
    #|  FROM checkpoint_links AS p
  let entry_range =
    #|    AND e.record_key >= p.owner_key || '/' || substr(p.record_key, -71) || '/'
    #|    AND e.record_key < p.owner_key || '/' || substr(p.record_key, -71) || '0'
  let page = page_prefix +
    "\n  JOIN main.actql_records AS e ON e.namespace = '" +
    effect_entries +
    "'\n" +
    entry_range +
    "\n  WHERE p.position = 0 AND p.owner_namespace = '" +
    runs +
    "'\n)"
  let extent =
    #|SELECT count(*) AS rows, count(owner_key) AS owners,
    #|  coalesce(sum(length(CAST(record_key AS BLOB)) + coalesce(length(pointer), 0) +
    #|               length(CAST(owner_namespace AS BLOB)) +
    #|               length(CAST(owner_key AS BLOB)) + length(owner_body)), 0) AS bytes
    #|FROM checkpoint_rows
  let bodies =
    #|SELECT record_key, revision, pointer, owner_namespace, owner_key, owner_revision, owner_body
    #|FROM checkpoint_rows ORDER BY record_key, position, owner_key
  (page + "\n" + extent, page + "\n" + bodies)
}
