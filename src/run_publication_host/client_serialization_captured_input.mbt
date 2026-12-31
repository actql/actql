///|
/// A borrowed proof of the original acquisition, not another capture, ledger
/// or cleanup owner. The shared Source observation validator also serves Model
/// inputs; using it here makes no Model execution or egress claim.
pub struct ClientSerializationCapturedInput {
  owner : PreparedClientProgram
  task : Int32
  step : Int32
  source : @query.CapturedInputSource
  identity : @query.CapturedSourceRelationIdentity
  observation : @publication.ModelSourceObservation
  keyed : ClientKeyedLookupObservation?
  named_sources : Array[(String, @publication.ModelSourceObservation)]
  priv effect_inputs : ClientEffectSourceUnitInputs?
  priv direct_inputs : ClientDirectSourceInputs?
  priv whole_originals : (@resources.Ledger, @row_host.RowCapturedInputs)?
}

///|
pub fn admit_client_serialization_captured_input(
  owner : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  requirement : @planning.QueryRequirement,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  admit_client_serialization_captured_input_owned(
    owner,
    component,
    source,
    identity,
    requirement,
    logical,
    source_evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    None,
  )
}

///|
/// Borrow a completed whole Source through its original checked acquisition.
/// Whole input has no Query requirement or residual; the same captured-input
/// record and observation constructor retain its existing custody and policy.
pub fn admit_client_serialization_whole_captured_input(
  owner : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  capacity : @acquisition.SourceAcquisition,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  guard physical_equal(component.owner, owner) &&
    prepared_client_captured_prefix_count(owner) == 1 &&
    client_serialization_single_capture_shape(owner, component.task) &&
    client_single_direct_observation_covers_sources(owner) &&
    client_serialization_whole_source_task(owner, capacity) is Some(task) &&
    @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
    @query.captured_source_matches(
      source,
      @checked.source_identity(@strategy.graph_program(owner.graph)),
      preparation,
    ) &&
    @query.captured_source_matches_input_acquisition(source, capacity) &&
    @query.captured_source_relation_identity_matches_source(identity, source) &&
    @planning.source_acquisition_evidence_facts(capacity) is Some(facts) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_whole_source_owner"),
    )
  }
  let name = @acquisition.declaration(
      @acquisition.mode_input(@acquisition.source_acquisition_mode(capacity)),
    ).input_name
  admit_client_serialization_source_observation(
    owner,
    component,
    source,
    identity,
    name,
    facts,
    logical,
    source_evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    None,
    [],
  )
}

///|
/// Evidence of one physically completed Whole read. Its exact Source and
/// capacity are borrowed from the opaque RowRun capture, not supplied as DATA.
pub(all) struct ClientSerializationWholeCapture {
  capture : @row_host.RowSourceCapture
  identity : @query.CapturedSourceRelationIdentity
  logical : @publication.RunEvidenceValue
  source_evidence : @publication.RunEvidenceValue
  started_at : String
  completed_at : String
}

///|
/// Admit the ordered Whole captures selected by the original Content graph.
/// The installed caller also proves each RowRun belongs to its adopted Run.
/// This borrows the existing captures in that Run's ledger; it neither
/// acquires data nor creates a new holding or release obligation.
pub fn admit_client_serialization_whole_captured_inputs(
  owner : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  ledger : @resources.Ledger,
  captures : Array[ClientSerializationWholeCapture],
  authority_scope_cid : String,
  max_work : Int32,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  let mismatch = @publication.RunEvidenceReferenceMismatch(
    "content_whole_source_owner",
  )
  guard client_serialization_plan_direct_occurrences(component, owner)
    is Some(occurrences) &&
    !captures.is_empty() &&
    captures.length() <= max_work &&
    captures.length() == client_direct_acquisition_occurrence_count(occurrences) else {
    return Err(mismatch)
  }
  let original_tokens = []
  let named_sources = []
  let mut first_source = None
  let names : Map[(Int32, String), Unit] = Map([])
  let evidence_ids : Map[String, Unit] = Map([])
  for index, item in captures {
    guard @row_host.row_capture_input(item.capture) is Some(token) &&
      @row_host.row_captured_input_source_original(token) is Some(capacity) &&
      @row_host.row_captured_input_source(token) is Some(source) &&
      client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, original_input, task)) &&
      client_direct_acquisition_occurrence_subject(occurrences, index)
      is Some(subject) &&
      subject.request is @acquisition.Direct(mode, _) &&
      physical_equal(mode, @acquisition.source_acquisition_mode(capacity)) &&
      client_source_acquisition_matches_program(
        owner, stage, original_input, capacity,
      ) &&
      @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
      @query.captured_source_matches(
        source,
        @checked.source_identity(@strategy.graph_program(owner.graph)),
        preparation,
      ) &&
      @query.captured_source_matches_input_acquisition(source, capacity) &&
      @query.captured_source_relation_identity_matches_source(
        item.identity,
        source,
      ) &&
      @planning.source_acquisition_evidence_facts(capacity) is Some(facts) else {
      return Err(mismatch)
    }
    let name = @acquisition.declaration(@acquisition.mode_input(mode)).input_name
    // Input names belong to their declaring Stage. The occurrence and the
    // ordered evidence, not a global alias, distinguish each Whole original.
    if names.contains((stage, name)) {
      return Err(
        @publication.RunEvidenceReferenceMismatch("content_source_names"),
      )
    }
    names[(stage, name)] = ()
    let observation = match
      admit_client_serialization_source_observation_value(
        item.identity,
        facts,
        item.logical,
        item.source_evidence,
        authority_scope_cid,
        item.started_at,
        item.completed_at,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    // The ordinary Receipt requires distinct ordered evidence. A duplicate
    // cannot discharge two occurrences by deduplicating the inventory.
    let citation = @publication.model_source_observation_fields(observation).0
    if evidence_ids.contains(citation) {
      return Err(
        @publication.RunEvidenceReferenceMismatch("content_source_evidence"),
      )
    }
    evidence_ids[citation] = ()
    if index == 0 {
      first_source = Some((source, item.identity, observation))
    }
    original_tokens.push(token)
    named_sources.push((name, observation))
  }
  guard first_source is Some((source, identity, observation)) &&
    @row_host.borrow_row_captured_input_originals(
      original_tokens, ledger, max_work,
    )
    is Some(originals) else {
    return Err(mismatch)
  }
  Ok({
    owner,
    task: component.task,
    step: component.step,
    source,
    identity,
    observation,
    keyed: None,
    named_sources,
    effect_inputs: None,
    direct_inputs: None,
    whole_originals: Some((ledger, originals)),
  })
}

///|
// Read the existing checked occurrence without rebuilding its route or its
// inventory. The original whole-capture port already binds the acquisition,
// parameters and supplied input to this same prepared task.
fn client_serialization_whole_source_task(
  owner : PreparedClientProgram,
  capacity : @acquisition.SourceAcquisition,
) -> Int32? {
  let checked = @strategy.graph_program(owner.graph)
  for index in 0..<@checked.source_execution_count(checked) {
    let check = @checked.source_execution_at(checked, index).unwrap()
    let subject = @checked.source_execution_subject(check)
    if @checked.source_execution_kind(check) is @checked.CarrierResponse &&
      subject.request is @acquisition.Direct(mode, _) &&
      physical_equal(mode, @acquisition.source_acquisition_mode(capacity)) &&
      client_source_acquisition_matches_program(
        owner,
        subject.stage,
        subject.input,
        capacity,
      ) {
      return @strategy.graph_stage_operation_task(owner.graph, subject.stage, 0)
    }
  }
  None
}

///|
/// Use the retained serialization view of this exact Effect compilation. No
/// replacement Program, Source acquisition or Model authority is constructed.
pub fn admit_client_effect_serialization_whole_captured_input(
  run : ClientCompiledRun,
  owner : PreparedClientEffectComputation,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  capacity : @acquisition.SourceAcquisition,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  guard run.compilation is Effects(allowed) &&
    physical_equal(allowed.compilation.owner, owner) &&
    client_compiled_run_serialization(run) is Some(component) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_effect_owner"),
    )
  }
  admit_client_serialization_whole_captured_input(
    run.owner,
    component,
    source,
    identity,
    capacity,
    logical,
    source_evidence,
    authority_scope_cid,
    started_at,
    completed_at,
  )
}

///|
/// Retain both original Source obligations. The opaque lookup observation is
/// bound to this exact left capture, key-set and Program; equal evidence JSON
/// from another lookup cannot replace it or authorize further provider I/O.
pub fn admit_client_keyed_serialization_captured_input(
  owner : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  requirement : @planning.QueryRequirement,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  keyed : ClientKeyedLookupObservation,
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  admit_client_serialization_captured_input_owned(
    owner,
    component,
    source,
    identity,
    requirement,
    logical,
    source_evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    Some(keyed),
  )
}

///|
fn admit_client_serialization_captured_input_owned(
  owner : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  requirement : @planning.QueryRequirement,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed : ClientKeyedLookupObservation?,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  let task = component.task
  let step = component.step
  guard physical_equal(component.owner, owner) &&
    prepared_client_captured_prefix_count(owner) == 1 &&
    client_serialization_single_capture_shape(owner, task) &&
    client_captured_task_tuple_matches(owner, source, identity, requirement, 0) &&
    @planning.query_requirement_source_evidence_facts(requirement)
    is Some(facts) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_source_owner"),
    )
  }
  let keyed_sources : Array[(String, @publication.ModelSourceObservation)] = []
  match keyed {
    None =>
      if !client_single_direct_observation_covers_sources(owner) {
        return Err(
          @publication.RunEvidenceReferenceMismatch("content_source_coverage"),
        )
      }
    Some(keyed) => {
      let acquisition = keyed.lookup.left.acquisition
      guard acquisition.program is KeyedPure(original) &&
        physical_equal(original, owner) &&
        client_keyed_left_single_source_matches(keyed.lookup.left, source) &&
        client_keyed_acquisition_reaches_serialization(
          owner, acquisition, task, step,
        ) &&
        client_keyed_observation_covers_sources(owner, acquisition, requirement) &&
        client_keyed_lookup_observation_wires(keyed) is Some(_) &&
        @planning.keyed_source_evidence_facts(acquisition.facts) is Some(right) else {
        return Err(
          @publication.RunEvidenceReferenceMismatch(
            "content_keyed_source_owner",
          ),
        )
      }
      if @publication.admit_completed_source_observation_binding(
          keyed.source,
          keyed.input,
          right.source_ref,
          right.source_contract_cid,
          authority_scope_cid,
          right.source_data_policy_cid,
          100000,
          10000,
          100,
        )
        is Err(_) {
        return Err(
          @publication.RunEvidenceReferenceMismatch(
            "content_keyed_source_evidence",
          ),
        )
      }
      let subject = @checked.source_execution_subject(acquisition.check)
      guard @pipeline.input_at(
          @lower.pipeline(@lower.bound_preparation(acquisition.owner)),
          subject.input,
        )
        is Some((name, _)) &&
        name != @planning.query_requirement_site(requirement).1 else {
        return Err(
          @publication.RunEvidenceReferenceMismatch("content_source_names"),
        )
      }
      let observation = match
        @publication.admit_model_source_observation(
          keyed.source,
          keyed.input,
          right.source_ref,
          right.source_contract_cid,
          authority_scope_cid,
          right.source_data_policy_cid,
          started_at,
          completed_at,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      keyed_sources.push((name, observation))
    }
  }
  admit_client_serialization_source_observation(
    owner,
    component,
    source,
    identity,
    @planning.query_requirement_site(requirement).1,
    facts,
    logical,
    source_evidence,
    authority_scope_cid,
    started_at,
    completed_at,
    keyed,
    keyed_sources,
  )
}

///|
fn admit_client_serialization_source_observation(
  owner : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  name : String,
  facts : @planning.QuerySourceEvidenceFacts,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
  keyed : ClientKeyedLookupObservation?,
  keyed_sources : Array[(String, @publication.ModelSourceObservation)],
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  let observation = match
    admit_client_serialization_source_observation_value(
      identity, facts, logical, source_evidence, authority_scope_cid, started_at,
      completed_at,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let named_sources = [(name, observation)]
  for item in keyed_sources {
    named_sources.push(item)
  }
  Ok({
    owner,
    task: component.task,
    step: component.step,
    source,
    identity,
    observation,
    keyed,
    named_sources,
    effect_inputs: None,
    direct_inputs: None,
    whole_originals: None,
  })
}

///|
fn admit_client_serialization_source_observation_value(
  identity : @query.CapturedSourceRelationIdentity,
  facts : @planning.QuerySourceEvidenceFacts,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  started_at : String,
  completed_at : String,
) -> Result[
  @publication.ModelSourceObservation,
  @publication.RunEvidenceValueIssue,
] {
  let values = @planning.query_source_evidence_fact_values(facts)
  if @publication.admit_completed_source_input_logical(
      logical,
      @query.captured_source_relation_logical_cid(identity),
      @query.captured_source_relation_schema_cid(identity),
      values[1],
      "{\"stable\":false,\"keys\":[]}",
      4096,
      128,
      16,
    )
    is Err(_) {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_source_input"),
    )
  }
  @publication.admit_model_source_observation(
    source_evidence,
    logical,
    values[0],
    values[1],
    authority_scope_cid,
    values[3],
    started_at,
    completed_at,
  )
}

///|
fn client_serialization_whole_captures_live(
  captured : ClientSerializationCapturedInput,
) -> Bool {
  if captured.keyed is Some(lookup) &&
    client_keyed_lookup_observation_originals(lookup) is None {
    return false
  }
  if captured.direct_inputs is Some(inputs) {
    return inputs.captures.all(@query.captured_source_available)
  }
  match captured.whole_originals {
    Some((ledger, originals)) =>
      @row_host.row_captured_inputs_borrowed_available(originals, ledger)
    None => true
  }
}

///|
fn client_serialization_captured_input_matches(
  captured : ClientSerializationCapturedInput,
  run : ClientCompiledRun,
  input : ClientSerializationInput,
) -> Bool {
  guard client_compiled_run_serialization(run) is Some(component) else {
    return false
  }
  physical_equal(captured.owner, run.owner) &&
  captured.task == component.task &&
  captured.step == component.step &&
  @lower.serialization_step(input.barrier) == captured.step &&
  physical_equal(
    @lower.serialization_owner(input.barrier),
    @lower.serialization_owner(component.barrier),
  ) &&
  @query.captured_source_relation_identity_matches_source(
    captured.identity,
    captured.source,
  ) &&
  client_serialization_whole_captures_live(captured)
}

///|
/// The installed occurrence inventory has already bound the receiving port,
/// original acquisition, admission, definition and completed observation.
pub fn bind_client_effect_content_input(
  run : ClientCompiledRun,
  selected : (ClientEffectSourceUnitInputs, String, String, String)?,
  input : ClientSerializationInput,
  receipt : @execution.CompletedRelationExportReceipt,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientSerializationInputEvidence,
  @publication.RunEvidenceValueIssue,
] {
  guard selected is Some((units, authority, started, completed)) else {
    return bind_client_serialization_input_identity(
      run, input, receipt, max_bytes, max_nodes, max_depth,
    )
  }
  let captured = admit_effect_content_sources(
    run, units, authority, started, completed,
  )
  captured.bind(value => {
    bind_client_acquired_serialization_input_identity(
      run, input, receipt, value, max_bytes, max_nodes, max_depth,
    )
  })
}

///|
fn admit_effect_content_sources(
  run : ClientCompiledRun,
  units : ClientEffectSourceUnitInputs,
  authority : String,
  started : String,
  completed : String,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  let sources = units.source
  let owner = run.owner
  let mismatch = @publication.RunEvidenceReferenceMismatch(
    "content_effect_owner",
  )
  guard run.compilation is Effects(allowed) &&
    physical_equal(allowed.compilation.owner, units.owner) &&
    client_compiled_run_serialization(run) is Some(component) &&
    physical_equal(component.owner, owner) &&
    client_direct_acquisition_occurrences_match_effect_program(
      sources.occurrences,
      units.owner,
    ) &&
    client_serialization_plan_direct_occurrences(component, owner)
    is Some(original) &&
    sources.captures.length() == original.checks.length() &&
    sources.occurrences.bindings == original.bindings else {
    return Err(mismatch)
  }
  admit_serialization_source_originals(
    owner,
    component,
    sources,
    original,
    authority,
    started,
    completed,
    None,
  ).map(captured => { ..captured, effect_inputs: Some(units), })
}

///|
/// Bind scheduled Content to the receipts already delivered to its original
/// admitted Pure graph. Both the ordinary Run observation and the Content
/// proof retain that one vetted acquisition inventory.
pub fn prepare_client_compiled_serialization_source_originals(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrences : ClientDirectAcquisitionOccurrences,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority : String,
  policy : String,
  started : String,
  completed : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_source_metadata~ : Int64,
  keyed~ : ClientKeyedLookupObservation?,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  guard client_compiled_run_serialization(run) is Some(component) &&
    client_serialization_plan_matches_program(component, run.owner) &&
    client_direct_acquisition_occurrences_match_program(occurrences, run.owner) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_source_owner"),
    )
  }
  prepare_client_compiled_direct_source_originals(
    run,
    definition,
    occurrences,
    captures,
    identities,
    originals,
    sources,
    inputs,
    authority,
    policy,
    max_bytes,
    max_nodes,
    max_depth,
    retained_source_metadata~,
    keyed~,
  ).bind(value => {
    admit_serialization_source_originals(
      run.owner,
      component,
      value.0,
      occurrences,
      authority,
      started,
      completed,
      keyed,
    )
  })
}

///|
fn admit_serialization_source_originals(
  owner : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  sources : ClientDirectSourceInputs,
  original : ClientDirectAcquisitionOccurrences,
  authority : String,
  started : String,
  completed : String,
  keyed : ClientKeyedLookupObservation?,
) -> Result[
  ClientSerializationCapturedInput,
  @publication.RunEvidenceValueIssue,
] {
  let mismatch = @publication.RunEvidenceReferenceMismatch(
    "content_source_owner",
  )
  let named_sources = []
  let mut first_source = None
  let names : Map[(Int32, String), Unit] = Map([])
  let evidence_ids : Map[String, Unit] = Map([])
  for index, source in sources.captures {
    guard physical_equal(
        original.checks[index],
        sources.occurrences.checks[index],
      ) &&
      client_direct_acquisition_occurrence_at(original, index)
      is Some((stage, ordinal, task)) &&
      @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
      @query.captured_source_matches(
        source,
        @checked.source_identity(@strategy.graph_program(owner.graph)),
        preparation,
      ) &&
      @query.captured_source_relation_identity_matches_source(
        sources.identities[index],
        source,
      ) else {
      return Err(mismatch)
    }
    let (name, facts) = match sources.originals[index] {
      WholeSourceOriginal(capacity) => {
        guard client_source_acquisition_matches_program(
            owner, stage, ordinal, capacity,
          ) &&
          @query.captured_source_matches_input_acquisition(source, capacity) &&
          @planning.source_acquisition_evidence_facts(capacity) is Some(facts) else {
          return Err(mismatch)
        }
        (
          @acquisition.declaration(
            @acquisition.mode_input(
              @acquisition.source_acquisition_mode(capacity),
            ),
          ).input_name,
          facts,
        )
      }
      QuerySourceOriginal(requirement) => {
        guard client_captured_task_tuple_matches(
            owner,
            source,
            sources.identities[index],
            requirement,
            task,
          ) &&
          @planning.query_requirement_source_evidence_facts(requirement)
          is Some(facts) else {
          return Err(mismatch)
        }
        (@planning.query_requirement_site(requirement).1, facts)
      }
    }
    let identity = sources.identities[index]
    let observation = match
      admit_client_serialization_source_observation_value(
        identity,
        facts,
        sources.inputs[index],
        sources.sources[index],
        authority,
        started,
        completed,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let citation = @publication.model_source_observation_fields(observation).0
    if names.contains((stage, name)) || evidence_ids.contains(citation) {
      return Err(mismatch)
    }
    names[(stage, name)] = ()
    evidence_ids[citation] = ()
    if first_source is None {
      first_source = Some((source, identity, observation))
    }
    named_sources.push((name, observation))
  }
  guard first_source is Some((source, identity, observation)) else {
    return Err(mismatch)
  }
  if keyed is Some(right) {
    let acquisition = right.lookup.left.acquisition
    let subject = @checked.source_execution_subject(acquisition.check)
    guard client_keyed_acquisition_reaches_serialization(
        owner,
        acquisition,
        component.task,
        component.step,
      ) &&
      @planning.keyed_source_evidence_facts(acquisition.facts) is Some(facts) &&
      @pipeline.input_at(
        @lower.pipeline(@lower.bound_preparation(acquisition.owner)),
        subject.input,
      )
      is Some((name, _)) &&
      !names.contains((subject.stage, name)) &&
      !evidence_ids.contains(
        @publication.run_evidence_value_identity(right.source),
      ) else {
      return Err(mismatch)
    }
    let observed = @publication.admit_model_source_observation(
      right.source,
      right.input,
      facts.source_ref,
      facts.source_contract_cid,
      authority,
      facts.source_data_policy_cid,
      started,
      completed,
    )
    match observed {
      Ok(value) => named_sources.push((name, value))
      Err(issue) => return Err(issue)
    }
  }
  Ok({
    owner,
    task: component.task,
    step: component.step,
    source,
    identity,
    observation,
    keyed,
    named_sources,
    effect_inputs: None,
    direct_inputs: Some(sources),
    whole_originals: None,
  })
}
