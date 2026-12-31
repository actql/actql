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
  retained_source_metadata~ : Int64,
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
    retained_source_metadata~,
    keyed=None,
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
  retained_source_metadata~ : Int64,
  keyed~ : ClientKeyedLookupObservation?,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  prepare_client_direct_source_observation(
    prepared,
    template,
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
    retained_source_metadata~,
    keyed~,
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
  retained_source_metadata~ : Int64,
  keyed~ : ClientKeyedLookupObservation?,
) -> Result[ClientDirectSourceObservation, @publication.RunEvidenceValueIssue] {
  prepare_client_observed_direct_sources(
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
    retained_source_metadata~,
    keyed~,
  ).bind(pair => {
    let (original, source_cids) = pair
    issue_client_captured_observation_from_template(
      template, source_cids, data_policy_cid, capture_started_at, capture_completed_at,
      max_wire_bytes, max_nodes, max_depth,
    ).map(value => { original, observation: value.0, invocation: value.1, })
  })
}

///|
fn prepare_client_observed_direct_sources(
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
  retained_source_metadata~ : Int64,
  keyed~ : ClientKeyedLookupObservation?,
) -> Result[
  (ClientDirectSourceInputs, Array[String]),
  @publication.RunEvidenceValueIssue,
] {
  let original = match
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
      retained_source_metadata~,
      preconsumer=keyed is Some(_),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let source_cids = sources.map(@publication.run_evidence_value_identity)
  if keyed is Some(value) {
    let facts = @planning.keyed_source_evidence_facts(
      value.lookup.left.acquisition.facts,
    )
    guard facts is Some(facts) &&
      @publication.admit_completed_source_observation_binding(
        value.source,
        value.input,
        facts.source_ref,
        facts.source_contract_cid,
        authority_scope_cid,
        facts.source_data_policy_cid,
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
      is Ok(_) &&
      client_keyed_lookup_observation_originals(value) is Some(_) else {
      return Err(@publication.RunEvidenceReferenceMismatch("source_evidence"))
    }
    source_cids.push(@publication.run_evidence_value_identity(value.source))
  }
  Ok((original, source_cids))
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
  retained_source_metadata~ : Int64,
  keyed~ : (ClientEffectKeyedOriginal, ClientKeyedLookupInput)? = None,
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
  if keyed is Some((parent, lookup)) {
    guard physical_equal(parent.prepared, prepared) &&
      physical_equal(parent.compilation, compilation) &&
      physical_equal(parent.definition, definition) &&
      captures.length() > 1 &&
      client_effect_keyed_lookup_sources_match(lookup, parent, captures) &&
      parent.generic is Some(state) &&
      state.sources.length() == sources.length() &&
      state.sources.length() == identities.length() &&
      state.sources.length() == inputs.length() else {
      return Err(
        @publication.RunEvidenceReferenceMismatch(
          "keyed_effect_source_coverage",
        ),
      )
    }
    for index, source in state.sources {
      if !physical_equal(source.identity, identities[index]) ||
        !physical_equal(source.logical, inputs[index]) ||
        !physical_equal(source.observation, sources[index]) {
        return Err(
          @publication.RunEvidenceReferenceMismatch(
            "keyed_effect_source_original",
          ),
        )
      }
    }
    let original = match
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
        retained_source_metadata~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    return issue_client_effect_keyed_captured_invocation(
      parent, lookup, admission, definition, capture_started_at, capture_completed_at,
      max_wire_bytes, max_nodes, max_depth,
    ).map(pair => {
      owner: prepared,
      content: None,
      source: { original, observation: pair.0, invocation: pair.1, },
      run_definition_cid: @publication.publication_contract_identity(definition),
    })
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
    retained_source_metadata~,
    keyed=None,
  ).map(value => {
    owner: prepared,
    content: None,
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
  occurrences.bindings.length() == count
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
  retained_source_metadata~ : Int64,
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
  guard client_invocation_source_metadata_fits(
    sources, inputs, max_wire_bytes, max_nodes, max_depth, retained_source_metadata,
  ) else {
    return Err(@publication.RunEvidenceInvalidWire)
  }
  let publication_policy = prepared_client_publication_data_policy_cid(prepared)
  for index, capture in captures {
    let identity = identities[index]
    let original = originals[index]
    let source = sources[index]
    let input = inputs[index]
    guard client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, ordinal, task)) &&
      (if original is WholeSourceOriginal(_) {
        client_task_source_owner_matches(prepared, capture, task)
      } else {
        prepared_client_captured_task_source_matches(prepared, capture, task)
      }) &&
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
          !@query.captured_source_matches_selected_acquisition(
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
  retained_source_metadata~ : Int64,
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
    retained_source_metadata~,
  ).map(source => {
    owner: prepared,
    source,
    run_definition_cid: @publication.publication_contract_identity(definition),
  })
}
