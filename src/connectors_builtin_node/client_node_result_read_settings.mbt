///|
#external
pub type NodeResultReadSettings

///|
extern "js" fn node_result_read_settings(
  wire_bytes : Int32,
  row_bytes : Int32,
  contract_depth : Int32,
  frame_depth : Int32,
  frame_bytes : Int32,
  object_bytes : Double,
  window_bytes : Int32,
) -> NodeResultReadSettings =
  #|(maxWireBytes, rowBytes, contractDepth, frameDepth, frameBytes, maxObjectBytes, windowBytes) => ({
  #|  limits: Object.freeze({maxWireBytes, maxNodes: rowBytes, maxDepth: contractDepth}),
  #|  frameLimits: {maxRowBytes: rowBytes, maxDepth: frameDepth, maxFrameBytes: frameBytes},
  #|  payloadLimits: {maxFileBytes: maxObjectBytes, maxReadBytes: maxObjectBytes, windowBytes},
  #|})

///|
/// Project the installed read limits to the wire, frame, and physical payload
/// readers. The original Read Request still funds their actual constructors.
#export_name("clientNodeResultReadSettings")
pub fn client_node_result_read_settings(
  read_wire_bytes : Int32,
  row_wire_bytes : Int32,
  contract_depth : Int32,
  object_bytes : Double,
  physical_read_window : Int32,
) -> NodeResultReadSettings {
  node_result_read_settings(
    read_wire_bytes,
    row_wire_bytes,
    contract_depth,
    64,
    1024 * 1024,
    object_bytes,
    if physical_read_window <= read_wire_bytes {
      physical_read_window
    } else {
      read_wire_bytes
    },
  )
}
