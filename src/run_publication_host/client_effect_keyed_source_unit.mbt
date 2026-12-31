///|
/// Complete Source-only keyed Unit semantics. Both the direct capture and the
/// full completed lookup remain provenance of the actual computed producer.
/// This is neither a SingleSourceUnit nor a Model contribution/observation.
struct ClientEffectKeyedSourceUnit {
  parent : ClientEffectKeyedOriginal
  lookup : ClientKeyedLookupInput
  completed : ClientEffectKeyedGenericCompletion
  host : @strategy.CapturedEffectRunDAG
  invocation : ClientEffectLocalInvocation
  scope : @publication.PublicationContract
  relations : Array[String]
  retention : @publication.PublicationContract
}

///|
/// Retained Unit H1/R8 and its relation/source/scope arrays and construction
/// tuples coexist with the encoded local invocation. All protocol, captured
/// rows and body strings remain owned by their existing lookup/Read.
pub fn client_effect_keyed_source_unit_construction_inventory() -> @execution.PreparationRepresentationUnits {
  let arrays = @execution.preparation_array_representation(3L, 6L, true).unwrap()
  {
    record_headers: arrays.record_headers + 5L,
    reference_slots: arrays.reference_slots + 13L,
    scalar_words: arrays.scalar_words + 4L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
fn client_effect_keyed_source_completed(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
) -> Bool {
  parent.generic is Some(state) &&
  client_effect_keyed_generic_completed(parent, lookup, state)
}

///|
fn client_effect_keyed_source_host_matches(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  host : @strategy.CapturedEffectRunDAG,
) -> Bool {
  guard client_effect_keyed_source_completed(parent, lookup) &&
    client_keyed_acquisition_coordinates(parent.keyed) is Some((_, task, _)) &&
    lookup.read is Some(read) &&
    parent.keyed.composed_model_input_slot() is Some(input) &&
    client_keyed_lookup_dag_matches(
      lookup,
      @strategy.captured_effect_run_dag(host),
    ) else {
    return false
  }
  @strategy.captured_effect_keyed_supplied_input_matches(
    @strategy.captured_effect_run_dag(host),
    task,
    input,
    read,
  )
}

///|
fn emit_client_effect_keyed_observation(
  parent : ClientEffectKeyedOriginal,
  state : ClientEffectKeyedGenericState,
  completed : ClientEffectKeyedGenericCompletion,
  started_at : String,
  completed_at : String,
  self_cid : String?,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "capture_completed_at")
  @encode.string_value(writer, completed_at)
  @encode.key(writer, "capture_started_at")
  @encode.string_value(writer, started_at)
  @encode.key(writer, "captured_input_artifact_cids")
  @encode.begin_array(writer)
  @encode.end_array(writer)
  @encode.key(writer, "consistency")
  @encode.string_value(writer, "independent_snapshots")
  @encode.key(writer, "data_policy_cid")
  @encode.string_value(
    writer,
    prepared_client_effect_publication_data_policy_cid(parent.prepared).unwrap(),
  )
  @encode.key(writer, "invocation_template_cid")
  @encode.string_value(
    writer,
    @publication.run_evidence_value_identity(
      client_effect_compilation_template(parent.compilation),
    ),
  )
  @encode.key(writer, "replayability")
  @encode.begin_object(writer)
  @encode.key(writer, "availability_evidence_cids")
  @encode.begin_array(writer)
  @encode.end_array(writer)
  @encode.key(writer, "materialized")
  @encode.bool_value(writer, false)
  @encode.end_object(writer)
  if self_cid is Some(cid) {
    @encode.key(writer, "observation_set_cid")
    @encode.string_value(writer, cid)
  }
  @encode.key(writer, "source_evidence_cids")
  @encode.begin_array(writer)
  for source in state.sources {
    @encode.string_value(
      writer,
      @publication.run_evidence_value_identity(source.observation),
    )
  }
  @encode.string_value(
    writer,
    @publication.run_evidence_value_identity(completed.observation.source),
  )
  @encode.end_array(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-observation-set/0.1")
  @encode.end_object(writer)
}

///|
/// Issue the Run observation from the full actual lookup and direct Source,
/// after the original installed owner has admitted its constructor geometry.
/// No Model slot, new capture, Source retry or durable ACK is synthesized.
pub fn issue_client_effect_keyed_captured_invocation(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  started_at : String,
  completed_at : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  guard parent.generic is Some(state) &&
    state.completed is Some(completed) &&
    client_effect_keyed_generic_completed(parent, lookup, state) &&
    physical_equal(parent.compilation.owner, parent.prepared) &&
    parent.compilation.compiled.infers.is_empty() &&
    parent.compilation.compiled.serialization is None &&
    physical_equal(parent.definition, run_definition) &&
    @publication.check_run_publication_program_binding(
      admission,
      run_definition,
      prepared_client_effect_computation_definition_cid(parent.prepared),
      prepared_client_effect_computation_semantics_cid(parent.prepared),
      prepared_client_effect_computation_environment_cid(parent.prepared),
    )
    is Ok(_) &&
    prepared_client_effect_publication_data_policy_cid(parent.prepared)
    is Some(_) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("keyed_effect_original"),
    )
  }
  if before_body is Some(back) {
    let shape = try {
      let measure = @encode.construction_measuring_writer(
        max_bytes, max_nodes, max_depth,
      )
      emit_client_effect_keyed_observation(
        parent,
        state,
        completed,
        started_at,
        completed_at,
        Some("sha256:" + "0".repeat(64)),
        measure,
      )
      @encode.finish_construction_measurement(measure)
    } catch {
      _ => return Err(@publication.RunEvidenceEncoding)
    }
    if !back("observation_set", shape) ||
      !client_effect_keyed_source_completed(parent, lookup) {
      return Err(
        @publication.RunEvidenceReferenceMismatch("keyed_effect_construction"),
      )
    }
    // The existing Run invocation issuer owns a second sealed body. Measure
    // its exact fixed grammar before either body is built; only the future
    // observation CID is represented by its canonical SHA-256 width.
    let invocation_shape = try {
      let measure = @encode.construction_measuring_writer(
        max_bytes, max_nodes, max_depth,
      )
      @encode.begin_object(measure)
      @encode.key(measure, "invocation_template_cid")
      @encode.string_value(
        measure,
        @publication.run_evidence_value_identity(
          client_effect_compilation_template(parent.compilation),
        ),
      )
      @encode.key(measure, "observation_set_cid")
      @encode.string_value(measure, "sha256:" + "0".repeat(64))
      @encode.key(measure, "invocation_cid")
      @encode.string_value(measure, "sha256:" + "0".repeat(64))
      @encode.key(measure, "version")
      @encode.string_value(measure, "actql-run-invocation/0.1")
      @encode.end_object(measure)
      @encode.finish_construction_measurement(measure)
    } catch {
      _ => return Err(@publication.RunEvidenceEncoding)
    }
    if !back("run_invocation", invocation_shape) ||
      !client_effect_keyed_source_completed(parent, lookup) {
      return Err(
        @publication.RunEvidenceReferenceMismatch("keyed_effect_construction"),
      )
    }
  }
  let body = try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    emit_client_effect_keyed_observation(
      parent,
      state,
      completed,
      started_at,
      completed_at,
      None,
      writer,
    )
    @encode.finish(writer)
  } catch {
    _ => return Err(@publication.RunEvidenceEncoding)
  }
  let observation = match
    @publication.seal_run_evidence_value(
      "observation_set", body, max_bytes, max_nodes, max_depth,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let invocation = match
    @publication.issue_run_invocation_from_originals(
      client_effect_compilation_template(parent.compilation),
      observation,
      @publication.NoModelSlots,
      @publication.NoContentGenerations,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard client_effect_keyed_source_completed(parent, lookup) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("retired_keyed_effect_original"),
    )
  }
  Ok((observation, invocation))
}

///|
pub fn client_effect_keyed_source_unit_invocation(
  value : ClientEffectKeyedSourceUnit,
) -> ClientEffectLocalInvocation {
  value.invocation
}

///|
fn client_effect_keyed_source_unit_current(
  value : ClientEffectKeyedSourceUnit,
) -> Bool {
  // Artifact publication follows Compute. Its Source closure retains the
  // exact successful completion even after the internal JOIN output port is
  // reclaimed. Active execution/read eligibility remains a separate gate.
  guard client_effect_keyed_source_completed(value.parent, value.lookup) &&
    client_keyed_acquisition_coordinates(value.parent.keyed)
    is Some((_, task, _)) &&
    value.lookup.read is Some(read) &&
    value.parent.keyed.composed_model_input_slot() is Some(input) &&
    value.lookup.holding is Some(holding) &&
    client_keyed_lookup_dag_matches(
      value.lookup,
      @strategy.captured_effect_run_dag(value.host),
    ) else {
    return false
  }
  @strategy.captured_effect_completed_input_matches(
    value.host,
    task,
    input,
    read,
    custody_current=() => @execution.supplied_relation_read_available(read),
  ) &&
  !value.lookup.closed &&
  (value.lookup.read is Some(same) && physical_equal(same, read)) &&
  (value.lookup.holding is Some(same) && physical_equal(same, holding)) &&
  @resources.holding_available(value.parent.ledger, holding) &&
  value.parent.generic is Some(state) &&
  state.completed is Some(same) &&
  physical_equal(value.completed, same)
}

///|
/// Only newly composed metadata. Complete lookup DATA is already retained by
/// its same original completion/export and must accompany these two bodies.
pub fn client_effect_keyed_source_unit_metadata_bodies(
  value : ClientEffectKeyedSourceUnit,
) -> Array[(String, String, String)] {
  [
    (
      "acquisition_scope",
      @publication.publication_contract_identity(value.scope),
      @publication.publication_contract_json(value.scope),
    ),
    (
      "result_retention_policy",
      @publication.publication_contract_identity(value.retention),
      @publication.publication_contract_json(value.retention),
    ),
  ]
}

///|
/// Borrow only the already-admitted inventory frozen on this SAME completed
/// Source lookup before its reservation became a holding. Return its existing
/// Option and Array themselves: no export, admission, wire copy, new container
/// or durable ACK. Caller publication still binds its checked Run data policy;
/// these original bodies may only accompany the same custody/time bounds.
pub fn client_effect_keyed_cached_dependency_bodies(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  retention : @publication.PublicationContract,
) -> Array[@publication.CapturedEffectDependencyBody]? {
  parent.generic.bind(state => {
    client_effect_keyed_generic_cached_dependency_bodies(
      parent, lookup, state, retention,
    )
  })
}
