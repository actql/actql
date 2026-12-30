///|
#export_name("controlResponseWireLimit")
pub fn control_response_wire_limit() -> Int32 {
  @client.control_response_wire_limit()
}

///|
#export_name("resourceResponseWireLimit")
pub fn resource_response_wire_limit(payload_bytes : Int32) -> Int32 {
  @client.resource_response_wire_limit(payload_bytes)
}

///|
#export_name("reviewResponseWireLimit")
pub fn review_response_wire_limit(payload_bytes : Int32) -> Int32 {
  @client.review_response_wire_limit(payload_bytes)
}

///|
extern "js" fn has_no_read_limit(value : JsonData) -> Bool = "value => value === undefined"

///|
#export_name("countResponseBytes")
pub fn count_response_bytes(
  limit : Double,
  previous : Double,
  incoming : Double,
  refuse : () -> Double,
) -> Double {
  match @client.count_response_bytes(limit, previous, incoming) {
    Some(total) => total
    None => refuse()
  }
}

///|
#export_name("resultReadLimit")
pub fn result_read_limit(requested : JsonData, maximum : Double) -> JsonData {
  let admitted = if has_no_read_limit(requested) {
    Some(maximum)
  } else if requested.is_number() {
    @client.result_read_limit(requested.as_number(), maximum)
  } else {
    None
  }
  match admitted {
    Some(value) => json_number(value)
    None => json_null()
  }
}

///|
#export_name("resultRowRetainedRefusal")
pub fn result_row_retained_refusal(
  size : Double,
  row_limit : Double,
  rows : Double,
  bytes : Double,
  max_rows : JsonData,
  max_bytes : JsonData,
) -> String? {
  let collection = if max_rows.is_number() && max_bytes.is_number() {
    Some((max_rows.as_number(), max_bytes.as_number()))
  } else {
    None
  }
  @client.result_row_retained_refusal(size, row_limit, rows, bytes, collection)
}
