///|
/// Original checked acquisition kind, not a Query/Whole conversion, read
/// grant or another resource owner. Installed callers retain these originals.
pub(all) enum ClientDirectSourceOriginal {
  QuerySourceOriginal(@planning.QueryRequirement)
  WholeSourceOriginal(@acquisition.SourceAcquisition)
}

///|
/// Bind complete mixed Direct Source observations to the SAME Effect Run.
/// Model and generation observations retain their distinct existing issuers.
pub fn issue_client_effect_direct_sources_invocation(
  prepared : PreparedClientEffectComputation,
  compilation : ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  occurrences : ClientDirectAcquisitionOccurrences,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  if !physical_equal(compilation.owner, prepared) ||
    !client_direct_acquisition_occurrences_match_effect_program(
      occurrences, prepared,
    ) ||
    bind_prepared_client_effect_run(prepared, admission, definition) is Err(_) {
    return Err(@publication.RunEvidenceReferenceMismatch("effect_run"))
  }
  if !compilation.compiled.infers.is_empty() {
    return Err(@publication.RunEvidenceReferenceMismatch("model_capture"))
  }
  if compilation.compiled.serialization is Some(_) {
    return Err(@publication.RunEvidenceReferenceMismatch("content_generation"))
  }
  issue_client_direct_source_observation(
    client_effect_program_view(prepared),
    client_effect_compilation_template(compilation),
    occurrences,
    captures,
    identities,
    originals,
    sources,
    inputs,
    authority_scope_cid,
    data_policy_cid,
    capture_started_at,
    capture_completed_at,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn issue_client_direct_source_observation(
  prepared : PreparedClientProgram,
  template : @publication.RunEvidenceValue,
  occurrences : ClientDirectAcquisitionOccurrences,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  prepare_client_direct_source_observation(
    prepared, template, occurrences, captures, identities, originals, sources, inputs,
    authority_scope_cid, data_policy_cid, capture_started_at, capture_completed_at,
    max_wire_bytes, max_nodes, max_depth,
  ).map(value => (value.observation, value.invocation))
}

///|
fn prepare_client_direct_source_observation(
  prepared : PreparedClientProgram,
  template : @publication.RunEvidenceValue,
  occurrences : ClientDirectAcquisitionOccurrences,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientDirectSourceObservation, @publication.RunEvidenceValueIssue] {
  let original = match
    prepare_client_direct_source_inputs(
      prepared, occurrences, captures, identities, originals, sources, inputs, authority_scope_cid,
      data_policy_cid, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (observation, invocation) = match
    issue_client_captured_observation_from_template(
      template,
      sources.map(@publication.run_evidence_value_identity),
      data_policy_cid,
      capture_started_at,
      capture_completed_at,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ original, observation, invocation, })
}

///|
/// Retain the originals admitted once for this same Run; this is no completion.
pub fn prepare_client_effect_direct_sources_publication(
  prepared : PreparedClientEffectComputation,
  compilation : ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  occurrences : ClientDirectAcquisitionOccurrences,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientEffectDirectSourcesPublication,
  @publication.RunEvidenceValueIssue,
] {
  if !physical_equal(compilation.owner, prepared) ||
    !client_direct_acquisition_occurrences_match_effect_program(
      occurrences, prepared,
    ) ||
    bind_prepared_client_effect_run(prepared, admission, definition) is Err(_) {
    return Err(@publication.RunEvidenceReferenceMismatch("effect_run"))
  }
  if !compilation.compiled.infers.is_empty() {
    return Err(@publication.RunEvidenceReferenceMismatch("model_capture"))
  }
  if compilation.compiled.serialization is Some(_) {
    return Err(@publication.RunEvidenceReferenceMismatch("content_generation"))
  }
  prepare_client_direct_source_observation(
    client_effect_program_view(prepared),
    client_effect_compilation_template(compilation),
    occurrences,
    captures,
    identities,
    originals,
    sources,
    inputs,
    authority_scope_cid,
    data_policy_cid,
    capture_started_at,
    capture_completed_at,
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map(value => {
    owner: prepared,
    source: value,
    run_definition_cid: @publication.publication_contract_identity(definition),
  })
}

///|
// Early Unit input coverage belongs to the original checked Direct census.
// A later correlated read is still required by its own Model/Content owner;
// it cannot prevent publication of an already completed upstream Unit.
// Final Run observation deliberately keeps the complete Source-only guard.
fn client_direct_source_input_coverage(
  prepared : PreparedClientProgram,
  occurrences : ClientDirectAcquisitionOccurrences,
  count : Int32,
  preconsumer : Bool,
) -> Bool {
  if !preconsumer {
    return client_direct_observations_cover_sources(prepared, count)
  }
  let original = match occurrences.program {
    DirectPure(owner) => physical_equal(owner, prepared)
    DirectEffect(owner) =>
      physical_equal(client_effect_program_view(owner).graph, prepared.graph)
  }
  original &&
  count > 0 &&
  client_direct_acquisition_occurrence_count(occurrences) == count &&
  occurrences.coordinates.length() == count
}

///|
/// Validate each original Source once for either a Source-only Run or a Unit
/// preceding Models. Final Run observation issuance remains a separate step.
fn prepare_client_direct_source_inputs(
  prepared : PreparedClientProgram,
  occurrences : ClientDirectAcquisitionOccurrences,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  preconsumer~ : Bool = false,
) -> Result[ClientDirectSourceInputs, @publication.RunEvidenceValueIssue] {
  if max_wire_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(@publication.RunEvidenceInvalidLimits)
  }
  let count = captures.length()
  if count < 1 ||
    count > max_nodes ||
    identities.length() != count ||
    originals.length() != count ||
    sources.length() != count ||
    inputs.length() != count ||
    !client_direct_source_input_coverage(
      prepared, occurrences, count, preconsumer,
    ) {
    return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
  }
  if client_direct_acquisition_occurrence_count(occurrences) != count {
    return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
  }
  let publication_policy = prepared_client_publication_data_policy_cid(prepared)
  for index, capture in captures {
    let identity = identities[index]
    let original = originals[index]
    let source = sources[index]
    let input = inputs[index]
    guard client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, ordinal, task)) &&
      prepared_client_captured_task_source_matches(prepared, capture, task) &&
      @query.captured_source_relation_identity_matches_source(identity, capture) else {
      return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
    }
    let facts = match original {
      QuerySourceOriginal(requirement) => {
        if !client_captured_task_tuple_matches(
            prepared, capture, identity, requirement, task,
          ) ||
          !@query.captured_source_matches_query(
            capture,
            @planning.query_material_owner(
              @planning.query_requirement_material(requirement),
            ),
          ) {
          return Err(@publication.RunEvidenceReferenceMismatch("source_task"))
        }
        match @planning.query_requirement_source_evidence_facts(requirement) {
          Some(value) => value
          None =>
            return Err(
              @publication.RunEvidenceReferenceMismatch("source_policy"),
            )
        }
      }
      WholeSourceOriginal(acquisition) => {
        if !client_source_acquisition_matches_program(
            prepared, stage, ordinal, acquisition,
          ) ||
          !@query.captured_source_matches_input_acquisition(
            capture, acquisition,
          ) {
          return Err(@publication.RunEvidenceReferenceMismatch("source_task"))
        }
        match @planning.source_acquisition_evidence_facts(acquisition) {
          Some(value) => value
          None =>
            return Err(
              @publication.RunEvidenceReferenceMismatch("source_policy"),
            )
        }
      }
    }
    if !@publication.run_evidence_value_fits(
        source, max_wire_bytes, max_nodes, max_depth,
      ) ||
      !@publication.run_evidence_value_fits(
        input, max_wire_bytes, max_nodes, max_depth,
      ) {
      return Err(@publication.RunEvidenceInvalidWire)
    }
    if publication_policy != Some(data_policy_cid) {
      return Err(
        @publication.RunEvidenceReferenceMismatch("publication_data_policy"),
      )
    }
    if @publication.admit_completed_source_input_logical(
        input,
        @query.captured_source_relation_logical_cid(identity),
        @query.captured_source_relation_schema_cid(identity),
        facts.source_contract_cid,
        "{\"stable\":false,\"keys\":[]}",
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
      is Err(_) ||
      @publication.admit_completed_source_observation_binding(
        source,
        input,
        facts.source_ref,
        facts.source_contract_cid,
        authority_scope_cid,
        facts.source_data_policy_cid,
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
      is Err(_) {
      return Err(@publication.RunEvidenceReferenceMismatch("source_evidence"))
    }
  }
  // An earlier Source may be retired by a later original liveness callback.
  if !captures.all(@query.captured_source_available) {
    return Err(@publication.RunEvidenceReferenceMismatch("source_task"))
  }
  Ok({
    occurrences,
    captures: captures.copy(),
    identities: identities.copy(),
    originals: originals.copy(),
    sources: sources.copy(),
    inputs: inputs.copy(),
    data_policy_cid,
  })
}

///|
/// Retain Source inputs for actual completed producer Units. Model/Content
/// completion is neither claimed nor required by this pre-consumer entrance.
pub fn prepare_client_effect_source_unit_inputs(
  prepared : PreparedClientEffectComputation,
  compilation : ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  occurrences : ClientDirectAcquisitionOccurrences,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientEffectSourceUnitInputs, @publication.RunEvidenceValueIssue] {
  if !physical_equal(compilation.owner, prepared) ||
    !client_direct_acquisition_occurrences_match_effect_program(
      occurrences, prepared,
    ) ||
    bind_prepared_client_effect_run(prepared, admission, definition) is Err(_) {
    return Err(@publication.RunEvidenceReferenceMismatch("effect_run"))
  }
  prepare_client_direct_source_inputs(
    client_effect_program_view(prepared),
    occurrences,
    captures,
    identities,
    originals,
    sources,
    inputs,
    authority_scope_cid,
    data_policy_cid,
    max_wire_bytes,
    max_nodes,
    max_depth,
    preconsumer=true,
  ).map(source => {
    owner: prepared,
    source,
    run_definition_cid: @publication.publication_contract_identity(definition),
  })
}

///|
/// Complete the original Source inventory for a Pure Run whose keyed Source
/// depends on a predecessor. The typed observation must already be bound to
/// the pending consumer. No receipt is created from a checked plan alone.
pub fn issue_client_compiled_selected_keyed_invocation(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  run : @strategy.CapturedDAG,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  keyed : ClientKeyedLookupObservation,
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  let prepared = compiled.owner
  let lookup = keyed.lookup
  guard compiled.compilation is Tasks(compilation) &&
    compilation.infers.is_empty() &&
    compilation.serialization is None &&
    bind_client_task_run(prepared, compilation, compiled.admission, definition)
    is Ok(_) &&
    client_keyed_acquisition_matches_program(lookup.left.acquisition, prepared) &&
    lookup.left.selected is Some((original_run, consumer, step)) &&
    physical_equal(original_run, run) &&
    @strategy.next_captured_task(run) == Some(consumer) &&
    lookup.read is Some(read) else {
    return Err(@publication.RunEvidenceReferenceMismatch("task_run"))
  }
  let occurrences = match
    select_client_direct_acquisition_occurrences(prepared, max_nodes) {
    Ok(value) => value
    Err(_) =>
      return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
  }
  let checked = @strategy.graph_program(prepared.graph)
  let count = @checked.source_execution_count(checked)
  if count > max_nodes {
    return Err(@publication.RunEvidenceInvalidLimits)
  }
  let mut selections = 0
  let mut keyed_checks = 0
  for index in 0..<count {
    let check = @checked.source_execution_at(checked, index).unwrap()
    match @checked.source_execution_kind(check) {
      @checked.HostCombination => selections += 1
      @checked.KeyedRequest(_) => {
        if !physical_equal(check, lookup.left.acquisition.check) {
          return Err(
            @publication.RunEvidenceReferenceMismatch("source_coverage"),
          )
        }
        keyed_checks += 1
      }
      _ => ()
    }
  }
  if keyed_checks != 1 || selections != captures.length() + 1 {
    return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
  }
  match
    prepare_client_direct_source_inputs(
      prepared,
      occurrences,
      captures,
      identities,
      originals,
      sources,
      inputs,
      authority_scope_cid,
      data_policy_cid,
      max_wire_bytes,
      max_nodes,
      max_depth,
      preconsumer=true,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  for index, capture in captures {
    let (_, _, task) = client_direct_acquisition_occurrence_at(
      occurrences, index,
    ).unwrap()
    let admitted = match originals[index] {
      QuerySourceOriginal(_) =>
        @strategy.captured_task_source_matches(run, task, capture)
      WholeSourceOriginal(acquisition) => {
        guard @acquisition.source_acquisition_input(acquisition)
          is @pipeline.Input(port) else {
          return Err(@publication.RunEvidenceReferenceMismatch("source_task"))
        }
        @strategy.captured_source_input_original_matches(
          run,
          task,
          port,
          capture,
          after_completion=true,
        )
      }
    }
    if !admitted {
      return Err(@publication.RunEvidenceReferenceMismatch("source_task"))
    }
  }
  guard @strategy.graph_task_selected_step(
      @strategy.captured_dag_graph(run),
      consumer,
    ) ==
    Some(step) &&
    @strategy.captured_effect_keyed_supplied_input_matches(
      run, consumer, 1, read,
    ) &&
    client_keyed_lookup_observation_originals(keyed) is Some((input, source, _)) &&
    @planning.keyed_source_evidence_facts(lookup.left.acquisition.facts)
    is Some(facts) &&
    @publication.admit_completed_source_observation_binding(
      source,
      input,
      facts.source_ref,
      facts.source_contract_cid,
      authority_scope_cid,
      facts.source_data_policy_cid,
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Ok(_) &&
    @strategy.next_captured_task(run) == Some(consumer) else {
    return Err(@publication.RunEvidenceReferenceMismatch("source_evidence"))
  }
  let evidence = sources.map(@publication.run_evidence_value_identity)
  evidence.push(@publication.run_evidence_value_identity(source))
  issue_client_captured_observation_from_template(
    client_task_compilation_template(compilation),
    evidence,
    data_policy_cid,
    capture_started_at,
    capture_completed_at,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}
