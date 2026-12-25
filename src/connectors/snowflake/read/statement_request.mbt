///|
pub let statement_collection_path : String = "/api/v2/statements"

///|
pub struct StatementRequestId {
  priv wire : String
}

///|
pub struct StatementRequestMaterial {
  request_id : StatementRequestId
  submit_path : String
  body : String
  max_request_bytes : Int32
}

///|
pub(all) enum StatementHttpRequest {
  Submit(String, String)
  Observe(String)
}

///|
/// Project the Host's original acquisition occurrence to the SQL API request
/// UUID. This value is used only in requestId. The Host keeps the full CID
/// for the credential scope and the original Run.
pub fn statement_request_id_for_invocation(
  invocation_cid : String,
) -> StatementRequestId {
  let digest = @sha.digest(
    @utf8.encode("actql-snowflake-sql-api-request/0.1:" + invocation_cid),
  )
  let uuid = Array::makei(16, index => digest[index])
  // RFC 9562, Appendix B.2: version 8 and the standard variant.
  uuid[6] = ((uuid[6].to_int() & 0x0f) | 0x80).to_byte()
  uuid[8] = ((uuid[8].to_int() & 0x3f) | 0x80).to_byte()
  let hex = @sha.hex_bytes(Bytes::from_array(uuid))
  let wire = hex.unsafe_substring(start=0, end=8) +
    "-" +
    hex.unsafe_substring(start=8, end=12) +
    "-" +
    hex.unsafe_substring(start=12, end=16) +
    "-" +
    hex.unsafe_substring(start=16, end=20) +
    "-" +
    hex.unsafe_substring(start=20, end=32)
  { wire, }
}

///|
fn admit_statement_request_id(
  value : String,
) -> Result[StatementRequestId, StatementIssue] {
  if value.length() != 36 {
    return Err(InvalidSettings)
  }
  for index in 0..<36 {
    let character = value[index]
    if index == 8 || index == 13 || index == 18 || index == 23 {
      if character != '-' {
        return Err(InvalidSettings)
      }
    } else if !((character >= '0' && character <= '9') ||
      (character >= 'a' && character <= 'f') ||
      (character >= 'A' && character <= 'F')) {
      return Err(InvalidSettings)
    }
  }
  Ok({ wire: value, })
}

///|
/// Encode the original handle as one bounded path segment. Never follow a
/// server-supplied status URL or interpret a handle as path/query syntax.
fn statement_handle_path(
  handle : String,
  partition : Int32?,
  max_bytes : Int32,
) -> Result[String, StatementIssue] {
  // Standard URL construction removes exact dot segments, including %2E.
  // Keep the valid opaque observation, but issue no changed-handle candidate.
  if handle == "." || handle == ".." {
    return Err(UnrepresentableHandle)
  }
  let prefix = statement_collection_path + "/"
  let suffix = match partition {
    Some(value) => "?partition=" + value.to_string()
    None => ""
  }
  if prefix.length() > max_bytes ||
    suffix.length() > max_bytes - prefix.length() {
    return Err(InvalidSettings)
  }
  let remaining = max_bytes - prefix.length() - suffix.length()
  match @http.encode_async_query_component(handle, remaining) {
    Some(encoded) => Ok(prefix + encoded + suffix)
    None => Err(InvalidSettings)
  }
}

///|
/// Construct provider request material from the original selected columns.
/// The caller retains acquisition, authorization and the response budget.
pub fn prepare_statement_request_material(
  projection : @description.ReadProjection,
  column_contract : (Int32) -> @contract.Contract?,
  request_id : StatementRequestId,
  warehouse : String,
  role : String,
  timeout_seconds : Int32,
  max_request_bytes : Int32,
) -> Result[StatementRequestMaterial, StatementIssue] {
  if warehouse.is_empty() ||
    role.is_empty() ||
    warehouse.contains("\u0000") ||
    role.contains("\u0000") ||
    timeout_seconds <= 0 ||
    max_request_bytes <= 0 ||
    @scalar.admit_utf8_length(warehouse, max_request_bytes) is Err(_) ||
    @scalar.admit_utf8_length(role, max_request_bytes) is Err(_) {
    return Err(InvalidSettings)
  }
  let mut date_output = false
  let mut utc_output = false
  for index, _ in @description.read_projection_fields(projection) {
    guard column_contract(index) is Some(contract) else {
      return Err(InvalidSettings)
    }
    match contract.shape {
      @contract.Date => date_output = true
      @contract.Timestamp => utc_output = true
      _ => ()
    }
  }
  let body = try {
    // Five root values, one parameter object and at most four parameters fit
    // the existing structural bound. Old non-temporal request bytes stay exact.
    // This structural encoding bound is not a physical allocation grant.
    let writer = @encode.writer(max_request_bytes, 16, 4)
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "parameters")
    @encode.begin_ordered_object(writer)
    if date_output {
      @encode.ordered_key(writer, "date_output_format")
      @encode.string_value(writer, "YYYY-MM-DD")
    }
    @encode.ordered_key(writer, "multi_statement_count")
    @encode.string_value(writer, "1")
    if utc_output {
      @encode.ordered_key(writer, "timestamp_ltz_output_format")
      @encode.string_value(writer, "YYYY-MM-DD\"T\"HH24:MI:SS.FF9\"Z\"")
      @encode.ordered_key(writer, "timezone")
      @encode.string_value(writer, "UTC")
    }
    @encode.end_object(writer)
    @encode.ordered_key(writer, "role")
    @encode.string_value(writer, role)
    @encode.ordered_key(writer, "statement")
    @encode.string_value(
      writer,
      @description.read_projection_statement(projection),
    )
    @encode.ordered_key(writer, "timeout")
    @encode.number_value(writer, timeout_seconds.to_double())
    @encode.ordered_key(writer, "warehouse")
    @encode.string_value(writer, warehouse)
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(InvalidSettings)
  }
  let path = statement_collection_path + "?requestId=" + request_id.wire
  if path.length() > max_request_bytes {
    return Err(InvalidSettings)
  }
  Ok({ request_id, submit_path: path, body, max_request_bytes, })
}

///|
pub fn statement_request_material(
  prepared : StatementRequestMaterial,
  kind : @http.AsyncQueryPhase[Int32],
  handle : String?,
) -> Result[StatementHttpRequest, StatementIssue] {
  match kind {
    SubmitQuery => Ok(Submit(prepared.submit_path, prepared.body))
    PollQuery | ReadQueryPage(_) => {
      guard handle is Some(handle) else { return Err(InvalidResponse) }
      let partition = match kind {
        ReadQueryPage(index) => Some(index)
        _ => None
      }
      statement_handle_path(handle, partition, prepared.max_request_bytes).map(path => {
        Observe(path)
      })
    }
  }
}
