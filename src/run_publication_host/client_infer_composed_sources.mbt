///|
pub(all) enum ClientInferSourceOriginal {
  Query(@planning.QueryRequirement)
  Whole(@acquisition.SourceAcquisition)
}

///|
struct ClientInferSourceInput {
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
  ports : Array[(Int32, String)]
  observation_ports : Array[(Int32, String)]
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
/// Keep the full ordered receipt inventory on the Run. Only a Direct Source
/// reached from this checked INFER target can be lent to its input scope.
fn client_infer_direct_source_ports(
  occurrence : ClientInferOccurrence,
  direct : ClientDirectAcquisitionOccurrences,
) -> Result[Array[(Int32, String)], ClientInferCallScopeIssue] {
  let owner = occurrence.owner
  let graph = owner.graph
  let program = @strategy.graph_program(graph)
  let pipeline = @lower.pipeline(@lower.bound_preparation(occurrence.preparation))
  guard client_infer_occurrence_matches(occurrence, owner) &&
    client_direct_acquisition_occurrences_match_program(direct, owner) &&
    graph.checked_source_lineage(
      occurrence.stage, @pipeline.Step(occurrence.step), 1000000,
    ) is Ok(lineage) else {
    return Err(ForeignInput)
  }
  let ports : Array[(Int32, String)] = []
  for slot, check in direct.checks {
    match lineage.contains(check) {
      Ok(true) => ()
      Ok(false) => continue
      Err(_) => return Err(ForeignInput)
    }
    guard model_effect_checked_source_port_name(program, occurrence.stage, check)
      is Some(name) &&
      @pipeline.lookup(pipeline, name) is Some(@pipeline.Input(input)) &&
      lineage.receives(occurrence.stage, input) else {
      return Err(ForeignInput)
    }
    if ports.any(previous => {
      previous.1 == name &&
      !model_effect_checks_share_result_port(
        program, occurrence.stage, name, direct.checks[previous.0], check,
      )
    }) {
      return Err(ForeignInput)
    }
    ports.push((slot, name))
  }
  Ok(ports)
}

///|
/// Historical observation names follow the source's original Model boundary.
/// Current receiving-port names still select the actual Result readers.
fn client_infer_source_observation_ports(
  occurrence : ClientInferOccurrence,
  direct : ClientDirectAcquisitionOccurrences,
  receiving : Array[(Int32, String)],
) -> Result[Array[(Int32, String)], ClientInferCallScopeIssue] {
  if client_infer_composed_source_origin(occurrence) is Some(origin) &&
    client_infer_occurrence_coordinates(origin) !=
    client_infer_occurrence_coordinates(occurrence) {
    client_infer_direct_source_ports(origin, direct)
  } else {
    Ok(receiving)
  }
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
  let pipeline = @lower.pipeline(
    @lower.bound_preparation(occurrence.preparation),
  )
  guard client_infer_direct_source_ports(occurrence, direct) is Ok(ports) &&
    !ports.is_empty() else {
    return Err(ForeignInput)
  }
  if keyed is Some(_) && ports.length() != count {
    return Err(ForeignInput)
  }
  for (slot, _) in ports {
    if direct.bindings[slot] is CaptureTask(task) &&
      task >= occurrence.task && !same_unit {
      return Err(ForeignInput)
    }
  }
  let inputs : Array[ClientInferSourceInput] = []
  for slot in 0..<count {
    let original = originals[slot]
    let binding = direct.bindings[slot]
    guard client_infer_source_tuple_matches(
      owner, captures[slot], identities[slot], original, slot, direct,
    ) else {
      return Err(ForeignInput)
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
        !ports.any(entry => entry.1 == name) else {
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
  guard client_infer_source_observation_ports(occurrence, direct, ports)
    is Ok(observation_ports) else {
    return Err(ForeignInput)
  }
  Ok({ occurrence, inputs, ports, observation_ports, keyed: keyed_input, })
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
  guard select_client_direct_acquisition_occurrences(owner, 1000000)
    is Ok(direct) &&
    client_infer_direct_source_ports(occurrence, direct) is Ok(ports) &&
    !ports.is_empty() &&
    prepared_client_composed_infer_occurrences(owner) is Some(models) else {
    return false
  }
  !models.any(previous => {
    previous.task < occurrence.task &&
    client_infer_composed_source_precedes(previous, occurrence) &&
    client_infer_direct_source_ports(previous, direct) is Ok(upstream) &&
    upstream.length() == ports.length() &&
    upstream.iter().zip(ports.iter()).all(pair => pair.0.0 == pair.1.0)
  })
}

///|
fn client_infer_composed_source_precedes(
  original : ClientInferOccurrence,
  occurrence : ClientInferOccurrence,
) -> Bool {
  client_infer_occurrence_matches(original, occurrence.owner) &&
  client_infer_task_precedes(occurrence.owner.graph, original.task, occurrence.task)
}

///|
fn client_infer_task_precedes(
  graph : @strategy.CheckedDAG,
  ancestor : Int32,
  task : Int32,
) -> Bool {
  if ancestor >= task {
    return false
  }
  let reached = [ancestor]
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
        if consumer == task {
          return true
        }
        if consumer < task && !reached.contains(consumer) {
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
  guard select_client_direct_acquisition_occurrences(occurrence.owner, 1000000)
    is Ok(direct) &&
    client_infer_direct_source_ports(occurrence, direct) is Ok(ports) &&
    !ports.is_empty() else {
    return Err(ForeignInput)
  }
  guard client_infer_source_observation_ports(occurrence, direct, ports)
    is Ok(observation_ports) else {
    return Err(ForeignInput)
  }
  Ok({ ..original, occurrence, ports, observation_ports, })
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
/// The admitted Source coordinate belongs to the same Program on both
/// acquisition routes. It does not confer a new Read or choose a route.
fn ClientInferSourceInput::original_stage(self : Self) -> Int32? {
  let mode = match self.original {
    Whole(acquisition) => @acquisition.source_acquisition_mode(acquisition)
    Query(requirement) => {
      let query = @query.query_sequence_requirement(
        @planning.query_material_owner(
          @planning.query_requirement_material(requirement),
        ),
      )
      guard @acquisition.pipeline_request_at(
        @acquisition.query_acquisition_owner(query),
        @acquisition.query_acquisition_source_index(query),
      ) is Some(@acquisition.Direct(mode, _)) else {
        return None
      }
      mode
    }
  }
  Some(@acquisition.declaration(@acquisition.mode_input(mode)).stage_index)
}

///|
fn client_infer_composed_sources_match_graph(
  value : ClientInferComposedSources,
  run : @strategy.CapturedDAG,
) -> Bool {
  client_infer_composed_unkeyed_sources_original(value, value.occurrence) &&
  @strategy.source_inputs_dag_matches_original(
    @strategy.captured_dag_graph(run),
    value.occurrence.owner.graph,
  )
}

///|
fn ClientInferSourceInput::matches_run(
  self : Self,
  run : @strategy.CapturedDAG,
  slot : Int32,
  after_completion : Bool,
) -> Bool {
  let graph = @strategy.captured_dag_graph(run)
  match self.original {
    Query(requirement) => {
      let query = @query.query_sequence_requirement(
        @planning.query_material_owner(
          @planning.query_requirement_material(requirement),
        ),
      )
      guard graph.direct_source_decision(slot) is Ok(decision) &&
        decision.matches_query_read(query) &&
        decision.delivery is @strategy_view.Completed(port, _) else {
        return false
      }
      @strategy.captured_task_source_matches(run, port.task, self.source)
    }
    Whole(acquisition) => {
      guard self.original_stage() is Some(unit) &&
        @acquisition.source_acquisition_input(acquisition) is @pipeline.Input(port) &&
        @strategy.graph_stage_operation_task(graph, unit, 0) is Some(task) else {
        return false
      }
      @strategy.captured_source_input_original_matches(
        run, task, port, self.source, after_completion~,
      )
    }
  }
}

///|
/// Recheck the actual original ports that feed this Model. Receipts for later
/// independent Tasks remain with the Run and do not supply Model input.
fn client_infer_composed_sources_match_run(
  value : ClientInferComposedSources,
  run : @strategy.CapturedDAG,
  after_completion : Bool,
) -> Bool {
  client_infer_composed_sources_match_graph(value, run) &&
  value.ports.all(port => {
    value.inputs[port.0].matches_run(run, port.0, after_completion)
  })
}

///|
pub fn client_infer_composed_whole_sources_match_run(
  value : ClientInferComposedSources,
  run : @strategy.CapturedDAG,
  after_completion~ : Bool = false,
) -> Bool {
  client_infer_composed_whole_sources_original(value, value.occurrence) &&
  client_infer_composed_sources_match_run(value, run, after_completion)
}

///|
/// Only the producer's own Source receipts are attached to its invocation.
/// Other Original receipts remain with the Run and its actual consumers.
fn client_infer_composed_unit_sources_match_run(
  value : ClientInferComposedSources,
  run : @strategy.CapturedDAG,
  unit : Int32,
) -> Bool {
  guard client_infer_composed_sources_match_graph(value, run) else {
    return false
  }
  for slot, input in value.inputs {
    guard input.original_stage() is Some(stage) else { return false }
    if stage == unit && !input.matches_run(run, slot, true) {
      return false
    }
  }
  true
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
  let inputs = value.observation_ports.map(port => (port.1, value.inputs[port.0].observation))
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
