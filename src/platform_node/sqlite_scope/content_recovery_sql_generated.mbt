// Generated from scripts/generate-local-sqlite-format.mts.

///|
const CREATE_PENDING_CONTENT_INDEX : String = "CREATE INDEX IF NOT EXISTS main.actql_captured_content_pending ON actql_records(record_key) WHERE namespace = 'captured_content' AND revision = 0"

///|
const READ_PENDING_CONTENT : String = "SELECT record_key, CASE WHEN length(body) <= ? THEN body END AS body FROM main.actql_records INDEXED BY actql_captured_content_pending WHERE namespace = 'captured_content' AND revision = 0 AND record_key >= ? ORDER BY record_key LIMIT 1"
