///|
/// Issue and bind the invocation as one fixed transition. No caller-supplied
/// invocation or serialized CID can substitute for this exact per-Run result.
/// The semantic issuer is unchanged; selected BND remain restrictions only.
pub fn issue_program_publication_invocation(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  data_policy_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  ClientClosedValuesPreparationIssue,
] {
  match
    begin_program_publication_invocation(owner, prepared, compiled, definition) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    @publication_host.issue_client_compiled_source_free_invocation(
      compiled, definition, data_policy_cid, max_wire_bytes, max_nodes, max_depth,
    ) {
    Err(issue) => Err(PublicationInvocation(issue))
    Ok((evidence, invocation)) => {
      owner.publication_definition = Some(definition)
      owner.publication_invocation = Some(invocation)
      Ok((evidence, invocation))
    }
  }
}

///|
/// Publish Content from the original scheduled source-free task. The admitted
/// graph and exact generation are required before claiming the invocation.
pub fn issue_scheduled_source_free_content_invocation(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  captured : @strategy.CapturedDAG,
  generation : @publication_host.ClientSerializationGeneration,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  ClientClosedValuesPreparationIssue,
] {
  guard owner.source_free_captured is Some(original) &&
    physical_equal(original, captured) &&
    !@publication_host.prepared_client_has_checked_sources(prepared) &&
    installed_managed_run_compilation_original(owner, prepared)
    is Some(@publication_host.Tasks(compilation)) &&
    @publication_host.client_compiled_run_matches_tasks(
      compiled, prepared, compilation,
    ) &&
    compilation.infers.is_empty() &&
    compilation.serialization is Some(component) &&
    @strategy.captured_task_completed(captured, component.task) &&
    @publication_host.client_serialization_generation_capture_for(
      generation, compiled, definition,
    )
    is Some(_) else {
    return Err(ForeignOriginal)
  }
  match
    begin_program_publication_invocation(owner, prepared, compiled, definition) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  finish_program_serialization_invocation(
    owner, prepared, compiled, definition, generation, max_wire_bytes, max_nodes,
    max_depth,
  )
}

///|
fn begin_program_publication_invocation(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[Unit, ClientClosedValuesPreparationIssue] {
  match managed_run_publication_body(owner, prepared) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !@publication_host.client_compiled_run_matches(compiled, prepared) ||
    !@publication_host.client_compiled_run_has_original_definition(
      compiled, definition,
    ) {
    return Err(ForeignOriginal)
  }
  if owner.publication_invocation_started {
    return Err(WrongPhase)
  }
  owner.publication_invocation_started = true
  Ok(())
}

///|
/// Captured Whole File evidence from the same adopted Run. The caller must
/// retain the original publication issuer for the duration of this binding.
pub(all) struct ClientModelPublicationSources {
  captures : Array[@query.CapturedInputSource]
  evidence : Array[@publication.RunEvidenceValue]
  lookup : @publication_host.ClientKeyedLookupInput?
  started_at : String
  completed_at : String
}

///|
/// Adopt the original Model issuer on the same captured Run. Whole File
/// publication also checks each actual capture against its installed plan.
pub fn bind_program_model_publication_invocation(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  captured : @strategy.CapturedDAG,
  observation : @publication.RunEvidenceValue,
  invocation : @publication.PublicationContract,
  inputs : Array[String],
  policy_cid : String,
  source_inputs~ : ClientModelPublicationSources?,
  terminal_content~ : @publication_host.ClientSerializationGeneration?,
) -> Result[Unit, ClientClosedValuesPreparationIssue] {
  guard owner.source_free_captured is Some(original) &&
    physical_equal(original, captured) &&
    installed_managed_run_compilation_original(owner, prepared)
    is Some(@publication_host.Tasks(compilation)) &&
    @publication_host.client_compiled_run_matches_tasks(
      compiled, prepared, compilation,
    ) &&
    !compilation.infers.is_empty() &&
    inputs.length() == compilation.infers.length() &&
    @publication_host.client_compiled_run_infer_observation_policy(compiled) ==
    Some(policy_cid) else {
    return Err(ForeignOriginal)
  }
  let content = match (compilation.serialization, terminal_content) {
    (None, None) => []
    (Some(_), Some(generation)) if @publication_host.client_task_compilation_terminal_model_content(
        compilation,
      )
      is Some(_) => {
      guard @publication_host.client_serialization_generation_capture_for(
          generation, compiled, definition,
        )
        is Some(original) else {
        return Err(ForeignOriginal)
      }
      [original]
    }
    _ => return Err(ForeignOriginal)
  }
  let (source_evidence, capture_interval) = match
    (owner.captured_preparation, source_inputs) {
    (None, None) if !@publication_host.prepared_client_has_checked_sources(
        prepared,
      ) => ([], None)
    (Some(plan), Some(sources)) => {
      guard physical_equal(plan.prepared, prepared) &&
        physical_equal(plan.request, owner.request) &&
        installed_source_captures_match_run(
          plan,
          captured,
          sources.captures,
          after_completion=true,
        ) else {
        return Err(ForeignOriginal)
      }
      let count = sources.captures.length()
      match sources.lookup {
        None => {
          guard sources.evidence.length() == count else {
            return Err(ForeignOriginal)
          }
        }
        Some(lookup) => {
          guard sources.evidence.length() - count == 1 &&
            @publication_host.client_model_keyed_lookup_publication_original(
              lookup, captured, compiled, definition,
            )
            is Some(done) &&
            @publication.run_evidence_value_identity(sources.evidence[count]) ==
            @publication.run_evidence_value_identity(done.source) else {
            return Err(ForeignOriginal)
          }
        }
      }
      (sources.evidence, Some((sources.started_at, sources.completed_at)))
    }
    _ => return Err(ForeignOriginal)
  }
  if !@publication.model_invocation_matches(
      @publication_host.client_compiled_run_template(compiled),
      observation,
      invocation,
      inputs,
      policy_cid,
      source_evidence~,
      capture_interval~,
      content~,
    ) {
    return Err(ForeignOriginal)
  }
  match
    begin_program_publication_invocation(owner, prepared, compiled, definition) {
    Err(issue) => Err(issue)
    Ok(_) => {
      owner.publication_definition = Some(definition)
      owner.publication_invocation = Some(invocation)
      Ok(())
    }
  }
}

///|
/// Retire the same semantic aliases after the Native publication child is
/// done. The original Model still owns the issuer and its independent cleanup.
pub fn retire_program_model_publication_invocation(
  owner : ClientInstalledManagedRun,
  invocation : @publication.PublicationContract,
) -> Bool {
  guard owner.publication_invocation is Some(original) &&
    physical_equal(original, invocation) else {
    return false
  }
  clear_managed_run_publication(owner)
  true
}

///|
/// Bind the original captured inventory to the same adopted Run exactly once.
/// Immutable evidence DATA cannot replace the checked capture/Plan lineage.
pub fn issue_program_captured_publication_invocation(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  requirements : Array[@planning.QueryRequirement],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  keyed : @publication_host.ClientKeyedLookupObservation?,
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
  ClientClosedValuesPreparationIssue,
] {
  guard owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, owner.request) else {
    return Err(ForeignOriginal)
  }
  match
    begin_program_publication_invocation(owner, prepared, compiled, definition) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let issued = if plan.whole_sources.is_empty() {
    @publication_host.issue_client_compiled_captured_invocation(
      compiled,
      definition,
      captures,
      identities,
      requirements,
      sources,
      inputs,
      keyed,
      authority_scope_cid,
      data_policy_cid,
      capture_started_at,
      capture_completed_at,
      max_wire_bytes,
      max_nodes,
      max_depth,
      retained_source_metadata~,
    )
  } else {
    guard plan.direct_occurrences is Some(occurrences) &&
      captured_publication_source_originals(plan, captures, requirements)
      is Some(originals) else {
      return Err(ForeignOriginal)
    }
    @publication_host.issue_client_compiled_direct_sources_invocation(
      compiled,
      definition,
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
    )
  }
  match issued {
    Err(issue) => Err(PublicationInvocation(issue))
    Ok((evidence, invocation)) => {
      guard managed_run_publication_body(owner, prepared) is Ok(_) &&
        captures.all(@query.captured_source_available) else {
        return Err(ForeignOriginal)
      }
      owner.publication_definition = Some(definition)
      owner.publication_invocation = Some(invocation)
      Ok((evidence, invocation))
    }
  }
}

///|
fn captured_publication_source_originals(
  plan : ClientInstalledManagedCapturePlan,
  captures : Array[@query.CapturedInputSource],
  requirements : Array[@planning.QueryRequirement],
) -> Array[@publication_host.ClientDirectSourceOriginal]? {
  guard captures.length() == installed_plan_source_count(plan) &&
    requirements.length() == plan.captures.length() else {
    return None
  }
  let originals = []
  let mut packed = 0
  for index in 0..<captures.length() {
    if prepared_installed_managed_whole_source_capacity(plan, index)
      is Some(source) {
      originals.push(@publication_host.WholeSourceOriginal(source.original))
    } else {
      guard requirements.get(packed) is Some(requirement) &&
        installed_plan_query_capacity(plan, index) is Some(capacity) &&
        physical_equal(capacity.requirement, requirement) else {
        return None
      }
      originals.push(@publication_host.QuerySourceOriginal(requirement))
      packed += 1
    }
  }
  Some(originals)
}

///|
/// The scheduled Content task and the eventual publication share the
/// original Direct receipts and the same completed Lookup observation.
pub fn prepare_program_captured_serialization_sources(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  requirements : Array[@planning.QueryRequirement],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  keyed : @publication_host.ClientKeyedLookupObservation?,
  authority : String,
  policy : String,
  started : String,
  completed : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_source_metadata~ : Int64,
) -> Result[
  @publication_host.ClientSerializationCapturedInput,
  ClientClosedValuesPreparationIssue,
] {
  guard owner.captured_preparation is Some(plan) &&
    physical_equal(plan.prepared, prepared) &&
    physical_equal(plan.request, owner.request) &&
    plan.serialization is Some(component) &&
    @publication_host.client_compiled_run_serialization(compiled)
    is Some(original) &&
    physical_equal(original, component) &&
    plan.direct_occurrences is Some(occurrences) &&
    captured_publication_source_originals(plan, captures, requirements)
    is Some(originals) else {
    return Err(ForeignOriginal)
  }
  begin_program_publication_invocation(owner, prepared, compiled, definition).bind(_ => {
      @publication_host.prepare_client_compiled_serialization_source_originals(
        compiled,
        definition,
        occurrences,
        captures,
        identities,
        originals,
        sources,
        inputs,
        authority,
        policy,
        started,
        completed,
        max_bytes,
        max_nodes,
        max_depth,
        retained_source_metadata~,
        keyed~,
      )
      .map_err(issue => PublicationInvocation(issue))
      .bind(value => {
        guard managed_run_publication_body(owner, prepared) is Ok(_) &&
          captures.all(@query.captured_source_available) else {
          return Err(ForeignOriginal)
        }
        Ok(value)
      })
    },
  )
}

///|
/// Finish the invocation on the owner that began it. The generation already
/// carries its exact original Source observations.
pub fn finish_program_serialization_invocation(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : @publication_host.ClientSerializationGeneration,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  ClientClosedValuesPreparationIssue,
] {
  guard owner.publication_invocation_started &&
    owner.publication_definition is None &&
    owner.publication_invocation is None &&
    managed_run_publication_body(owner, prepared) is Ok(_) &&
    @publication_host.client_compiled_run_matches(compiled, prepared) else {
    return Err(ForeignOriginal)
  }
  @publication_host.issue_client_serialization_invocation(
    compiled, definition, generation, max_bytes, max_nodes, max_depth,
  )
  .map_err(issue => PublicationInvocation(issue))
  .bind(pair => {
    guard managed_run_publication_body(owner, prepared) is Ok(_) else {
      return Err(ForeignOriginal)
    }
    owner.publication_definition = Some(definition)
    owner.publication_invocation = Some(pair.1)
    Ok(pair)
  })
}

///|
/// Issue only the terminal generation of this adopted Request/Run. Retain
/// the single publication transition before the generation's availability
/// callback may reenter. Neither caller-authored invocation DATA nor a
/// released prefix can become publication evidence.
pub fn issue_program_terminal_serialization_invocation(
  owner : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : @publication_host.ClientSerializationGeneration,
  demand : ClientSerializationOutputDemand,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    @publication.BoundContentGeneration,
  ),
  ClientClosedValuesPreparationIssue,
] {
  guard owner.content is SerializationContent(selected) &&
    selected.terminal_output is Some(original_demand) &&
    physical_equal(original_demand, demand) &&
    demand.result_limits is Some(_) &&
    physical_equal(selected.request, request) &&
    physical_equal(owner.request, request) &&
    physical_equal(selected._observed_compiled, compiled) &&
    physical_equal(selected._observed_definition, definition) &&
    terminal_serialization_run_matches(
      owner,
      request,
      selected.prepared,
      compiled,
      definition,
    ) &&
    owner.serialization_prefix is Some(prefix) &&
    !prefix.released else {
    return Err(ForeignOriginal)
  }
  if owner.publication_invocation_started {
    return Err(WrongPhase)
  }
  owner.publication_invocation_started = true
  if require_installed_managed_run(owner) is Err(_) {
    return Err(ForeignOriginal)
  }
  guard @publication_host.client_serialization_generation_capture_for(
      generation, compiled, definition,
    )
    is Some(content) else {
    return Err(ForeignOriginal)
  }
  let issued = @publication_host.issue_client_serialization_invocation(
    compiled, definition, generation, max_wire_bytes, max_nodes, max_depth,
  )
  let (observation, invocation) = match issued {
    Ok(value) => value
    Err(issue) => return Err(PublicationInvocation(issue))
  }
  guard owner.content is SerializationContent(original) &&
    physical_equal(original, selected) &&
    owner.serialization_prefix is Some(original_prefix) &&
    physical_equal(original_prefix, prefix) &&
    !prefix.released &&
    require_installed_managed_run(owner) is Ok(_) &&
    !prefix.released else {
    return Err(ForeignOriginal)
  }
  owner.publication_definition = Some(definition)
  owner.publication_invocation = Some(invocation)
  Ok((observation, invocation, content))
}
