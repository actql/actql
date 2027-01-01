///|
/// Close the actual Content completion under the same Run and admitted
/// Definition. Acquired input brings the checked original Source observation;
/// Model observations still require the joint capture path. An Effect Run can
/// borrow these observations, but they grant no approval or apply receipt and
/// do not establish its Effect completion or terminal success.
pub fn issue_client_serialization_invocation(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : ClientSerializationGeneration,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  let source_free = @strategy.graph_source_free_inputs_complete(run.owner.graph)
  guard client_serialization_generation_source_observations_for(generation, run)
    is Some(named) &&
    source_free == named.is_empty() else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_source_coverage"),
    )
  }
  issue_client_serialization_invocation_with_sources(
    run,
    definition,
    generation,
    named.map(entry => entry.1),
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Close Content against the authenticated Source inventory selected by its
/// caller. Effect completion passes the Run's full receipt inventory here.
fn issue_client_serialization_invocation_with_sources(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : ClientSerializationGeneration,
  acquired : Array[@publication.ModelSourceObservation],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  if check_client_compiled_run_definition(run, definition) is Err(_) ||
    @publication.publication_contract_identity(definition) !=
    @publication.publication_contract_identity(generation.definition) ||
    client_serialization_generation_output_for(generation, run) is None {
    return Err(@publication.RunEvidenceReferenceMismatch("content_generation"))
  }
  guard client_compiled_run_serialization(run) is Some(component) &&
    client_compiled_run_infers(run).is_empty() &&
    @publication.bound_content_generation_value(generation.evidence)
    is Some(evidence) &&
    @publication.bound_content_generation_availability(generation.evidence)
    is Some(availability) else {
    return Err(@publication.RunEvidenceReferenceMismatch("content_generation"))
  }
  let source_free = @strategy.graph_source_free_inputs_complete(run.owner.graph)
  if source_free != acquired.is_empty() {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_source_coverage"),
    )
  }
  let capture_interval = @publication.model_source_observation_interval(
    acquired,
  )
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(@publication.RunEvidenceEncoding)
  }
  let body = try {
    @encode.begin_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-observation-set/0.1")
    @encode.key(writer, "invocation_template_cid")
    @encode.string_value(
      writer,
      @publication.run_evidence_value_identity(run.template),
    )
    for field in ["source_evidence_cids", "captured_input_artifact_cids"] {
      @encode.key(writer, field)
      @encode.begin_array(writer)
      if field == "source_evidence_cids" {
        for value in acquired {
          @encode.string_value(
            writer,
            @publication.model_source_observation_fields(value).0,
          )
        }
      }
      @encode.end_array(writer)
    }
    @encode.key(writer, "content_generation_cids")
    @encode.begin_array(writer)
    @encode.string_value(
      writer,
      @publication.run_evidence_value_identity(evidence),
    )
    @encode.end_array(writer)
    @encode.key(writer, "consistency")
    @encode.string_value(
      writer,
      if source_free {
        "no_external_sources"
      } else {
        "independent_snapshots"
      },
    )
    for field in ["capture_started_at", "capture_completed_at"] {
      @encode.key(writer, field)
      match capture_interval {
        Some((started, completed)) =>
          @encode.string_value(
            writer,
            if field == "capture_started_at" {
              started
            } else {
              completed
            },
          )
        None => @encode.null_value(writer)
      }
    }
    @encode.key(writer, "data_policy_cid")
    @encode.string_value(
      writer,
      @publication.captured_effect_dependency_body_cid(component.policy),
    )
    @encode.key(writer, "replayability")
    @encode.begin_object(writer)
    @encode.key(writer, "materialized")
    @encode.bool_value(writer, true)
    @encode.key(writer, "availability_evidence_cids")
    @encode.begin_array(writer)
    @encode.string_value(writer, availability)
    @encode.end_array(writer)
    @encode.end_object(writer)
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(@publication.RunEvidenceEncoding)
  }
  let observation = match
    @publication.seal_run_evidence_value(
      "observation_set", body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication.issue_run_invocation_from_originals(
    run.template,
    observation,
    @publication.NoModelSlots,
    @publication.OriginalContentGenerations([generation.evidence]),
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map(invocation => (observation, invocation))
}

///|
pub fn client_serialization_generation_evidence_for(
  generation : ClientSerializationGeneration,
  run : ClientCompiledRun,
) -> @publication.RunEvidenceValue? {
  if !client_serialization_generation_available_for(generation, run) {
    return None
  }
  @publication.bound_content_generation_value(generation.evidence)
}

///|
pub fn client_serialization_generation_derivation_for(
  generation : ClientSerializationGeneration,
  run : ClientCompiledRun,
) -> @publication.RunEvidenceValue? {
  if !client_serialization_generation_available_for(generation, run) {
    return None
  }
  @publication.bound_content_generation_derivation(generation.evidence)
}
