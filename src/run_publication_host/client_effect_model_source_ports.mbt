///|
// Match an already admitted original to the checked Source occurrence. This
// reads original metadata only: no parse, Source current callback or admission.
fn model_effect_source_original_matches_check(
  original : ClientInferSourceOriginal,
  check : @checked.SourceExecution,
) -> Bool {
  let subject = @checked.source_execution_subject(check)
  guard @checked.source_execution_kind(check) is @checked.CarrierResponse &&
    subject.request is @acquisition.Direct(mode, _) else {
    return false
  }
  match original {
    Whole(acquisition) =>
      physical_equal(@acquisition.source_acquisition_mode(acquisition), mode) &&
      @context.program_identity_stage_requests(subject.owner, subject.stage).map(requests => {
          physical_equal(
            requests,
            @acquisition.source_acquisition_owner(acquisition),
          )
        },
      ) ==
      Some(true) &&
      @acquisition.source_acquisition_source_index(acquisition) == subject.input
    Query(requirement) => {
      let (stage, input) = @planning.query_requirement_site(requirement)
      physical_equal(
        @planning.query_requirement_program(requirement),
        subject.owner,
      ) &&
      @context.program_identity_stage_at(subject.owner, subject.stage).map(value => {
        @program_refs.stage_definition_id(
          @context.stage_identity_definition(value),
        )
      }) ==
      Some(stage) &&
      @acquisition.declaration(subject.source).input_name == input
    }
  }
}

///|
// A Result's existing policy retains its full original Source ancestry,
// including multiple Sources in one producer. Never equate Source count with
// Result-port count or reconstruct a dependency graph from serialized DATA.
fn model_effect_result_port_policy(
  program : @checked.CheckedProgram,
  interface : @checked.BuiltResultInterface,
) -> @checked.PublicationSourcePolicy? {
  let site = @context.result_import_type_site(interface.row)
  guard site.requirement is @context.Result(_, predecessor, _) else {
    return None
  }
  let identity = @checked.source_identity(program)
  for stage in 0..<@checked.unit_count(program) {
    if @context.program_identity_stage_at(identity, stage).map(value => {
        physical_equal(value, predecessor)
      }) !=
      Some(true) {
      continue
    }
    for
      index in 0..<@checked.unit_publication_count(program, stage).unwrap_or(0) {
      let result = @checked.unit_publication_at(program, stage, index).unwrap()
      if @checked.publication_result_name(result) == interface.result_name {
        return @checked.publication_source_policy(result)
      }
    }
  }
  None
}

///|
fn model_effect_result_port_source(
  program : @checked.CheckedProgram,
  interface : @checked.BuiltResultInterface,
  original : ClientInferSourceOriginal,
) -> @checked.SourceExecution? {
  guard model_effect_result_port_policy(program, interface) is Some(policy) else {
    return None
  }
  for source in 0..<@checked.publication_policy_source_count(policy) {
    let check = @checked.publication_policy_source_at(policy, source).unwrap()
    if model_effect_source_original_matches_check(original, check) {
      return Some(check)
    }
  }
  None
}

///|
enum ClientInferSourceReceiver {
  DeclaredSource(String)
  ImportedResult(@checked.BuiltResultInterface)
}

///|
fn ClientInferSourceReceiver::name(self : Self) -> String {
  match self {
    DeclaredSource(name) => name
    ImportedResult(original) => original.input_name
  }
}

///|
// Only Results actually reached by the Model operand can name its Source
// evidence. Other aliases of the same producer are not receiving edges.
fn client_infer_checked_source_receivers(
  occurrence : ClientInferOccurrence,
  check : @checked.SourceExecution,
) -> Array[ClientInferSourceReceiver]? {
  let subject = @checked.source_execution_subject(check)
  let program = @strategy.graph_program(occurrence.owner.graph)
  guard physical_equal(subject.owner, @checked.source_identity(program)) else {
    return None
  }
  let pipeline = @lower.pipeline(
    @lower.bound_preparation(occurrence.preparation),
  )
  let provenance = occurrence.input.provenance
  if subject.stage == occurrence.stage {
    let name = @acquisition.declaration(subject.source).input_name
    guard @pipeline.lookup(pipeline, name) is Some(@pipeline.Input(input)) &&
      provenance.receives_input(occurrence.stage, input) else {
      return None
    }
    return Some([DeclaredSource(name)])
  }
  let receivers : Array[ClientInferSourceReceiver] = []
  let names : Set[String] = Set([])
  for port in provenance.result_imports() {
    let interface = port.interface
    guard model_effect_result_port_policy(program, interface) is Some(policy) else {
      continue
    }
    let matches = match @checked.source_execution_kind(check) {
      @checked.KeyedRequest(_) =>
        model_effect_keyed_policy_matches(policy, check)
      _ => {
        let mut same = false
        for index in 0..<@checked.publication_policy_source_count(policy) {
          if @checked.publication_policy_source_at(policy, index)
            is Some(original) &&
            physical_equal(original, check) {
            same = true
            break
          }
        }
        same
      }
    }
    if matches {
      let name = interface.input_name
      guard !names.contains(name) &&
        @pipeline.lookup(pipeline, name) is Some(@pipeline.Input(input)) &&
        provenance.receives_input(occurrence.stage, input) else {
        return None
      }
      names.insert(name)
      receivers.push(ImportedResult(interface))
    }
  }
  if receivers.is_empty() {
    None
  } else {
    Some(receivers)
  }
}

///|
fn model_effect_inline_source(
  program : @checked.CheckedProgram,
  unit : Int32,
  original : ClientInferSourceOriginal,
) -> Bool {
  for index in 0..<@checked.source_execution_count(program) {
    let check = @checked.source_execution_at(program, index).unwrap()
    if @checked.source_execution_subject(check).stage == unit &&
      model_effect_source_original_matches_check(original, check) {
      return true
    }
  }
  false
}

///|
fn model_effect_imported_source(
  imports : ClientEffectImportedEvidence,
  input : ClientInferSourceInput,
) -> Bool {
  guard imports.custody is EffectInputs(inputs) else { return false }
  let program = @checked.effect_program_static_checked_computation(
    imports.owner.candidate,
  )
  for observed in imports.observations {
    let interface = @strategy.captured_effect_result_import_interface(
      observed.captured,
    )
    if model_effect_result_port_source(program, interface, input.original)
      is Some(check) &&
      @strategy.captured_effect_inputs_acquired_source_matches(
        inputs,
        @checked.source_execution_subject(check).stage,
        input.identity,
      ) {
      return true
    }
  }
  false
}

///|
// Only a checked Result port carrying this exact keyed Source can retain its
// earlier lookup transitively. The existing import issuer binds the actual
// captured producer/Artifact and Run; a Source label or equal CID cannot do so.
// This is immutable metadata and never calls Source-current or reopens a read.
fn model_effect_imported_keyed(
  imports : ClientEffectImportedEvidence,
  sources : ClientInferComposedSources,
) -> Bool {
  guard sources.keyed is Some((_, observed, _)) else { return false }
  let check = observed.lookup.left.acquisition.check
  let program = @checked.effect_program_static_checked_computation(
    imports.owner.candidate,
  )
  for imported in imports.observations {
    let interface = @strategy.captured_effect_result_import_interface(
      imported.captured,
    )
    guard model_effect_result_port_policy(program, interface) is Some(policy) else {
      continue
    }
    if model_effect_keyed_policy_matches(policy, check) {
      return true
    }
  }
  false
}

///|
fn model_effect_keyed_policy_matches(
  policy : @checked.PublicationSourcePolicy,
  check : @checked.SourceExecution,
) -> Bool {
  guard @checked.source_execution_kind(check) is @checked.KeyedRequest(request) else {
    return false
  }
  // Publication retains the response gate; acquisition selects its request
  // gate. Their shared original binding identifies the same keyed occurrence,
  // without interchanging the two phases or admitting another lookup.
  for index in 0..<@checked.publication_policy_source_count(policy) {
    if @checked.publication_policy_source_at(policy, index).map(original => {
        match @checked.source_execution_kind(original) {
          @checked.KeyedResponse(response) => physical_equal(response, request)
          _ => false
        }
      }) ==
      Some(true) {
      return true
    }
  }
  false
}

///|
fn model_effect_keyed_sibling_import_matches(
  original : ClientInferOccurrence,
  sibling : ClientInferOccurrence,
  keyed : ClientKeyedAcquisition,
) -> Bool {
  guard original.task < sibling.task &&
    client_infer_composed_source_origin_matches(original, sibling) else {
    return false
  }
  if original.stage == sibling.stage {
    return client_infer_checked_keyed_source(original) is Ok(Some((check, _))) &&
      physical_equal(check, keyed.check)
  }
  let program = @strategy.graph_program(original.owner.graph)
  guard client_infer_checked_source_receivers(sibling, keyed.check)
    is Some(receivers) &&
    @checked.unit_definition_cid(program, original.stage) is Some(producer) else {
    return false
  }
  receivers.all(receiver => {
    receiver is ImportedResult(interface) &&
    interface.producer_unit_definition_cid == producer
  })
}

///|
pub fn client_infer_composed_sources_needs_keyed_result(
  sources : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> Bool {
  sources.keyed is Some(_) && sources.occurrence.stage != occurrence.stage
}

///|
/// Confirm the actual imported Artifact pins the completed lookup's DAG. The
/// descendant retains the proof as Result provenance and borrows no keyed read.
pub fn client_effect_keyed_model_result_lends_original(
  sources : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
  index : Int32,
  artifact : ClientEffectLocalResultArtifact,
) -> Bool {
  guard client_infer_reached_result_interface(occurrence, index)
    is Some(interface) else {
    return false
  }
  model_effect_keyed_artifact_lends_original(
    sources, occurrence, interface, artifact,
  )
}

///|
fn model_effect_keyed_artifact_lends_original(
  sources : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
  interface : @checked.BuiltResultInterface,
  artifact : ClientEffectLocalResultArtifact,
) -> Bool {
  let program = @strategy.graph_program(occurrence.owner.graph)
  guard client_infer_composed_sources_needs_keyed_result(sources, occurrence) &&
    client_infer_composed_source_origin_matches(sources.occurrence, occurrence) &&
    sources.keyed is Some((_, observed, _)) &&
    observed.lookup.left.composed is Some(original) &&
    original.host is Some(host) &&
    client_keyed_lookup_native_completion(observed.lookup) is Some(completion) &&
    bound_client_keyed_source_port(
      original.keyed,
      @strategy.captured_dag_graph(@strategy.captured_effect_run_dag(host)),
    )
    is Some((_, slot, _)) &&
    artifact.source is ResultSource(_, definition) &&
    definition.unit_definition_cid == interface.producer_unit_definition_cid &&
    definition.result_name == interface.result_name &&
    artifact.custody is AcquiredUnit(pin) &&
    artifact.invocation.unit == sources.occurrence.stage &&
    @strategy.captured_effect_local_unit_inputs_match_run(pin, host) &&
    client_infer_checked_source_receivers(
      occurrence,
      observed.lookup.left.acquisition.check,
    )
    is Some(receivers) &&
    receivers.any(receiver => {
      receiver is ImportedResult(original) &&
      physical_equal(original, interface)
    }) &&
    @checked.unit_definition_cid(program, sources.occurrence.stage) ==
    Some(interface.producer_unit_definition_cid) else {
    return false
  }
  client_composed_keyed_completed_input_matches(
    observed.lookup,
    host,
    slot.consumer,
    slot.input,
    completion,
    sources.occurrence,
    source_slot => sources.inputs.get(source_slot).map(input => input.source),
  ) &&
  @strategy.captured_effect_local_unit_inputs_match_run(pin, host)
}

///|
fn model_effect_scope_imported_source(
  imports : Array[ClientScopeResultImportObservation],
  input : ClientInferSourceInput,
) -> Bool {
  for observed in imports {
    guard observed.input.original is Effect(artifact, _) else { return false }
    let program = @checked.effect_program_static_checked_computation(
      artifact.invocation.owner.candidate,
    )
    if model_effect_result_port_source(
        program,
        observed.input.interface,
        input.original,
      )
      is Some(check) {
      let stage = @checked.source_execution_subject(check).stage
      let matches = match artifact.custody {
        EffectInputs(original) =>
          @strategy.captured_effect_inputs_acquired_source_matches(
            original,
            stage,
            input.identity,
          )
        AcquiredUnit(original) =>
          @strategy.captured_effect_local_unit_source_ancestor_matches(
            original,
            stage,
            input.identity,
          )
      }
      if matches {
        return true
      }
    }
  }
  false
}
