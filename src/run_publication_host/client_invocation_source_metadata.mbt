///|
/// Quote the additional live metadata for the original sealed Source bodies.
/// The Invocation geometry already funds the baseline amount for each body.
/// Read the original encoder's measurements without parsing or emitting again.
pub fn client_invocation_source_metadata_growth(
  sources : Array[@publication.RunEvidenceValue],
  max_wire_bytes : Int32,
  max_nodes : Int32,
) -> Int64? {
  if max_wire_bytes < 1 || max_nodes < 1 {
    return None
  }
  let mut total = 0L
  for source in sources {
    guard @publication.run_evidence_value_name(source) == "source_evidence" &&
      @publication.run_evidence_value_wire_usage(source)
      is Some((bytes, nodes, _)) else {
      return None
    }
    let extra_bytes = Int32::max(bytes - max_wire_bytes, 0)
    let extra_nodes = Int32::max(nodes - max_nodes, 0)
    guard client_protocol_metadata_construction_bytes(
        extra_bytes,
        extra_nodes.to_int64(),
      )
      is Some((additional, _)) &&
      @execution.checked_preparation_add_product(total, additional, 1L)
      is Some(next) else {
      return None
    }
    total = next
  }
  Some(total)
}

///|
fn client_invocation_source_metadata_fits(
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_source_metadata : Int64,
) -> Bool {
  client_invocation_source_metadata_growth(sources, max_wire_bytes, max_nodes)
  is Some(required) &&
  required <= retained_source_metadata &&
  inputs.all(input => {
    @publication.run_evidence_value_fits(
      input, max_wire_bytes, max_nodes, max_depth,
    )
  })
}
