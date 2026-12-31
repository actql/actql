///|
// Serial construction borrows the existing Lookup reservation. The backing
// of returned documents stays live across the next writer. Writer, parser and
// hash workspace is reusable only after that constructor has returned.
priv struct KeyedSourceProtocolFunding {
  phase : KeyedProtocolConstruction
  measurement : Int64
  mut retained : Int64
  mut refusal : ClientKeyedRequestIssue?
}

///|
fn KeyedSourceProtocolFunding::reserve(
  self : Self,
  retention : Int64,
  workspace : Int64,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let phase = self.phase
  guard @execution.checked_preparation_add_product(self.retained, retention, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      retained,
      Int64::max(workspace, self.measurement),
      1L,
    )
    is Some(execution) &&
    @execution.execution_capacity(retained, execution) is Some(next) else {
    return Err(Assembly("capacity_overflow"))
  }
  keyed_lookup_body_grow(
    phase.lookup,
    phase.basis_retained,
    phase.basis_execution,
    phase.controls,
    Some(next),
    check_unchanged=true,
  ).map(_ => self.retained = retained)
}

///|
fn KeyedSourceProtocolFunding::before_evidence(
  self : Self,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Bool {
  let result = match
    keyed_source_protocol_document_capacity(bytes, nodes, depth) {
    Some((retained, workspace)) => self.reserve(retained, workspace)
    None => Err(Assembly("capacity_overflow"))
  }
  match result {
    Ok(_) => true
    Err(issue) => {
      self.refusal = Some(issue)
      false
    }
  }
}

///|
fn KeyedSourceProtocolFunding::before_contract(
  self : Self,
  name : String,
  shape : @encode.EncodingConstructionGeometry,
) -> Bool {
  guard @publication.publication_contract_sealed_usage(name, shape)
    is Some((bytes, nodes, depth)) else {
    self.refusal = Some(Assembly("capacity_overflow"))
    return false
  }
  self.before_evidence(bytes, nodes, depth)
}

///|
fn KeyedSourceProtocolFunding::reserve_request(
  self : Self,
  shape : @encode.EncodingConstructionGeometry,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let bytes = shape.bytes.to_int64()
  guard @execution.preparation_representation_cost({
      record_headers: 3L,
      reference_slots: 1L,
      scalar_words: 3L,
      owned_utf16_units: bytes + 71L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    keyed_source_protocol_document_capacity(
      shape.bytes,
      shape.nodes,
      shape.depth,
    )
    is Some((_, workspace)) else {
    return Err(Assembly("capacity_overflow"))
  }
  self.reserve(retained, workspace)
}

///|
fn KeyedSourceProtocolFunding::issue_request(
  self : Self,
  original : ClientInferSourceOriginal,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  encoding_issue : ClientKeyedRequestIssue,
) -> Result[(@encode.EncodedDocument, String), ClientKeyedRequestIssue] {
  match original {
    Query(requirement) => {
      let material = @planning.query_requirement_material(requirement)
      Ok(
        (
          @planning.query_material_request(material),
          @planning.query_material_cids(material).0,
        ),
      )
    }
    Whole(input) => {
      let request = @acquisition.source_acquisition_request(input)
      let shape = match
        @acquisition.parameterized_request_canonical_geometry(
          request, max_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Wire(issue))
      }
      match self.reserve_request(shape) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let document = match
        @acquisition.parameterized_request_canonical_document(
          request, max_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Wire(issue))
      }
      match @sha.text_hex(@encode.document_text(document)) {
        Ok(hash) => Ok((document, "sha256:" + hash))
        Err(_) => Err(encoding_issue)
      }
    }
  }
}

///|
fn KeyedSourceProtocolFunding::reserve_contracts(
  self : Self,
  contracts : Array[(String, @encode.EncodingConstructionGeometry)],
) -> Result[Unit, ClientKeyedRequestIssue] {
  let mut retained = 0L
  let mut peak = 0L
  for (name, shape) in contracts {
    guard @publication.publication_contract_sealed_usage(name, shape)
      is Some((bytes, nodes, depth)) &&
      keyed_source_protocol_document_capacity(bytes, nodes, depth)
      is Some((keep, scratch)) &&
      @execution.checked_preparation_add_product(retained, keep, 1L)
      is Some(total) &&
      @execution.checked_preparation_add_product(total, scratch, 1L)
      is Some(construction) else {
      return Err(Assembly("capacity_overflow"))
    }
    retained = total
    peak = Int64::max(peak, construction)
  }
  self.reserve(retained, peak - retained)
}

///|
// The span-free canonical document survives; its original wire and self CID
// survive beside it. The same inventory units as keyed dependency admission
// cover the transient writer, parser, canonical projection and digest. Charge
// that workspace once, beside all simultaneously live document backing.
fn keyed_source_protocol_document_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> (Int64, Int64)? {
  guard bytes > 0 &&
    nodes > 0 &&
    depth >= 0 &&
    @source.json_tree_retained_construction_extent(
      nodes,
      nodes - 1,
      nodes,
      0,
      bytes.to_int64(),
      keep_spans=false,
    )
    is Some(tree) &&
    @execution.preparation_representation_cost({
      record_headers: tree.record_headers + 8L,
      reference_slots: tree.reference_slots + 24L,
      scalar_words: tree.scalar_words + 8L,
      owned_utf16_units: tree.owned_utf16_units + bytes.to_int64() + 71L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    keyed_protocol_codec_capacity(bytes, nodes, depth, 0L)
    is Some((_, workspace)) else {
    return None
  }
  Some((retained, workspace))
}

///|
// Only measuring-writer controls are needed before the first emission.
// The closed protocol objects have fixed field counts. The checked Request
// borrows its original ordered Values; its top-level key census is explicit.
fn keyed_source_protocol_measurement_bytes(
  request_fields : Int32,
  max_depth : Int32,
) -> Int64? {
  guard max_depth > 0 &&
    request_fields.to_int64() + max_depth.to_int64() + 32L <= 2147483647L &&
    @encode.measuring_writer_construction_extent(
      request_fields + max_depth + 32,
      max_depth,
    )
    is Some(writer) else {
    return None
  }
  let preflight = @source.json_source_preflight_control_extent()
  @execution.preparation_representation_cost({
    record_headers: writer.record_headers + preflight.record_headers + 16L,
    reference_slots: writer.reference_slots + preflight.reference_slots + 32L,
    scalar_words: writer.scalar_words + preflight.scalar_words + 32L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
fn[T] with_measured_keyed_protocol_construction(
  lookup : ClientKeyedLookupInput,
  slots : Int64,
  max_nodes : Int32,
  max_depth : Int32,
  live_keys : Int32,
  controls : Int64,
  build : (KeyedSourceProtocolFunding) -> Result[
    KeyedProtocolBuilt[T],
    ClientKeyedRequestIssue,
  ],
  adopt : (T) -> Result[Unit, ClientKeyedRequestIssue],
) -> Result[SettledKeyedProtocolMetadata[T], ClientKeyedRequestIssue] {
  guard keyed_source_protocol_measurement_bytes(live_keys, max_depth)
    is Some(measurement) else {
    return Err(Assembly("capacity_overflow"))
  }
  let phase = match
    grow_keyed_lookup_protocol_metadata(
      lookup,
      0,
      slots,
      extra_controls=controls,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  with_keyed_protocol_phase(
    phase,
    max_nodes,
    max_depth,
    phase => {
      let funding : KeyedSourceProtocolFunding = {
        phase,
        measurement,
        retained: 0L,
        refusal: None,
      }
      funding.reserve(0L, 0L).bind(_ => build(funding))
    },
    adopt,
  )
}

///|
fn KeyedSourceProtocolFunding::reserve_source_contracts(
  self : Self,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, ClientKeyedRequestIssue] {
  @publication.source_unit_metadata_construction_geometry(
    [observation],
    [logical],
    [@query.captured_source_relation_row_count(identity)],
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    include_union=false,
  )
  .map_err(issue => ClientKeyedRequestIssue::Identity(issue))
  .bind(values => self.reserve_contracts(values))
}

///|
fn KeyedSourceProtocolFunding::issue_native_contract(
  self : Self,
  kind : String,
  encoding : ClientKeyedRequestIssue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Result[@publication.PublicationContract, ClientKeyedRequestIssue] {
  let (bytes, nodes, depth) = @publication.measure_publication_contract_body(
    kind, max_bytes, max_nodes, max_depth, emit,
  ) catch {
    _ => return Err(encoding)
  }
  if !self.before_evidence(bytes, nodes, depth) {
    return Err(self.refusal.unwrap_or(encoding))
  }
  let wire = try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    errdefer @encode.cancel_writer(writer)
    emit(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(encoding)
  }
  native_lookup_seal(kind, wire, max_bytes, max_nodes, max_depth)
}

///|
fn KeyedSourceProtocolFunding::issue_retention(
  self : Self,
  retention : @publication.PublicationContract,
  policy : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.PublicationContract, ClientKeyedRequestIssue] {
  match
    @publication.result_retention_policy_construction_geometry(
      retention, policy, max_bytes, max_nodes, max_depth,
    ) {
    Ok(Some(shape)) =>
      match self.reserve_contracts([("result_retention_policy", shape)]) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
    Ok(None) => ()
    Err(issue) => return Err(Identity(@publication.Contract(issue)))
  }
  @publication.issue_result_retention_for_data_policy(
    retention, policy, max_bytes, max_nodes, max_depth,
  ).map_err(issue => Identity(@publication.Contract(issue)))
}
