///|
extern "js" fn bound_number(
  bounds : JsBigQueryHttpValue,
  key : String,
) -> Double =
  #|(bounds, key) => typeof bounds[key] === "number" ? bounds[key] : NaN

///|
extern "js" fn bound_integer_text(
  bounds : JsBigQueryHttpValue,
  key : String,
) -> String =
  #|(bounds, key) => typeof bounds[key] === "bigint" ? bounds[key].toString() : ""

///|
fn invalid_read_limits() -> BigQueryHttpFailure {
  HttpFailure(@node_journal.coded_error("InvalidBigQueryReadLimits"))
}

///|
fn read_count(
  bounds : JsBigQueryHttpValue,
  key : String,
  allow_zero~ : Bool = false,
) -> Int32 raise BigQueryHttpFailure {
  let number = bound_number(bounds, key)
  if !(number == number.floor() && number >= 0.0 && number <= 2147483647.0) ||
    (!allow_zero && number == 0.0) {
    raise invalid_read_limits()
  }
  number.to_int()
}

///|
fn read_integer(
  bounds : JsBigQueryHttpValue,
  key : String,
  allow_zero~ : Bool = false,
) -> Int64 raise BigQueryHttpFailure {
  let value : Int64 = @string.from_str(bound_integer_text(bounds, key)) catch {
    _ => raise invalid_read_limits()
  }
  if value < 0L || (!allow_zero && value == 0L) {
    raise invalid_read_limits()
  }
  value
}

///|
priv struct BigQueryHttpLimits {
  query : @catalog.QueryLimits
  max_pages : Int32
  max_results : Int32
  timeout_ms : Int32
  max_requests : Int32
  max_request_bytes : Int32
  max_secret_bytes : Int32
  poll_delay_ms : Int32
  maximum_bytes_billed : Int64
}

///|
fn read_http_limits(
  bounds : JsBigQueryHttpValue,
) -> BigQueryHttpLimits raise BigQueryHttpFailure {
  let query : @catalog.QueryLimits = {
    description: {
      max_bytes: read_count(bounds, "maxBytes"),
      max_nodes: read_count(bounds, "maxNodes"),
      max_depth: read_count(bounds, "maxDepth"),
      max_fields: read_count(bounds, "maxFields"),
      max_name_bytes: read_count(bounds, "maxNameBytes"),
      max_schema_bytes: read_count(bounds, "maxSchemaBytes"),
    },
    max_rows: read_count(bounds, "maxRows", allow_zero=true),
    max_total_rows: read_integer(bounds, "maxTotalRows", allow_zero=true),
    max_value_nodes: read_count(bounds, "maxValueNodes"),
    max_value_text_bytes: read_count(bounds, "maxValueTextBytes"),
    max_job_bytes: read_count(bounds, "maxJobBytes"),
    max_page_token_bytes: read_count(bounds, "maxPageTokenBytes"),
  }
  {
    query,
    max_pages: read_count(bounds, "maxPages"),
    max_results: read_count(bounds, "maxResults"),
    timeout_ms: read_count(bounds, "timeoutMs", allow_zero=true),
    max_requests: read_count(bounds, "maxRequests"),
    max_request_bytes: read_count(bounds, "maxRequestBytes"),
    max_secret_bytes: read_count(bounds, "maxSecretBytes"),
    poll_delay_ms: read_count(bounds, "pollDelayMs", allow_zero=true),
    maximum_bytes_billed: read_integer(bounds, "maximumBytesBilled"),
  }
}
