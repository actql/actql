///|
pub(all) enum ClientInferSourceOriginal {
  Query(@planning.QueryRequirement)
  Whole(@acquisition.SourceAcquisition)
}

///|
pub(all) struct ClientInferSourceReceipt {
  source : @query.CapturedInputSource
  identity : @query.CapturedSourceRelationIdentity
  original : ClientInferSourceOriginal
  logical : @publication.RunEvidenceValue
  evidence : @publication.RunEvidenceValue
}

///|
/// A growing ordinal index of Source receipts or admitted Source inputs.
/// The constructor borrows the original reader and evidence instead of
/// counting their body bytes again.
pub fn client_source_receipt_inventory_controls(
  count : Int64,
) -> @execution.PreparationRepresentationUnits? {
  guard @shape.map_construction_extent(1L, count) is Some(map) &&
    @execution.preparation_array_representation(3L, 3L * count, true)
    is Some(projections) else {
    return None
  }
  @execution.compose_preparation_representation([
    projections,
    {
      record_headers: map.record_headers + count,
      reference_slots: map.reference_slots + 5L * count,
      scalar_words: map.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
  ])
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
  priv decisions : @strategy_view.BoundSourceDecisions
  inputs : Map[Int32, ClientInferSourceInput]
  ports : Array[(Int32, String)]
  observation_ports : Array[(Int32, String)]
  keyed : (
    Array[ClientInferSourceReceiver],
    ClientKeyedLookupObservation,
    @publication.ModelSourceObservation,
  )?
}

///|
pub fn admit_client_infer_composed_sources(
  occurrence : ClientInferOccurrence,
  decisions : @strategy_view.BoundSourceDecisions,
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
    decisions,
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
  decisions : @strategy_view.BoundSourceDecisions,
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
    decisions,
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
  guard client_infer_occurrence_matches(occurrence, owner) &&
    client_direct_acquisition_occurrences_match_program(direct, owner) &&
    client_infer_occurrence_source_receipts(occurrence) is Ok(required) else {
    return Err(ForeignInput)
  }
  let ports : Array[(Int32, String)] = []
  let by_name : Map[String, (Int32, ClientInferSourceReceiver)] = Map([])
  for slot, check in direct.checks {
    guard @strategy_view.checked_source_occurrence_address(check)
      is Some(address) else {
      return Err(ForeignInput)
    }
    if !required.contains(address) {
      continue
    }
    guard client_infer_checked_source_receivers(occurrence, check)
      is Some(receivers) else {
      return Err(ForeignInput)
    }
    for receiver in receivers {
      let name = receiver.name()
      if by_name.get(name) is Some((previous_slot, previous)) {
        // Several distinct Sources can contribute to the same imported Result.
        // The collection for one Source has already rejected duplicate aliases.
        guard receiver is ImportedResult(original) &&
          previous is ImportedResult(earlier) &&
          physical_equal(original, earlier) &&
          !physical_equal(direct.checks[previous_slot], check) else {
          return Err(ForeignInput)
        }
      } else {
        by_name[name] = (slot, receiver)
      }
      ports.push((slot, name))
    }
  }
  Ok(ports)
}

///|
pub fn client_infer_required_direct_source_slots(
  occurrence : ClientInferOccurrence,
) -> Result[Array[Int32], ClientInferCallScopeIssue] {
  guard select_client_direct_acquisition_occurrences(occurrence.owner, 1000000)
    is Ok(direct) else {
    return Err(ForeignInput)
  }
  client_infer_direct_source_ports(occurrence, direct).map(
    client_infer_source_port_slots,
  )
}

///|
// The bindings are in original Source order. Adjacent aliases of one Source
// have one acquisition, one observation and one capacity claim.
fn client_infer_source_port_slots(
  ports : Array[(Int32, String)],
) -> Array[Int32] {
  let slots : Array[Int32] = []
  for (slot, _) in ports {
    if slots.last() != Some(slot) {
      slots.push(slot)
    }
  }
  slots
}

///|
/// Historical observation names follow the source's original Model boundary.
/// Current receiving-port names still select the actual Result readers.
fn client_infer_source_observation_ports(
  occurrence : ClientInferOccurrence,
  direct : ClientDirectAcquisitionOccurrences,
  receiving : Array[(Int32, String)],
) -> Result[Array[(Int32, String)], ClientInferCallScopeIssue] {
  client_infer_source_origin(occurrence, direct, receiving).map(value => value.1)
}

///|
pub fn admit_client_infer_composed_sources_owned(
  occurrence : ClientInferOccurrence,
  decisions : @strategy_view.BoundSourceDecisions,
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
  let count = captures.length()
  guard identities.length() == count &&
    originals.length() == count &&
    logicals.length() == count &&
    evidence.length() == count else {
    return Err(ForeignInput)
  }
  let receipts : Map[Int32, ClientInferSourceReceipt] = Map([])
  for slot in 0..<count {
    receipts[slot] = {
      source: captures[slot],
      identity: identities[slot],
      original: originals[slot],
      logical: logicals[slot],
      evidence: evidence[slot],
    }
  }
  admit_client_infer_source_receipts(
    occurrence,
    decisions,
    receipts,
    authority_scope_cid,
    started_at,
    completed_at,
    keyed~,
  )
}

///|
/// Admit only the acquired ports that feed the checked occurrence. The Run can
/// retain receipts for other Tasks, and later Tasks can still need new sources.
pub fn admit_client_infer_source_receipts(
  occurrence : ClientInferOccurrence,
  decisions : @strategy_view.BoundSourceDecisions,
  receipts : Map[Int32, ClientInferSourceReceipt],
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed~ : ClientKeyedLookupObservation? = None,
) -> Result[ClientInferComposedSources, ClientInferCallScopeIssue] {
  let owner = occurrence.owner
  guard select_client_direct_acquisition_occurrences(owner, 1000000)
    is Ok(direct) &&
    client_infer_direct_source_ports(occurrence, direct) is Ok(ports) &&
    !ports.is_empty() &&
    ports.all(port => receipts.contains(port.0)) &&
    receipts
    .iter()
    .all(entry => entry.0 >= 0 && entry.0 < direct.bindings.length()) else {
    return Err(ForeignInput)
  }
  let inputs : Map[Int32, ClientInferSourceInput] = Map([])
  let captured_at = slot => receipts.get(slot).map(receipt => receipt.source)
  for slot in 0..<direct.bindings.length() {
    guard receipts.get(slot) is Some(receipt) else { continue }
    guard decisions.direct(slot) is Ok(decision) &&
      decision.direct_opening_task() is Some(task) else {
      return Err(ForeignInput)
    }
    let used = ports.any(port => port.0 == slot)
    if used &&
      decision.delivery is @strategy_view.Completed(_, _) &&
      task >= occurrence.task {
      return Err(ForeignInput)
    }
    let { source, identity, original, .. } = receipt
    guard client_infer_source_tuple_matches(
      owner, source, identity, original, slot, direct, decision,
    ) else {
      return Err(ForeignInput)
    }
    // Across Units, a Whole source under a keyed observation must also own
    // the original lookup producer. Its receiving Result is a separate proof.
    if used &&
      original is Whole(_) &&
      task != occurrence.task &&
      keyed is Some(observed) &&
      client_keyed_left_uses_source_slot(observed.lookup, slot) &&
      !client_composed_keyed_lookup_has_source_producer(
        observed.lookup,
        occurrence,
        captured_at,
        slot,
      ) {
      return Err(ForeignInput)
    }
    match
      admit_original_file_source_observation(
        receipt, authority_scope_cid, started_at, completed_at,
      ) {
      Ok(value) => inputs[slot] = value
      Err(issue) => return Err(issue)
    }
  }
  let expected_keyed = match client_infer_checked_keyed_source(occurrence) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let keyed_input = match (keyed, expected_keyed) {
    (None, None) => None
    (Some(value), Some((expected, _))) => {
      let acquisition = value.lookup.left.acquisition
      guard physical_equal(acquisition.check, expected) &&
        client_model_keyed_observation_source_ports_match(
          value.lookup,
          occurrence,
          captured_at,
        ) &&
        client_infer_keyed_receiving_inputs(occurrence, acquisition, ports)
        is Some(receivers) else {
        return Err(ForeignInput)
      }
      let observation = match
        admit_client_keyed_source_observation(
          value, authority_scope_cid, started_at, completed_at,
        ) {
        Ok(observation) => observation
        Err(issue) => return Err(issue)
      }
      Some((receivers, value, observation))
    }
    _ => return Err(ForeignInput)
  }
  guard client_infer_source_observation_ports(occurrence, direct, ports)
    is Ok(observation_ports) else {
    return Err(ForeignInput)
  }
  Ok({
    occurrence,
    decisions,
    inputs,
    ports,
    observation_ports,
    keyed: keyed_input,
  })
}

///|
fn client_infer_checked_keyed_source(
  occurrence : ClientInferOccurrence,
) -> Result[
  (@checked.SourceExecution, @checked.KeyedExecution)?,
  ClientInferCallScopeIssue,
] {
  checked_keyed_source_original(
    occurrence.owner,
    Some(occurrence),
    client_standard_program_preparation_limits().max_graph_work,
  ).map_err(issue => KeyedAcquisition(issue))
}

///|
fn client_infer_keyed_receiving_inputs(
  occurrence : ClientInferOccurrence,
  acquisition : ClientKeyedAcquisition,
  ports : Array[(Int32, String)],
) -> Array[ClientInferSourceReceiver]? {
  guard client_keyed_plan_program_matches(acquisition, occurrence.owner) &&
    client_infer_checked_source_receivers(occurrence, acquisition.check)
    is Some(receivers) &&
    receivers.all(receiver => {
      !(receiver is DeclaredSource(name) && ports.any(entry => entry.1 == name))
    }) else {
    return None
  }
  Some(receivers)
}

///|
// Resolve the first Model that receives the checked Source ancestry. A later
// Model retains this provenance while Local supplies its actual completed
// Result input; the Source closure cannot replace the producer port.
fn client_infer_source_origin(
  occurrence : ClientInferOccurrence,
  direct : ClientDirectAcquisitionOccurrences,
  receiving : Array[(Int32, String)],
) -> Result[
  (ClientInferOccurrence, Array[(Int32, String)]),
  ClientInferCallScopeIssue,
] {
  let owner = occurrence.owner
  let provenance = occurrence.input.provenance
  guard !receiving.is_empty() &&
    client_infer_occurrence_matches(occurrence, owner) &&
    prepared_client_composed_infer_occurrences(owner) is Some(models) else {
    return Err(ForeignInput)
  }
  let roots : Array[(ClientInferOccurrence, Array[(Int32, String)])] = []
  let required = client_infer_source_port_slots(receiving)
  for previous in models {
    if client_infer_occurrence_coordinates(previous) ==
      client_infer_occurrence_coordinates(occurrence) ||
      !provenance.reaches_step(previous.stage, previous.step) {
      continue
    }
    guard client_infer_direct_source_ports(previous, direct) is Ok(ports) else {
      return Err(ForeignInput)
    }
    if client_infer_source_port_slots(ports) != required {
      continue
    }
    let previous_provenance = previous.input.provenance
    if !roots.any(root => {
        previous_provenance.reaches_step(root.0.stage, root.0.step)
      }) {
      roots.push((previous, ports))
    }
  }
  match roots {
    [] => Ok((occurrence, receiving))
    [root] => Ok(root)
    _ => Err(ForeignInput)
  }
}

///|
fn client_infer_composed_source_origin(
  occurrence : ClientInferOccurrence,
) -> ClientInferOccurrence? {
  guard select_client_direct_acquisition_occurrences(occurrence.owner, 1000000)
    is Ok(direct) &&
    client_infer_direct_source_ports(occurrence, direct) is Ok(ports) &&
    client_infer_source_origin(occurrence, direct, ports) is Ok(original) else {
    return None
  }
  Some(original.0)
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
    client_infer_direct_source_ports(original, direct) is Ok(ports) &&
    ports == value.ports &&
    ports.all(port => value.inputs.contains(port.0)) else {
    return false
  }
  for slot, input in value.inputs {
    guard value.decisions.direct(slot) is Ok(decision) &&
      client_infer_source_tuple_matches(
        occurrence.owner,
        input.source,
        input.identity,
        input.original,
        slot,
        direct,
        decision,
      ) else {
      return false
    }
  }
  match value.keyed {
    None =>
      match client_infer_checked_keyed_source(occurrence) {
        Ok(None) => ()
        _ => return false
      }
    Some((_, keyed, _)) =>
      if !client_model_keyed_observation_source_ports_match(
          keyed.lookup,
          original,
          slot => value.inputs.get(slot).map(input => input.source),
        ) {
        return false
      }
  }
  true
}

///|
/// Only a consuming Result edge can reuse an earlier Model's Lookup scope.
/// The receiving Model must also own every Direct receipt that the scope lent.
pub fn borrow_client_infer_inherited_source_scope(
  original : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
  decisions : @strategy_view.BoundSourceDecisions,
  receipts : Map[Int32, ClientInferSourceReceipt],
) -> ClientInferComposedSources? {
  guard physical_equal(original.decisions, decisions) &&
    original.keyed is Some((_, observed, _)) &&
    client_infer_required_direct_source_slots(occurrence) is Ok(required) &&
    required.all(slot => {
      original.inputs.get(slot) is Some(input) &&
      receipts.get(slot) is Some(receipt) &&
      physical_equal(input.source, receipt.source)
    }) &&
    client_infer_composed_sources_matches(original, occurrence) &&
    model_effect_keyed_sibling_import_matches(
      original.occurrence,
      occurrence,
      observed.lookup.left.acquisition,
    ) else {
    return None
  }
  Some(original)
}

///|
/// A dependent Model borrows its producer's provenance. Other siblings bind
/// only the Sources and completed Lookup reached by their own checked ports.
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
  let keyed_source = match client_infer_checked_keyed_source(occurrence) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if original.keyed is Some((_, observed, _)) {
    let acquisition = observed.lookup.left.acquisition
    if (
        keyed_source is None ||
        (
          keyed_source is Some((check, _)) &&
          physical_equal(check, acquisition.check)
        )
      ) &&
      model_effect_keyed_sibling_import_matches(
        original.occurrence,
        occurrence,
        acquisition,
      ) {
      return Ok(original)
    }
  }
  guard select_client_direct_acquisition_occurrences(occurrence.owner, 1000000)
    is Ok(direct) &&
    client_infer_direct_source_ports(occurrence, direct) is Ok(ports) &&
    !ports.is_empty() &&
    ports.all(port => original.inputs.contains(port.0)) &&
    client_infer_source_observation_ports(occurrence, direct, ports)
    is Ok(observation_ports) else {
    return Err(ForeignInput)
  }
  let rebound = match (keyed_source, original.keyed) {
    (None, _) => None
    (Some((check, _)), Some((_, observed, observation))) => {
      let lookup = observed.lookup
      // These ports follow the receiving occurrence's edges. The completed
      // Lookup separately checks the entire original Source inventory.
      guard physical_equal(check, lookup.left.acquisition.check) &&
        client_keyed_lookup_task_completed(lookup) &&
        client_model_keyed_observation_source_ports_match(lookup, occurrence, slot => {
          original.inputs.get(slot).map(input => input.source)
        }) &&
        client_infer_keyed_receiving_inputs(
          occurrence,
          lookup.left.acquisition,
          ports,
        )
        is Some(receivers) else {
        return Err(UnsupportedBindings)
      }
      Some((receivers, observed, observation))
    }
    (Some(_), None) => return Err(UnsupportedBindings)
  }
  Ok({ ..original, occurrence, ports, observation_ports, keyed: rebound, })
}

///|
/// Compare the admitted Source tuple for the exact checked occurrence.
/// The Model start already validated the producer reads and receipts.
pub fn client_infer_composed_sources_original(
  value : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> Bool {
  physical_equal(value.occurrence.owner, occurrence.owner) &&
  physical_equal(value.occurrence.preparation, occurrence.preparation) &&
  value.occurrence.task == occurrence.task &&
  value.occurrence.stage == occurrence.stage &&
  value.occurrence.step == occurrence.step &&
  (value.keyed is Some(_) || !value.inputs.is_empty())
}

///|
pub fn client_infer_composed_unkeyed_sources_original(
  value : ClientInferComposedSources,
  occurrence : ClientInferOccurrence,
) -> Bool {
  client_infer_composed_sources_original(value, occurrence) &&
  value.keyed is None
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
  for _, input in value.inputs {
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
        )
        is Some(@acquisition.Direct(mode, _)) else {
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
  let graph = @strategy.captured_dag_graph(run)
  client_infer_composed_unkeyed_sources_original(value, value.occurrence) &&
  graph.bound_source_decisions() is Ok(decisions) &&
  physical_equal(decisions, value.decisions) &&
  @strategy.graph_matches_original_source_view(
    graph,
    value.occurrence.owner.graph,
  )
}

///|
fn ClientInferSourceOriginal::retained_route(
  self : Self,
) -> @acquisition.SourceAcquisitionRoute {
  match self {
    Query(requirement) =>
      @acquisition.QueryRoute(
        @query.query_sequence_requirement(
          @planning.query_material_owner(
            @planning.query_requirement_material(requirement),
          ),
        ),
      )
    Whole(acquisition) => @acquisition.WholeInputRoute(acquisition)
  }
}

///|
fn ClientInferSourceInput::matches_run(
  self : Self,
  run : @strategy.CapturedDAG,
  slot : Int32,
  after_completion : Bool,
) -> Bool {
  @strategy.captured_direct_source_receipt_matches(
    run,
    slot,
    self.original.retained_route(),
    self.source,
    _ => after_completion,
  )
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
  client_infer_source_port_slots(value.ports).all(slot => {
    value.inputs[slot].matches_run(run, slot, after_completion)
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
  value.keyed.bind(entry => {
    let lookup = entry.1.lookup
    if client_keyed_lookup_task_completed(lookup) {
      None
    } else {
      Some(lookup)
    }
  })
}

///|
fn client_infer_composed_named_source_observations(
  value : ClientInferComposedSources,
) -> Array[(String, @publication.ModelSourceObservation)] {
  let inputs = value.observation_ports.map(port => {
    (port.1, value.inputs[port.0].observation)
  })
  if value.keyed is Some((receivers, _, observation)) {
    for receiver in receivers {
      inputs.push((receiver.name(), observation))
    }
  }
  inputs
}

///|
/// Borrow the original keyed proof for an INFER or the complete Run issuer.
pub fn admit_client_keyed_source_observation(
  value : ClientKeyedLookupObservation,
  authority_scope_cid : String,
  started_at : String,
  latest : String,
) -> Result[@publication.ModelSourceObservation, ClientInferCallScopeIssue] {
  guard @planning.keyed_source_evidence_facts(
      value.lookup.left.acquisition.facts,
    )
    is Some(facts) else {
    return Err(ForeignInput)
  }
  @publication.admit_recorded_model_source_observation(
    value.source,
    value.input,
    facts.source_ref,
    facts.source_contract_cid,
    authority_scope_cid,
    facts.source_data_policy_cid,
    started_at,
    latest,
  ).map_err(issue => Evidence(issue))
}

///|
/// The complete Run borrows the same Direct Source proof as an INFER.
pub fn admit_client_run_source_receipt_observation(
  receipt : ClientInferSourceReceipt,
  authority_scope_cid : String,
  started_at : String,
  latest : String,
) -> Result[@publication.ModelSourceObservation, ClientInferCallScopeIssue] {
  admit_original_file_source_observation(
    receipt, authority_scope_cid, started_at, latest,
  ).map(value => value.observation)
}

///|
/// Bind the evidence from the original Source receiver once. Model and
/// publication can each check their own lifetime of the admitted input.
fn admit_original_file_source_observation(
  receipt : ClientInferSourceReceipt,
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
) -> Result[ClientInferSourceInput, ClientInferCallScopeIssue] {
  let { source, identity, original, logical, evidence, } = receipt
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
      logical,
      @query.captured_source_relation_logical_cid(identity),
      @query.captured_source_relation_schema_cid(identity),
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
    @publication.admit_recorded_model_source_observation(
      evidence,
      logical,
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
  Ok({ source, identity, original, logical, observation, })
}

///|
fn client_infer_source_tuple_matches(
  owner : PreparedClientProgram,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  original : ClientInferSourceOriginal,
  slot : Int32,
  direct : ClientDirectAcquisitionOccurrences,
  decision : @strategy_view.SourceDecision,
) -> Bool {
  guard direct.checks.get(slot) is Some(check) &&
    physical_equal(check, decision.original) &&
    decision.direct_read_index() == Some(slot) else {
    return false
  }
  match original {
    Query(requirement) => {
      guard original.retained_route() is @acquisition.QueryRoute(query) &&
        decision.matches_query_read(query) &&
        decision.delivery is @strategy_view.Completed(port, _) else {
        return false
      }
      client_captured_task_tuple_matches(
        owner,
        source,
        identity,
        requirement,
        port.task,
      )
    }
    Whole(acquisition) => {
      guard decision.whole_read_ports(acquisition) is Some(ports) &&
        !ports.is_empty() &&
        decision.direct_opening_task() is Some(task) else {
        return false
      }
      let subject = @checked.source_execution_subject(check)
      guard client_source_acquisition_matches_program(
          owner,
          subject.stage,
          subject.input,
          acquisition,
        ) &&
        client_task_source_owner_matches(owner, source, task) else {
        return false
      }
      @query.captured_source_matches_input_acquisition(source, acquisition) &&
      @query.captured_source_relation_identity_matches_source(identity, source)
    }
  }
}
