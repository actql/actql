///|
pub(all) enum ClientAcquisitionIssue {
  MissingStage
  MissingRequests
  UnsupportedAcquisition(@acquisition.QueryAcquisitionIssue)
}

///|
pub(all) enum ClientQueryRequirementIssue {
  Acquisition(ClientAcquisitionIssue)
  Sequence(@query.QuerySequenceIssue)
  Material(@planning.QueryMaterialIssue)
  Requirement(@planning.QueryRequirementIssue)
}

///|
/// Select a physical acquisition only from the requests sealed by the same
/// checked Program that owns the downstream Run graph. This remains a logical
/// acquisition; the Host must separately authorize a physical source and
/// retain its observed output before opening the captured Run.
pub fn prepare_client_query_acquisition(
  prepared : PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
) -> Result[@acquisition.QueryAcquisition, ClientAcquisitionIssue] {
  let identity = @checked.source_identity(
    @strategy.graph_program(prepared.graph),
  )
  guard @context.program_identity_stage_at(identity, stage) is Some(_) else {
    return Err(MissingStage)
  }
  guard @context.program_identity_stage_requests(identity, stage)
    is Some(requests) else {
    return Err(MissingRequests)
  }
  @acquisition.derive_query_acquisition(requests, source_index, 1000000).map_err(issue => {
      UnsupportedAcquisition(issue)
    },
  )
}

///|
/// Compiler-only shape selection retains query-time dependencies unresolved.
/// It supplies no physical predicate material or execution context.
fn prepare_client_query_acquisition_shape(
  prepared : PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
) -> Result[@acquisition.QueryAcquisition, ClientAcquisitionIssue] {
  let identity = @checked.source_identity(
    @strategy.graph_program(prepared.graph),
  )
  guard @context.program_identity_stage_at(identity, stage) is Some(_) else {
    return Err(MissingStage)
  }
  guard @context.program_identity_stage_requests(identity, stage)
    is Some(requests) else {
    return Err(MissingRequests)
  }
  @acquisition.derive_query_acquisition_shape(requests, source_index, 1000000).map_err(issue => {
      UnsupportedAcquisition(issue)
    },
  )
}

///|
/// Derive the same checked acquisition from an Effectful Program without
/// exposing its private Effect-free graph view to an installed adapter.
pub fn prepare_client_effect_query_acquisition(
  prepared : PreparedClientEffectComputation,
  stage : Int32,
  source_index : Int32,
) -> Result[@acquisition.QueryAcquisition, ClientAcquisitionIssue] {
  prepare_client_query_acquisition(
    client_effect_program_view(prepared),
    stage,
    source_index,
  )
}

///|
/// Issue a requirement for the same acquisition used to prepare its prefix.
/// The sequence verifies the Query-time context and the requirement verifies
/// the original Program requests before admitting the resulting material.
pub fn prepare_client_query_requirement_from_acquisition(
  graph : @strategy.CheckedDAG,
  generated : @execution.GeneratedSequence,
  acquisition : @acquisition.QueryAcquisition,
  guards : @planning.QueryLogicalGuards,
  limits : @planning.QueryMaterialLimits,
) -> Result[@planning.QueryRequirement, ClientQueryRequirementIssue] {
  let sequence = match
    @query.prepare_query_sequence(acquisition, generated, limits.max_work) {
    Ok(value) => value
    Err(issue) => return Err(Sequence(issue))
  }
  let material = match @planning.prepare_query_material(sequence, limits) {
    Ok(value) => value
    Err(issue) => return Err(Material(issue))
  }
  let identity = @checked.source_identity(@strategy.graph_program(graph))
  @planning.prepare_query_requirement(material, identity, guards, limits).map_err(issue => {
      Requirement(issue)
    },
  )
}

///|
/// Read-only correspondence for a later physical Source parent. The exact
/// checked Program, stage requests and original source occurrence must own
/// this requirement; equal canonical identities do not replace those owners.
/// This neither prepares another acquisition nor issues resource/read authority.
pub fn client_query_requirement_matches_program(
  prepared : PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
  requirement : @planning.QueryRequirement,
) -> Bool {
  let identity = @checked.source_identity(
    @strategy.graph_program(prepared.graph),
  )
  guard @context.program_identity_stage_requests(identity, stage)
    is Some(requests) else {
    return false
  }
  let sequence = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  let acquisition = @query.query_sequence_requirement(sequence)
  physical_equal(@planning.query_requirement_program(requirement), identity) &&
  physical_equal(@acquisition.query_acquisition_owner(acquisition), requests) &&
  @acquisition.query_acquisition_source_index(acquisition) == source_index
}

///|
/// Same original checked Effect preparation, without exposing its graph or
/// re-labelling a pure requirement as an Effect read or permission.
pub fn client_query_requirement_matches_effect_program(
  prepared : PreparedClientEffectComputation,
  stage : Int32,
  source_index : Int32,
  requirement : @planning.QueryRequirement,
) -> Bool {
  client_query_requirement_matches_program(
    client_effect_program_view(prepared),
    stage,
    source_index,
    requirement,
  )
}

///|
/// The graph seals the complete acquisition prefix. Physical task ordinals
/// outside this prefix cannot be substituted as acquired roots.
pub fn prepared_client_captured_prefix_count(
  value : PreparedClientProgram,
) -> Int32 {
  @strategy.graph_captured_prefix(value.graph)
}

///|
/// Inline Whole inputs can have no captured-task prefix. Use the checked
/// Source inventory when selecting Result policy and ordinary Host routing.
pub fn prepared_client_has_checked_sources(
  value : PreparedClientProgram,
) -> Bool {
  @strategy.graph_has_checked_sources(value.graph)
}

///|
/// The ordinary receipt can bind the checked Source before Local evaluation.
/// An installation with only a Query receipt keeps its checked Query input.
pub fn prepared_client_source_evidence_facts(
  value : PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
) -> @planning.QuerySourceEvidenceFacts? {
  let identity = @checked.source_identity(@strategy.graph_program(value.graph))
  guard @context.program_identity_stage_requests(identity, stage)
    is Some(requests) else {
    return None
  }
  match
    @planning.source_request_declares_query_receipt(requests, source_index) {
    Ok(true) =>
      prepare_client_source_acquisition(value, stage, source_index)
      .to_option()
      .bind(@planning.source_acquisition_evidence_facts)
    Ok(false) =>
      prepare_client_query_acquisition(value, stage, source_index)
      .to_option()
      .bind(@planning.query_acquisition_source_evidence_facts)
    Err(_) => None
  }
}

///|
pub fn prepared_client_captured_task_source_matches(
  value : PreparedClientProgram,
  source : @query.CapturedInputSource,
  task : Int32,
) -> Bool {
  task >= 0 &&
  task < prepared_client_captured_prefix_count(value) &&
  client_task_source_owner_matches(value, source, task)
}

///|
// A selected Whole input can belong to a later receiving task. The checked
// graph and the captured read must agree on its actual prepared owner.
fn client_task_source_owner_matches(
  value : PreparedClientProgram,
  source : @query.CapturedInputSource,
  task : Int32,
) -> Bool {
  guard @strategy.graph_task_owner(value.graph, task) is Some(owner) else {
    return false
  }
  @query.captured_source_matches(
    source,
    @checked.source_identity(@strategy.graph_program(value.graph)),
    owner,
  )
}

///|
/// Bind the whole capture tuple to the exact task owner, even when two
/// captures have identical content, schemas, or source contract CIDs.
fn client_captured_task_tuple_matches(
  value : PreparedClientProgram,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  requirement : @planning.QueryRequirement,
  task : Int32,
) -> Bool {
  guard @strategy.graph_task_owner(value.graph, task) is Some(owner) else {
    return false
  }
  prepared_client_captured_task_source_matches(value, source, task) &&
  @query.captured_source_relation_identity_matches_source(identity, source) &&
  physical_equal(
    @planning.query_requirement_program(requirement),
    @checked.source_identity(@strategy.graph_program(value.graph)),
  ) &&
  physical_equal(
    @query.query_sequence_owner(
      @planning.query_material_owner(
        @planning.query_requirement_material(requirement),
      ),
    ),
    owner,
  )
}

///|
// Repeated imports and reversed JOINs can visit the same checked Sources in
// different orders. Each role and owner must match exactly once, without
// changing the original invocation order or either policy's canonical bytes.
fn client_publication_occurrences_cover(
  candidate : @checked.EffectivePolicy,
  original : @checked.EffectivePolicy,
) -> Bool {
  let count = @checked.effective_policy_occurrence_count(original)
  let covering_count = @checked.effective_policy_occurrence_count(candidate)
  let matched = Array::make(covering_count, false)
  for index in 0..<count {
    guard @checked.effective_policy_occurrence_at(original, index)
      is Some(required) else {
      return false
    }
    let mut found = -1
    for covering in 0..<covering_count {
      let same = match
        (required, @checked.effective_policy_occurrence_at(candidate, covering)) {
        (@checked.DirectPolicy(a), Some(@checked.DirectPolicy(b))) =>
          physical_equal(a, b)
        (@checked.KeyedResponsePolicy(a), Some(@checked.KeyedResponsePolicy(b))) =>
          physical_equal(a, b)
        (
          @checked.KeyedStaticRequestPolicy(a),
          Some(@checked.KeyedStaticRequestPolicy(b)),
        ) => physical_equal(a, b)
        _ => false
      }
      if same {
        if found >= 0 {
          return false
        }
        found = covering
      }
    }
    if found < 0 || matched[found] {
      return false
    }
    matched[found] = true
  }
  true
}

///|
// A checked slice can add unknown provenance without changing any original
// Source contributor. Reuse only the already checked conservative policy:
// equal CIDs alone cannot substitute foreign occurrences, roles or copies.
fn client_publication_unknown_policy_join(
  left : @checked.PublicationSourcePolicy,
  right : @checked.PublicationSourcePolicy,
) -> @checked.PublicationSourcePolicy? {
  let count = @checked.effective_policy_occurrence_count(left.effective)
  guard left.cid != right.cid &&
    left.unknown_provenance != right.unknown_provenance &&
    count > 0 &&
    count == @checked.effective_policy_occurrence_count(right.effective) &&
    @checked.effective_policy_source_count(left.effective) ==
    @checked.effective_policy_source_count(right.effective) else {
    return None
  }
  if !client_publication_occurrences_cover(left.effective, right.effective) {
    return None
  }
  for index in 0..<@checked.effective_policy_source_count(left.effective) {
    if @checked.effective_policy_source_at(left.effective, index) !=
      @checked.effective_policy_source_at(right.effective, index) {
      return None
    }
  }
  // The immutable nominal occurrences above also bind their original response
  // policies. No response CID is inferred from a surrounding Catalog or source.
  let conservative = if left.unknown_provenance { left } else { right }
  if @checked.publication_policy_classification(conservative)
    is @environment.Unknown {
    Some(conservative)
  } else {
    None
  }
}

///|
/// Resolve effective policy from every exact checked final Result occurrence.
/// Missing, incompatible, or incomplete checked Source provenance is rejected;
/// the first acquisition policy is never promoted to a Run-wide policy.
pub fn prepared_client_publication_data_policy_cid(
  value : PreparedClientProgram,
) -> String? {
  let graph = value.graph
  let program = @strategy.graph_program(graph)
  select_client_publication_data_policy(
    program,
    @strategy.graph_result_count(graph),
    result => {
      guard @strategy.graph_result_task(graph, result) is Some(task) &&
        @strategy.graph_task_unit_index(graph, task) is Some(unit) &&
        @strategy.graph_result_occurrence(graph, result) is Some(occurrence) &&
        @strategy.graph_task_owner(graph, task) is Some(owner) &&
        physical_equal(
          @execution.managed_result_occurrence_owner(occurrence),
          owner,
        ) else {
        return None
      }
      Some((unit, @execution.managed_result_occurrence_port(occurrence)))
    },
  )
}

///|
/// Bound Check can decide whether the original exports have a covering Source
/// policy before allocating physical Tasks. Publication still binds each
/// physical Result occurrence to its nominal owner.
pub fn client_checked_source_publication_policy_available(
  program : @checked.CheckedProgram,
) -> Bool {
  if @checked.checked_program_has_effects(program) ||
    @checked.source_execution_count(program) == 0 {
    return true
  }
  let incoming = @context.incoming_links_requirements(
    @context.program_incoming_gates_owner(@checked.incoming_gates(program)),
  )
  let wiring = @context.program_incoming_wiring(incoming)
  let count = @stage_results.export_count(wiring)
  if count == 0 {
    return true
  }
  select_client_publication_data_policy(program, count, index => {
    @stage_results.export_at(wiring, index).map(exported => {
      let unit = @stage_parameters.stage_index(
        @stage_results.stage_port_source(@stage_results.export_stage(exported)),
      )
      (unit, @stage_results.export_port(exported))
    })
  })
  is Some(_)
}

///|
fn select_client_publication_data_policy(
  program : @checked.CheckedProgram,
  count : Int32,
  exported_port : (Int32) -> (Int32, @results.ResultPort)?,
) -> String? {
  let policies : Array[@checked.PublicationSourcePolicy] = []
  for result in 0..<count {
    guard exported_port(result) is Some((unit, port)) &&
      client_checked_result_source_policy(program, unit, port) is Some(policy) else {
      return None
    }
    policies.push(policy)
  }
  let mut selected : @checked.PublicationSourcePolicy? = None
  for candidate in policies {
    if !client_publication_policy_covers_source_responses(program, candidate) ||
      !policies.all(original => {
        client_publication_policy_contains_result(candidate, original)
      }) {
      continue
    }
    match selected {
      None => selected = Some(candidate)
      Some(prior) => if prior.cid != candidate.cid { return None }
    }
  }
  selected.map(policy => policy.cid)
}

///|
fn client_checked_result_source_policy(
  program : @checked.CheckedProgram,
  unit : Int32,
  port : @results.ResultPort,
) -> @checked.PublicationSourcePolicy? {
  guard @checked.unit_publication_count(program, unit) is Some(publications) else {
    return None
  }
  let mut found : @checked.PublicationSourcePolicy? = None
  for index in 0..<publications {
    let publication = @checked.unit_publication_at(program, unit, index).unwrap()
    let resolution = @context.publication_row_limit_result(
      @checked.publication_selection(publication),
    )
    if resolution.stage == unit &&
      physical_equal(resolution.port, port) &&
      physical_equal(
        @results.port_result(resolution.port),
        @results.port_result(port),
      ) {
      if found is Some(_) {
        return None
      }
      found = @checked.publication_source_policy(publication)
    }
  }
  found
}

///|
// Select only an already checked conservative representative. A Result may
// retain fewer original contributors than another exported Result; it cannot
// manufacture a policy union, replace an occurrence with an equal CID, or
// erase unknown provenance/classification from that original Result.
fn client_publication_policy_contains_result(
  candidate : @checked.PublicationSourcePolicy,
  original : @checked.PublicationSourcePolicy,
) -> Bool {
  let count = @checked.effective_policy_occurrence_count(original.effective)
  let covering_count = @checked.effective_policy_occurrence_count(
    candidate.effective,
  )
  let sources = @checked.effective_policy_source_count(original.effective)
  let covering_sources = @checked.effective_policy_source_count(
    candidate.effective,
  )
  if count < 1 ||
    count > covering_count ||
    sources > covering_sources ||
    (original.unknown_provenance && !candidate.unknown_provenance) ||
    @checked.combine_classification(
      @checked.publication_policy_classification(original),
      @checked.publication_policy_classification(candidate),
    ) !=
    @checked.publication_policy_classification(candidate) {
    return false
  }
  if count == covering_count &&
    sources == covering_sources &&
    original.cid != candidate.cid {
    return client_publication_unknown_policy_join(original, candidate).map(selected => {
        physical_equal(selected, candidate)
      }) ==
      Some(true)
  }
  if !client_publication_occurrences_cover(
      candidate.effective,
      original.effective,
    ) {
    return false
  }
  for index in 0..<sources {
    let source = @checked.effective_policy_source_at(original.effective, index)
    if source is None {
      return false
    }
    let mut found = 0
    for covering in 0..<covering_sources {
      if @checked.effective_policy_source_at(candidate.effective, covering) ==
        source {
        found += 1
      }
    }
    if found != 1 {
      return false
    }
  }
  true
}

///|
// Whole-Run publication retains every actual response original,
// including a downstream keyed response. Source coordinates and equal CIDs
// are not substitutes for the same checked occurrence. The policy owns the
// existing inventory; this read-only comparison constructs no second policy.
fn client_publication_policy_covers_source_responses(
  program : @checked.CheckedProgram,
  policy : @checked.PublicationSourcePolicy,
) -> Bool {
  let owner = @checked.source_identity(program)
  let policy_count = @checked.publication_policy_source_count(policy)
  let mut responses = 0
  for index in 0..<@checked.source_execution_count(program) {
    let original = @checked.source_execution_at(program, index).unwrap()
    let response = match @checked.source_execution_kind(original) {
      @checked.CarrierResponse =>
        @checked.source_execution_subject(original).request
        is @acquisition.Direct(_, _) &&
        !@strategy_view.checked_direct_source_has_no_receiving_use(
          program, original,
        )
      @checked.KeyedResponse(_) => true
      _ => false
    }
    if response {
      if !physical_equal(
          @checked.source_execution_subject(original).owner,
          owner,
        ) {
        return false
      }
      let mut occurrences = 0
      for policy_index in 0..<policy_count {
        if @checked.publication_policy_source_at(policy, policy_index)
          is Some(candidate) &&
          physical_equal(candidate, original) {
          occurrences += 1
        }
      }
      if occurrences != 1 {
        return false
      }
      responses += 1
    }
  }

  // Extra, duplicate or foreign policy entries cannot fill a missing original.
  responses == policy_count
}
