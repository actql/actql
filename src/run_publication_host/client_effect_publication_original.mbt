///|
/// Exact issued DATA retained before the managed DAG exists. This does not own
/// resources or grant publication. Its fixed borrowed shape is included in the
/// original Request Effect Plan quote; it preserves the existing issuer tuple.
struct ClientEffectInvocationOriginal {
  compilation : ClientEffectCompilation
  observation : @publication.RunEvidenceValue
  invocation : @publication.PublicationContract
  generated_content : ClientSerializationGeneration?
}

///|
pub fn issue_client_effect_source_free_invocation_original(
  compilation : ClientEffectCompilation,
  policy : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientEffectInvocationOriginal, @publication.RunEvidenceValueIssue] {
  match
    issue_client_effect_source_free_invocation(
      compilation, policy, max_bytes, max_nodes, max_depth,
    ) {
    Err(issue) => Err(issue)
    Ok((observation, invocation)) =>
      Ok({ compilation, observation, invocation, generated_content: None, })
  }
}

///|
/// Preserve the checked Result owner while issuing the actual Content
/// observation for the retained encoder, checked input, and original Run.
pub fn issue_client_effect_content_invocation_original(
  compilation : ClientEffectCompilation,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : ClientSerializationGeneration,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientEffectInvocationOriginal, @publication.RunEvidenceValueIssue] {
  if !client_compiled_run_matches_effect(
      compiled,
      compilation.owner,
      compilation,
    ) ||
    !compilation.compiled.infers.is_empty() ||
    !prepared_client_effect_published_store_selected(compilation.owner) {
    return Err(@publication.RunEvidenceReferenceMismatch("local_content_run"))
  }
  guard client_serialization_generation_capture_for(
      generation, compiled, definition,
    )
    is Some(_) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("local_content_generation"),
    )
  }
  let originals = generation.captured.bind(value => value.effect_inputs)
  match originals {
    None =>
      if client_compiled_run_source_free_result_policy_body(compiled) is None {
        return Err(
          @publication.RunEvidenceReferenceMismatch("content_source_coverage"),
        )
      }
    Some(units) =>
      if !physical_equal(units.owner, compilation.owner) ||
        units.run_definition_cid !=
        @publication.publication_contract_identity(definition) ||
        !units.source.captures.all(@query.captured_source_available) {
        return Err(
          @publication.RunEvidenceReferenceMismatch("content_source_owner"),
        )
      }
  }
  issue_client_serialization_invocation(
    compiled, definition, generation, max_bytes, max_nodes, max_depth,
  ).map(pair => {
    let (observation, invocation) = pair
    {
      compilation,
      observation,
      invocation,
      generated_content: Some(generation),
    }
  })
}

///|
pub fn client_effect_invocation_original_content(
  value : ClientEffectInvocationOriginal,
) -> @publication.BoundContentGeneration? {
  value.generated_content.map(generation => generation.evidence)
}

///|
pub fn client_effect_invocation_original_observation(
  value : ClientEffectInvocationOriginal,
) -> @publication.RunEvidenceValue {
  value.observation
}

///|
pub fn client_effect_invocation_original_invocation(
  value : ClientEffectInvocationOriginal,
) -> @publication.PublicationContract {
  value.invocation
}

///|
pub fn client_effect_invocation_original_matches(
  value : ClientEffectInvocationOriginal,
  compilation : ClientEffectCompilation,
  definition : @publication.PublicationContract,
) -> Bool {
  physical_equal(value.compilation, compilation) &&
  value.generated_content.map_or(true, generation => {
    physical_equal(generation.definition, definition)
  })
}

///|
/// The actual bound Run retains these original admission/Definition objects.
/// Equal CID/bytes, another compiler, or a fresh bind cannot replace them.
pub fn client_effect_publication_originals_match(
  bound : PreparedClientEffectRun,
  prepared : PreparedClientEffectComputation,
  compilation : ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
) -> Bool {
  let original = @strategy.checked_effect_run_owner(bound.checked)
  physical_equal(bound.computation, prepared) &&
  physical_equal(compilation.owner, prepared) &&
  physical_equal(
    @effect_binding.effect_program_run_admission(original),
    admission,
  ) &&
  physical_equal(
    @effect_binding.effect_program_run_definition(original),
    definition,
  )
}

///|
pub fn client_effect_invocation_direct_sources(
  value : ClientEffectInvocationOriginal,
) -> ClientEffectDirectSourcesPublication? {
  guard value.generated_content is Some(generation) &&
    generation.captured is Some(captured) &&
    captured.effect_inputs is Some(units) else {
    return None
  }
  Some({
    owner: units.owner,
    source: {
      original: units.source,
      observation: value.observation,
      invocation: value.invocation,
    },
    run_definition_cid: units.run_definition_cid,
    content: Some(generation.evidence),
  })
}

///|
pub fn client_effect_invocation_captures(
  value : ClientEffectInvocationOriginal,
) -> Array[@query.CapturedInputSource] {
  match client_effect_invocation_direct_sources(value) {
    None => []
    Some(publication) => publication.source.original.captures.copy()
  }
}
