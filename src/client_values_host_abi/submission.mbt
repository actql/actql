///|
#export_name("clientValuesHostSubmittedIntent")
pub fn client_values_host_submitted_intent(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @host.ClientSubmittedIntent? {
  match
    @host.prepare_client_submitted_intent(wire, max_bytes, max_nodes, max_depth) {
    Ok(intent) => Some(intent)
    Err(_) => None
  }
}
