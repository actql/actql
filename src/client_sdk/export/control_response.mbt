///|
#export_name("controlResponseWireLimit")
pub fn control_response_wire_limit() -> Int {
  @client.control_response_wire_limit()
}

///|
#export_name("resourceResponseWireLimit")
pub fn resource_response_wire_limit(payload_bytes : Int) -> Int {
  @client.resource_response_wire_limit(payload_bytes)
}

///|
#export_name("reviewResponseWireLimit")
pub fn review_response_wire_limit(payload_bytes : Int) -> Int {
  @client.review_response_wire_limit(payload_bytes)
}

///|
extern "js" fn throw_control_response_limit() -> Double =
  "() => { throw new Error('HostControlResponseLimit'); }"

///|
#export_name("countControlResponseBytes")
pub fn count_control_response_bytes(
  limit : Double,
  previous : Double,
  incoming : Double,
) -> Double {
  match @client.count_control_response_bytes(limit, previous, incoming) {
    Some(total) => total
    None => throw_control_response_limit()
  }
}
