///|
pub(all) enum ClientInferSourceOriginal {
  Query(@planning.QueryRequirement)
  Whole(@acquisition.SourceAcquisition)
}

///|
struct ClientInferSourceInput {
  name : String
  source : @query.CapturedInputSource
  identity : @query.CapturedSourceRelationIdentity
  original : ClientInferSourceOriginal
  logical : @publication.RunEvidenceValue
  observation : @publication.ModelSourceObservation
}

///|
/// The original checked Source closure consumed by an INFER Unit. Independent
/// components can borrow the same saved producer; each retains its exact port.
/// This value binds capture provenance; it grants neither reads nor Model
/// dispatch and does not own a separate execution or authorization path.
pub struct ClientInferComposedSources {
  occurrence : ClientInferOccurrence
  inputs : Array[ClientInferSourceInput]
  keyed : (
    String,
    ClientKeyedLookupObservation,
    @publication.ModelSourceObservation,
  )?
}

///|
pub fn admit_client_infer_composed_sources(
  occurrence : ClientInferOccurrence,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  requirements : Array[@planning.QueryRequirement],
  logicals : Array[@publication.RunEvidenceValue],
  evidence : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed~ : ClientKeyedLookupObservation? = None,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  admit_client_infer_composed_sources_owned(
    occurrence,
    captures,
    identities,
    requirements.map(requirement => {
      ClientInferSourceOriginal::Query(requirement)
    }),
    logicals,
    evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    keyed~,
  )
}

///|
pub fn admit_client_infer_composed_whole_sources(
  occurrence : ClientInferOccurrence,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[@acquisition.SourceAcquisition],
  logicals : Array[@publication.RunEvidenceValue],
  evidence : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed~ : ClientKeyedLookupObservation? = None,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  admit_client_infer_composed_sources_owned(
    occurrence,
    captures,
    identities,
    originals.map(original => ClientInferSourceOriginal::Whole(original)),
    logicals,
    evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    keyed~,
  )
}

///|
pub fn admit_client_infer_composed_sources_owned(
  occurrence : ClientInferOccurrence,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientInferSourceOriginal],
  logicals : Array[@publication.RunEvidenceValue],
  evidence : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed~ : ClientKeyedLookupObservation? = None,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  let owner = occurrence.owner
  let graph = owner.graph
  guard select_client_direct_acquisition_occurrences(owner, 1000000)
    is Ok(direct) else {
    return Err(ForeignInput)
  }
  let count = client_direct_acquisition_occurrence_count(direct)
  // A single keyed Unit retains the acquired prefix and its Model suffix in
  // one checked owner. The lookup proves both Source selections; it is not an
  // imported Stage edge or permission to reuse an unrelated capture.
  let keyed_unit = keyed is Some(_) &&
    count == 1 &&
    occurrence.task == 0 &&
    @strategy.graph_task_count(graph) == 1
  // The existing acquired-prefix owner also admits Source and INFER in one
  // Unit. It has no inter-task edge; its original Query tuple and evidence
  // below still bind the same checked input before any Model operation.
  let direct_unit = count == 1 &&
    occurrence.task == 0 &&
    @strategy.graph_task_count(graph) == 1 &&
    client_infer_prefix_owner_for_input(owner, 0, occurrence.step, true)
    is Some(_)
  let same_unit = keyed_unit || direct_unit
  if !client_infer_occurrence_matches(occurrence, owner) ||
    count < 1 ||
    captures.length() != count ||
    identities.length() != count ||
    originals.length() != count ||
    logicals.length() != count ||
    evidence.length() != count {
    return Err(ForeignInput)
  }
  let program = @strategy.graph_program(graph)
  let pipeline = @lower.pipeline(
    @lower.bound_preparation(occurrence.preparation),
  )
  let inputs : Array[ClientInferSourceInput] = []
  let names : Array[String] = []
  for slot in 0..<count {
    let original = originals[slot]
    let binding = direct.bindings[slot]
    let check = direct.checks[slot]
    if binding is CaptureTask(task) && task >= occurrence.task && !same_unit {
      return Err(ForeignInput)
    }
    // A checked Result port carries the original Source through intervening
    // Units. Its ancestry never replaces the actual Result Artifact input.
    guard model_effect_checked_source_port_name(
        program,
        occurrence.stage,
        check,
      )
      is Some(name) &&
      @pipeline.lookup(pipeline, name) is Some(@pipeline.Input(_)) &&
      client_infer_source_tuple_matches(
        owner,
        captures[slot],
        identities[slot],
        original,
        slot,
        direct,
      ) else {
      return Err(ForeignInput)
    }
    for previous in 0..<slot {
      if names[previous] == name &&
        !model_effect_checks_share_result_port(
          program,
          occurrence.stage,
          name,
          direct.checks[previous],
          check,
        ) {
        return Err(ForeignInput)
      }
    }
    // Across Units, a Whole source under a keyed observation must also own
    // the original lookup producer. Its receiving Result is a separate proof.
    if original is Whole(_) &&
      binding.task() != occurrence.task &&
      keyed is Some(observed) &&
      !client_composed_keyed_lookup_has_source_producer(
        observed.lookup,
        occurrence,
        captures,
        slot,
      ) {
      return Err(ForeignInput)
    }
    let facts = match original {
      Query(requirement) =>
        @planning.query_requirement_source_evidence_facts(requirement)
      Whole(acquisition) =>
        @planning.source_acquisition_evidence_facts(acquisition)
    }
    guard facts is Some(facts) else { return Err(ForeignInput) }
    names.push(name)
    let source_ref = facts.source_ref
    let source_contract = facts.source_contract_cid
    if @publication.admit_completed_source_input_logical(
        logicals[slot],
        @query.captured_source_relation_logical_cid(identities[slot]),
        @query.captured_source_relation_schema_cid(identities[slot]),
        source_contract,
        "{\"stable\":false,\"keys\":[]}",
        100000,
        10000,
        100,
      )
      is Err(_) {
      return Err(ForeignInput)
    }
    let observation = match
      @publication.admit_model_source_observation(
        evidence[slot],
        logicals[slot],
        source_ref,
        source_contract,
        authority_scope_cid,
        facts.source_data_policy_cid,
        started_at,
        completed_at,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Evidence(issue))
    }
    inputs.push({
      name,
      source: captures[slot],
      identity: identities[slot],
      original,
      logical: logicals[slot],
      observation,
    })
  }
  let keyed_input = match keyed {
    None => {
      // A Direct capture cannot silently discharge a keyed Source obligation.
      match checked_keyed_source_coordinates(owner, Some(occurrence)) {
        Ok(None) => ()
        _ => return Err(ForeignInput)
      }
      None
    }
    Some(value) => {
      let acquisition = value.lookup.left.acquisition
      let composed = client_composed_keyed_lookup_sources_match(
        value.lookup,
        occurrence,
        captures,
      )
      guard (
          composed ||
          (
            count == 1 &&
            client_keyed_acquisition_matches_program(acquisition, owner) &&
            client_keyed_left_single_source_matches(
              value.lookup.left,
              inputs[0].source,
            )
          )
        ) &&
        client_keyed_acquisition_coordinates(acquisition)
        is Some((stage, task, join)) &&
        stage == occurrence.stage &&
        task == occurrence.task &&
        join < occurrence.step &&
        (
          composed ||
          (match inputs[0].original {
            Query(requirement) =>
              client_keyed_observation_covers_sources(
                owner, acquisition, requirement,
              )
            Whole(_) => false
          })
        ) &&
        client_keyed_lookup_observation_wires(value) is Some(_) &&
        @planning.keyed_source_evidence_facts(acquisition.facts) is Some(facts) else {
        return Err(ForeignInput)
      }
      let subject = @checked.source_execution_subject(acquisition.check)
      let source_input = if composed {
        client_composed_keyed_lookup_input_slot(value.lookup, occurrence).unwrap()
      } else {
        subject.input
      }
      guard @pipeline.input_at(pipeline, source_input) is Some((name, _)) &&
        !names.contains(name) else {
        return Err(ForeignInput)
      }
      let observation = match
        @publication.admit_model_source_observation(
          value.source,
          value.input,
          facts.source_ref,
          facts.source_contract_cid,
          authority_scope_cid,
          facts.source_data_policy_cid,
          started_at,
          completed_at,
        ) {
        Ok(observation) => observation
        Err(issue) => return Err(Evidence(issue))
      }
      Some((name, value, observation))
    }
  }
  Ok({ occurrence, inputs, keyed: keyed_input, })
}

///|
// Resolve the first Model that receives the checked Source ancestry. A later
// Model retains this provenance while Local supplies its actual completed
// Result input; the Source closure cannot replace the producer port.
fn client_infer_composed_source_origin(
  occurrence : ClientInferOccurrence,
) -> ClientInferOccurrence? {
  if !client_infer_occurrence_matches(occurrence, occurrence.owner) {
    return None
  }
  if client_infer_composed_source_boundary(occurrence) {
    return Some(occurrence)
  }
  guard prepared_client_composed_infer_occurrences(occurrence.owner)
    is Some(originals) else {
    return None
  }
  let candidates = originals.filter(original => {
    (
      original.task < occurrence.task ||
      (original.task == occurrence.task && original.step < occurrence.step)
    ) &&
    client_infer_composed_source_boundary(original) &&
    client_infer_composed_source_precedes(original, occurrence)
  })
  match candidates {
    [original] => Some(original)
    _ => None
  }
}

///|
fn client_infer_composed_source_boundary(
  occurrence : ClientInferOccurrence,
) -> Bool {
  let owner = occurrence.owner
  let program = @strategy.graph_program(owner.graph)
  guard select_client_direct_acquisition_occurrences(owner, 1000000)
    is Ok(direct) &&
    !direct.checks.is_empty() &&
    direct.checks.all(check => {
      model_effect_checked_source_port_name(program, occurrence.stage, check)
      is Some(_)
    }) &&
    prepared_client_composed_infer_occurrences(owner) is Some(models) else {
    return false
  }
  !models.any(previous => {
    previous.task < occurrence.task &&
    direct.checks.all(check => {
      model_effect_checked_source_port_name(program, previous.stage, check)
      is Some(_)
    }) &&
    client_infer_composed_source_precedes(previous, occurrence)
  })
}

///|
fn client_infer_composed_source_precedes(
  original : ClientInferOccurrence,
  occurrence : ClientInferOccurrence,
) -> Bool {
  if !client_infer_occurrence_matches(original, occurrence.owner) ||
    original.task >= occurrence.task {
    return false
  }
  let graph = occurrence.owner.graph
  let reached = [original.task]
  let mut cursor = 0
  while cursor < reached.length() {
    let producer = reached[cursor]
    cursor += 1
    for index in 0..<@strategy.graph_data_count(graph) {
      guard @strategy.graph_data_at(graph, index) is Some(edge) else {
        return false
      }
      if @strategy.data_edge_producer(edge) == producer {
        let consumer = @strategy.data_edge_consumer(edge)
        if consumer == occurrence.task {
          return true
        }
        if consumer < occurrence.task && !reached.contains(consumer) {
          reached.push(consumer)
        }
      }
    }
  }
  false
}

///|
// The existing checked inheritance relation, without Source-current callbacks.
// Scope admission owns live tuple validation; publication only borrows this
// original Program/occurrence correspondence and its retained observations.
fn client_infer_composed_source_origin_matches(
  original : ClientInferOccurrence,
  occurrence : ClientInferOccurrence,
) -> Bool {
  client_infer_occurrence_matches(original, occurrence.owner) &&
  client_infer_occurrence_matches(occurrence, occurrence.owner) &&
  (
    client_infer_occurrence_coordinates(original) ==
    client_infer_occurrence_coordinates(occurrence) ||
    client_infer_composed_source_origin(occurrence).map(source => {
      client_infer_occurrence_coordinates(source) ==
      client_infer_occurrence_coordinates(original)
    }) ==
    Some(true)
  )
}

///|
pub fn client_infer_composed_sources_matches(
  value : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> Bool {
  let original = value.occurrence
  guard client_infer_composed_source_origin_matches(original, occurrence) &&
    !value.inputs.is_empty() else {
    return false
  }
  guard select_client_direct_acquisition_occurrences(occurrence.owner, 1000000)
    is Ok(direct) &&
    client_direct_acquisition_occurrence_count(direct) == value.inputs.length() else {
    return false
  }
  for task in 0..<value.inputs.length() {
    let input = value.inputs[task]
    if !client_infer_source_tuple_matches(
        occurrence.owner,
        input.source,
        input.identity,
        input.original,
        task,
        direct,
      ) {
      return false
    }
  }
  match value.keyed {
    None =>
      match
        checked_keyed_source_coordinates(occurrence.owner, Some(occurrence)) {
        Ok(None) => ()
        _ => return false
      }
    Some((_, keyed, _)) => {
      let inherited_host = client_infer_occurrence_coordinates(original) !=
        client_infer_occurrence_coordinates(occurrence) &&
        keyed.lookup.left.composed
        .map(value => value.host is Some(_))
        .unwrap_or(false)
      if inherited_host {
        if !client_composed_keyed_retained_observation_sources_match(
            keyed.lookup,
            original,
            value.inputs.map(input => input.source),
          ) {
          return false
        }
      } else {
        let acquisition = keyed.lookup.left.acquisition
        let composed = client_composed_keyed_lookup_sources_match(
          keyed.lookup,
          original,
          value.inputs.map(input => input.source),
        )
        if (
            !composed &&
            (
              value.inputs.length() != 1 ||
              !client_keyed_acquisition_matches_program(
                acquisition,
                occurrence.owner,
              ) ||
              !client_keyed_left_single_source_matches(
                keyed.lookup.left,
                value.inputs[0].source,
              )
            )
          ) ||
          client_keyed_lookup_observation_wires(keyed) is None {
          return false
        }
      }
    }
  }
  true
}

///|
/// A Result import borrows its producer. Independent consumers must instead
/// prove their own receiving ports against the original captured inventory.
pub fn bind_client_infer_effect_sibling(
  original : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  logicals : Array[@publication.RunEvidenceValue],
  evidence : Array[@publication.RunEvidenceValue],
  authority : String,
  started : String,
  completed : String,
  keyed : ClientKeyedLookupObservation?,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  guard physical_equal(original.occurrence.owner, occurrence.owner) &&
    client_infer_occurrence_coordinates(original.occurrence) !=
    client_infer_occurrence_coordinates(occurrence) else {
    return Err(ForeignInput)
  }
  if keyed is None &&
    (
      original.keyed is None ||
      (
        original.keyed is Some((_, observed, _)) &&
        model_effect_keyed_sibling_import_matches(
          original.occurrence,
          occurrence,
          observed.lookup.left.acquisition,
        )
      )
    ) {
    return bind_client_infer_composed_sibling(original, occurrence)
  }
  admit_client_infer_composed_sources_owned(
    occurrence,
    captures,
    identities,
    original.inputs.map(input => input.original),
    logicals,
    evidence,
    authority,
    started,
    completed,
    keyed~,
  )
}

///|
/// Bind the same admitted observations at the sibling's checked receiving
/// ports. An inherited keyed observation stays with its original lookup.
pub fn bind_client_infer_composed_sibling(
  original : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  guard !original.inputs.is_empty() &&
    physical_equal(original.occurrence.owner, occurrence.owner) &&
    client_infer_occurrence_matches(original.occurrence, occurrence.owner) &&
    client_infer_occurrence_matches(occurrence, occurrence.owner) &&
    client_infer_occurrence_coordinates(original.occurrence) !=
    client_infer_occurrence_coordinates(occurrence) else {
    return Err(ForeignInput)
  }
  if original.keyed is Some((_, observed, _)) {
    return if model_effect_keyed_sibling_import_matches(
        original.occurrence,
        occurrence,
        observed.lookup.left.acquisition,
      ) {
      Ok(original)
    } else {
      Err(UnsupportedBindings)
    }
  }
  let program = @strategy.graph_program(occurrence.owner.graph)
  let inputs : Array[ClientInferSourceInput] = Array(
    capacity=original.inputs.length(),
  )
  for input in original.inputs {
    guard model_effect_source_port_name(
        program,
        occurrence.stage,
        input.original,
      )
      is Some(name) else {
      return Err(ForeignInput)
    }
    for previous in inputs {
      if previous.name == name &&
        !model_effect_originals_share_result_port(
          program,
          occurrence.stage,
          name,
          previous.original,
          input.original,
        ) {
        return Err(ForeignInput)
      }
    }
    inputs.push(if name == input.name { input } else { { ..input, name, } })
  }
  Ok({ occurrence, inputs, keyed: None, })
}

///|
/// Compare the admitted unkeyed tuple for the exact checked occurrence.
/// The Model start already validated the producer reads and receipts.
pub fn client_infer_composed_unkeyed_sources_original(
  value : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> Bool {
  physical_equal(value.occurrence.owner, occurrence.owner) &&
  physical_equal(value.occurrence.preparation, occurrence.preparation) &&
  value.occurrence.task == occurrence.task &&
  value.occurrence.stage == occurrence.stage &&
  value.occurrence.step == occurrence.step &&
  value.keyed is None &&
  !value.inputs.is_empty()
}

///|
// Observe a previously admitted Whole-only tuple for this exact occurrence.
// This does not reselect acquisition, borrow custody or prove Source current.
pub fn client_infer_composed_whole_sources_original(
  value : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> Bool {
  if !client_infer_composed_unkeyed_sources_original(value, occurrence) {
    return false
  }
  for input in value.inputs {
    if input.original is Query(_) {
      return false
    }
  }
  true
}

///|
fn client_infer_composed_whole_sources_match_graph(
  value : ClientInferComposedSources,
  run : @strategy.CapturedDAG,
) -> Bool {
  client_infer_composed_whole_sources_original(value, value.occurrence) &&
  @strategy.source_inputs_dag_matches_original(
    @strategy.captured_dag_graph(run),
    value.occurrence.owner.graph,
  )
}

///|
fn client_whole_source_input_coordinates(
  acquisition : @acquisition.SourceAcquisition,
  graph : @strategy.CheckedDAG,
) -> (Int32, Int32, Int32)? {
  guard @acquisition.source_acquisition_input(acquisition)
    is @pipeline.Input(port) else {
    return None
  }
  let unit = @acquisition.declaration(
      @acquisition.mode_input(@acquisition.source_acquisition_mode(acquisition)),
    ).stage_index
  @strategy.graph_stage_operation_task(graph, unit, 0).map(task => {
    (unit, task, port)
  })
}

///|
/// Recheck the admitted Whole Source observations against the original reads
/// supplied to the selected physical Run. This is provenance, separate from
/// the installed caller's Run, Request and current-authority fence.
pub fn client_infer_composed_whole_sources_match_run(
  value : ClientInferComposedSources,
  run : @strategy.CapturedDAG,
  after_completion~ : Bool = false,
) -> Bool {
  guard client_infer_composed_whole_sources_match_graph(value, run) else {
    return false
  }
  let graph = value.occurrence.owner.graph
  value.inputs.all(input => {
    input.original is Whole(acquisition) &&
    client_whole_source_input_coordinates(acquisition, graph)
    is Some((_, task, port)) &&
    @strategy.captured_source_input_original_matches(
      run,
      task,
      port,
      input.source,
      after_completion~,
    )
  })
}

///|
// The earlier producer can attest only its own checked input ports. A Source
// belonging to a later consumer is still checked at that consumer's boundary.
fn client_infer_composed_whole_unit_sources_match_run(
  value : ClientInferComposedSources,
  run : @strategy.CapturedDAG,
  unit : Int32,
) -> Bool {
  guard client_infer_composed_whole_sources_match_graph(value, run) else {
    return false
  }
  let graph = value.occurrence.owner.graph
  value.inputs.all(input => {
    input.original is Whole(acquisition) &&
    client_whole_source_input_coordinates(acquisition, graph)
    is Some((source_unit, task, port)) &&
    (
      source_unit != unit ||
      @strategy.captured_source_input_original_matches(
        run,
        task,
        port,
        input.source,
        after_completion=true,
      )
    )
  })
}

///|
pub fn client_infer_composed_source_observations(
  value : ClientInferComposedSources,
) -> Array[@publication.ModelSourceObservation] {
  client_infer_composed_named_source_observations(value).map(input => input.1)
}

///|
/// Borrow the same live lookup whose observation was admitted above. This
/// grants no acquisition and transfers no custody to the Model input owner.
pub fn client_infer_composed_keyed_lookup(
  value : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> ClientKeyedLookupInput? {
  if !client_infer_composed_sources_matches(value, occurrence) {
    return None
  }
  // The inherited closure is provenance only. Local must supply the actual
  // downstream Result; an earlier lookup cannot replace that input or run again.
  if client_infer_occurrence_coordinates(value.occurrence) !=
    client_infer_occurrence_coordinates(occurrence) {
    return None
  }
  value.keyed.map(entry => entry.1.lookup)
}

///|
/// Borrow the admitted same-Unit Query prefix with its original Program.
/// Whole captures enter Model through their checked task producer ports.
/// The input kernel selects the retained prefix after that capture; this does
/// not issue reads, regenerate the prefix or transfer Source custody. This
/// immutable projection invokes no Source-current callback; the existing
/// composed admission and captured producer binding own those boundaries.
pub fn client_infer_composed_direct_source(
  value : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> (PreparedClientProgram, @query.CapturedInputSource)? {
  guard value.keyed is None &&
    value.inputs is [{ original: Query(_), .. }] &&
    occurrence.task == 0 &&
    @strategy.graph_task_count(occurrence.owner.graph) == 1 &&
    @strategy.graph_captured_prefix(occurrence.owner.graph) == 1 &&
    client_infer_occurrence_matches(value.occurrence, occurrence.owner) &&
    client_infer_occurrence_coordinates(value.occurrence) ==
    client_infer_occurrence_coordinates(occurrence) &&
    client_captured_infer_prefix(occurrence, occurrence.owner, value.inputs[0].source)
    is Some(_) else {
    return None
  }
  Some((occurrence.owner, value.inputs[0].source))
}

///|
fn client_infer_composed_named_source_observations(
  value : ClientInferComposedSources,
) -> Array[(String, @publication.ModelSourceObservation)] {
  let inputs = value.inputs.map(input => (input.name, input.observation))
  if value.keyed is Some((name, _, observation)) {
    inputs.push((name, observation))
  }
  inputs
}

///|
fn client_infer_source_tuple_matches(
  owner : PreparedClientProgram,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  original : ClientInferSourceOriginal,
  slot : Int32,
  direct : ClientDirectAcquisitionOccurrences,
) -> Bool {
  match original {
    Query(requirement) => {
      guard client_direct_acquisition_binding_at(direct, slot)
        is Some(CaptureTask(task)) else {
        return false
      }
      client_captured_task_tuple_matches(
        owner, source, identity, requirement, task,
      )
    }
    Whole(acquisition) => {
      guard client_direct_acquisition_occurrence_at(direct, slot)
        is Some((stage, input, task)) &&
        client_source_acquisition_matches_program(
          owner, stage, input, acquisition,
        ) &&
        client_task_source_owner_matches(owner, source, task) else {
        return false
      }
      @query.captured_source_matches_input_acquisition(source, acquisition) &&
      @query.captured_source_relation_identity_matches_source(identity, source)
    }
  }
}
