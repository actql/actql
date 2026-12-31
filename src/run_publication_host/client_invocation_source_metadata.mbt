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
    guard invocation_source_growth(bytes, nodes, max_wire_bytes, max_nodes)
      is Some(additional) &&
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

///|
fn invocation_source_growth(
  bytes : Int32,
  nodes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
) -> Int64? {
  client_protocol_metadata_construction_bytes(
    Int32::max(bytes - max_bytes, 0),
    Int32::max(nodes - max_nodes, 0).to_int64(),
  ).map(cost => cost.0)
}

///|
/// The original Store has already admitted the bounded Source holding. Scan
/// its sealed wire without constructing the tree, then charge the same Read
/// for the excess over the live issuer's allowance before admitting its CID.
pub fn restore_client_invocation_source_evidence(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  reserve : (Int64) -> Bool raise?,
) -> @publication.RunEvidenceValue? raise? {
  admit_client_invocation_source_evidence(
    wire,
    max_bytes,
    max_nodes,
    max_depth,
    (bytes, nodes, _) => {
      guard invocation_source_growth(bytes, nodes, max_bytes, max_nodes)
        is Some(extra) else {
        return false
      }
      reserve(extra)
    },
  )
}

///|
fn admit_client_invocation_source_evidence(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  reserve : (Int32, Int32, Int32) -> Bool raise?,
) -> @publication.RunEvidenceValue? raise? {
  let limit = @publication.SourceCapture.limit()
  guard max_bytes > 0 &&
    max_nodes > 0 &&
    max_depth > 0 &&
    client_journal_nested_json_preflight(
      wire,
      max_input_bytes=limit,
      max_nodes=limit,
      max_depth~,
    )
    is Some((bytes, _, nodes, depth)) &&
    reserve(bytes, nodes, depth) &&
    @publication.admit_run_evidence_value(
      "source_evidence",
      wire,
      Int32::max(bytes, max_bytes),
      Int32::max(nodes, max_nodes),
      max_depth,
    )
    is Ok(value) &&
    @publication.run_evidence_value_json(value) == wire else {
    return None
  }
  Some(value)
}
