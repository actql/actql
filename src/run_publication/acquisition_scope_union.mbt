///|
priv enum CombinedAcquisitionScopeEntry {
  AdmittedScopeEntry(@json.CanonicalValue)
  ObservedKeyedRequest(String, String)
}

///|
/// Combine only the request inventory from admitted acquisition scopes. This
/// envelope neither grants access nor attests that any acquisition occurred;
/// the caller must retain the captured observations proving each dependency.
/// Duplicate requests share one canonical entry. Limits cover all input entries,
/// including duplicates, before the bounded inventory is sorted and encoded.
pub fn issue_combined_acquisition_scope(
  scopes : Array[PublicationContract],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((String, @encode.EncodingConstructionGeometry, Int32, Int32) -> Bool)? = None,
  observed_requests~ : (PublicationContract, Array[String])? = None,
) -> Result[PublicationContract, AcquisitionRelationIssue] {
  if scopes.is_empty() {
    return Err(WrongScope)
  }
  if max_nodes < scopes.length() {
    return Err(Encoding)
  }
  let mut remaining = max_nodes - scopes.length()
  let entries : Map[String, CombinedAcquisitionScopeEntry] = Map([])
  let keys : Array[String] = []
  for scope in scopes {
    guard scope.name == "acquisition_scope" &&
      @json.object_field(scope.value, "sources") is Some(@json.Array(array)) else {
      return Err(WrongScope)
    }
    for entry in @json.array_values(array) {
      if remaining == 0 {
        return Err(Encoding)
      }
      remaining -= 1
      let source = evidence_string(entry, "source_contract_cid").unwrap()
      let values = @json.object_field(entry, "request_values_cid")
        .bind(scope_optional_cid)
        .unwrap()
      let request_keys = @json.object_field(entry, "request_key_set_cid")
        .bind(scope_optional_cid)
        .unwrap()
      // Same ordering as the admitted 0.1 scope validator, including nulls.
      let key = scope_source_order_key(request_keys, values, source)
      if !entries.contains(key) {
        entries[key] = AdmittedScopeEntry(entry)
        keys.push(key)
      }
    }
  }
  if observed_requests is Some((keyed_scope, requests)) {
    // A concrete observed Request inherits its original keyed Source. The
    // caller has already verified captured response custody for that Request.
    guard scopes.any(scope => physical_equal(scope, keyed_scope)) &&
      @json.object_field(keyed_scope.value, "sources")
      is Some(@json.Array(items)) &&
      @json.array_count(items) == 1 &&
      @json.array_at(items, 0) is Some(entry) &&
      evidence_string(entry, "request_key_set_cid") is Some(_) &&
      evidence_string(entry, "request_values_cid") is Some(_) &&
      evidence_string(entry, "source_contract_cid") is Some(source) else {
      return Err(WrongScope)
    }
    for cid in requests {
      if remaining == 0 {
        return Err(Encoding)
      }
      guard valid_contract_cid(cid) else { return Err(WrongScope) }
      remaining -= 1
      let key = scope_source_order_key(
        scope_cid_wire(None),
        scope_cid_wire(Some(cid)),
        source,
      )
      if !entries.contains(key) {
        entries[key] = ObservedKeyedRequest(source, cid)
        keys.push(key)
      }
    }
  }
  keys.sort_by(@canonical.compare_utf16)
  seal_acquisition_scope_entries(max_bytes, max_nodes, max_depth, before_body, writer => {
    for key in keys {
      match entries[key] {
        AdmittedScopeEntry(value) => @json.emit_value(value, writer)
        ObservedKeyedRequest(source, cid) =>
          emit_acquisition_scope_entry(writer, source, Some(cid), None)
      }
    }
  })
}

///|
/// Seal the canonical empty inventory for a checked source-free computation.
pub fn issue_empty_acquisition_scope(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((String, @encode.EncodingConstructionGeometry, Int32, Int32) -> Bool)? = None,
) -> Result[PublicationContract, AcquisitionRelationIssue] {
  seal_acquisition_scope_entries(max_bytes, max_nodes, max_depth, before_body, _ => {
    ()
  })
}

///|
fn seal_acquisition_scope_entries(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((String, @encode.EncodingConstructionGeometry, Int32, Int32) -> Bool)?,
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Result[PublicationContract, AcquisitionRelationIssue] {
  if before_body is Some(back) {
    let measure = @encode.construction_key_measuring_writer(
      max_bytes, max_nodes, max_depth,
    ) catch {
      _ => return Err(Encoding)
    }
    let (shape, keys, largest) = try {
      emit_acquisition_scope_body(measure, emit)
      @encode.finish_construction_key_measurement(measure)
    } catch {
      _ => {
        @encode.cancel_writer(measure)
        return Err(Encoding)
      }
    }
    if !back("acquisition_scope", shape, keys, largest) {
      return Err(Encoding)
    }
  }
  let writer = @encode.writer(max_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  emit_acquisition_scope_body(writer, emit) catch {
    _ => return Err(Encoding)
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }
  seal_publication_contract(
    "acquisition_scope", body, max_bytes, max_nodes, max_depth,
  ).map_err(issue => AcquisitionRelationIssue::Contract(issue))
}

///|
/// Before-construction body facts for the SAME Source Unit metadata emitters.
/// Source/read/Request/Run provenance stays with the calling original owner.
/// The final union is bounded by all original entries before deduplication;
/// future CID positions use an admitted CID's fixed width, never a new identity.
pub fn source_unit_metadata_construction_geometry(
  sources : Array[RunEvidenceValue],
  inputs : Array[RunEvidenceValue],
  rows : Array[Int32],
  retention : PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  include_union~ : Bool = true,
) -> Result[
  Array[(String, @encode.EncodingConstructionGeometry)],
  AcquisitionRelationIssue,
] {
  measure_source_unit_metadata(
    sources, inputs, rows, retention, max_nodes, include_union,
    () => @encode.construction_measuring_writer(max_bytes, max_nodes, max_depth),
    @encode.finish_construction_measurement,
  )
}

///|
pub fn source_unit_metadata_key_geometry(
  sources : Array[RunEvidenceValue],
  inputs : Array[RunEvidenceValue],
  rows : Array[Int32],
  retention : PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  include_union~ : Bool = true,
) -> Result[
  Array[(String, (@encode.EncodingConstructionGeometry, Int32, Int32))],
  AcquisitionRelationIssue,
] {
  measure_source_unit_metadata(
    sources, inputs, rows, retention, max_nodes, include_union,
    () => @encode.construction_key_measuring_writer(max_bytes, max_nodes, max_depth),
    @encode.finish_construction_key_measurement,
  )
}

///|
fn[T] measure_source_unit_metadata(
  sources : Array[RunEvidenceValue],
  inputs : Array[RunEvidenceValue],
  rows : Array[Int32],
  retention : PublicationContract,
  max_nodes : Int32,
  include_union : Bool,
  create : () -> @encode.Writer raise @encode.EncodeFailure,
  finish : (@encode.Writer) -> T raise @encode.EncodeFailure,
) -> Result[
  Array[(String, T)],
  AcquisitionRelationIssue,
] {
  if sources.is_empty() ||
    sources.length() > max_nodes ||
    sources.length() != inputs.length() ||
    sources.length() != rows.length() ||
    retention.name != "result_retention_policy" {
    return Err(WrongEvidence)
  }
  let bodies : Array[(String, T)] = []
  let mut active : @encode.Writer? = None
  try {
    for index, source in sources {
      let input = inputs[index]
      if source.name != "source_evidence" ||
        input.name != "source_input_logical" ||
        rows[index] < 0 {
        return Err(WrongEvidence)
      }
      let producer = evidence_string(source.value, "source_contract_cid").unwrap()
      let policy = evidence_string(source.value, "effective_data_policy_cid").unwrap()
      if contract_string(retention, "effective_data_policy_cid") != Some(policy) {
        let writer = create()
        active = Some(writer)
        emit_result_retention_for_data_policy(writer, retention, policy)
        bodies.push(
          (
            "result_retention_policy",
            finish(writer),
          ),
        )
      }
      let writer = create()
      active = Some(writer)
      emit_acquisition_scope_body(writer, writer => {
        emit_acquisition_scope_entry(writer, producer, Some(producer), None)
      })
      bodies.push(
        ("acquisition_scope", finish(writer)),
      )
      let writer = create()
      active = Some(writer)
      emit_occurrence_ordering_evidence_body(
        producer,
        source.identity,
        "source",
        writer,
      )
      bodies.push(
        ("ordering_evidence", finish(writer)),
      )
      let writer = create()
      active = Some(writer)
      emit_acquisition_relation_body(
        writer,
        producer,
        evidence_string(input.value, "logical_relation_cid").unwrap(),
        evidence_string(input.value, "relation_schema_cid").unwrap(),
        producer,
        producer,
        retention.identity,
        policy,
        rows[index].to_int64(),
        "complete",
        "source",
        source.identity,
      )
      bodies.push(
        (
          "acquisition_relation",
          finish(writer),
        ),
      )
    }
    if !include_union {
      return Ok(bodies)
    }
    let writer = create()
    active = Some(writer)
    emit_acquisition_scope_body(writer, writer => {
      for source in sources {
        let producer = evidence_string(source.value, "source_contract_cid").unwrap()
        emit_acquisition_scope_entry(writer, producer, Some(producer), None)
      }
    })
    bodies.push(
      ("acquisition_scope", finish(writer)),
    )
    Ok(bodies)
  } catch {
    _ => {
      if active is Some(writer) {
        @encode.cancel_writer(writer)
      }
      Err(Encoding)
    }
  }
}
