///|
let source_free_effect_result_scope_body : String =
  #|{"sources":[],"version":"actql-acquisition-scope/0.1"}

///|
let source_free_effect_result_scope_cid : String = "sha256:" +
  @sha.hex(@utf8.encode(source_free_effect_result_scope_body))

///|
fn source_free_effect_result_scope_matches(
  scope : @publication.PublicationContract,
) -> Bool {
  @publication.publication_contract_name(scope) == "acquisition_scope" &&
  @publication.publication_contract_identity(scope) ==
  source_free_effect_result_scope_cid
}

///|
/// Borrow the acquisition scope sealed by the actual source-free Artifact.
/// The original Run Invocation and checked compilation must both agree.
pub fn client_effect_source_free_result_original_scope(
  artifact : ClientEffectLocalResultArtifact,
  publication : ClientEffectInvocationOriginal,
) -> @publication.PublicationContract? {
  source_free_effect_result_scope_for_run(
    artifact,
    publication.compilation.owner,
    publication.invocation,
  )
}

///|
pub fn source_free_effect_result_scope_for_run(
  artifact : ClientEffectLocalResultArtifact,
  owner : PreparedClientEffectComputation,
  run_invocation : @publication.PublicationContract,
) -> @publication.PublicationContract? {
  let unit = artifact.invocation.unit
  guard artifact.run_invocation is Some(invocation) &&
    physical_equal(invocation, run_invocation) &&
    artifact.scope is Some(scope) &&
    source_free_effect_result_scope_matches(scope) &&
    client_effect_local_invocation_matches(artifact.invocation, owner, unit) &&
    checked_source_free_effect_unit(owner, unit, artifact.custody) is Ok(_) else {
    return None
  }
  Some(scope)
}

///|
priv enum PreconsumerEffectPublicationPolicy {
  CapturedPolicy(@publication.CapturedEffectDependencyBody)
  AdoptedPolicy(String)
}

///|
fn PreconsumerEffectPublicationPolicy::cid(
  self : PreconsumerEffectPublicationPolicy,
) -> String {
  match self {
    CapturedPolicy(original) =>
      @publication.captured_effect_dependency_body_cid(original)
    AdoptedPolicy(cid) => cid
  }
}

///|
fn checked_preconsumer_source_free_effect_result_policy(
  compiled : ClientCompiledRun,
  receiver : ClientInferPlanGraph,
  run_definition : @publication.PublicationContract,
  captured_definition_cid : String?,
  unit : Int32,
  names : Array[String],
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  PreconsumerEffectPublicationPolicy,
  ClientEffectLocalResultArtifactIssue,
] {
  guard compiled.compilation is Effects(allowed) &&
    client_compiled_run_has_infer(compiled, receiver) &&
    physical_equal(receiver.occurrence.owner, compiled.owner) &&
    client_infer_occurrence_matches_plan(receiver.occurrence, receiver) &&
    client_infer_occurrence_matches_effect(
      receiver.occurrence,
      allowed.compilation.owner,
    ) &&
    captured_definition_cid ==
    Some(@publication.publication_contract_identity(run_definition)) &&
    check_client_compiled_run_definition(compiled, run_definition) is Ok(_) else {
    return Err(ForeignRun)
  }
  let occurrence = receiver.occurrence
  let program = @strategy.graph_program(compiled.owner.graph)
  guard unit >= 0 &&
    occurrence.stage > unit &&
    client_checked_literal_unit_without_external_inputs(program, unit) else {
    return Err(ForeignDefinition)
  }
  let reachable = FixedArray::make(occurrence.stage + 1, false)
  reachable[occurrence.stage] = true
  for consumer = occurrence.stage; consumer > unit; consumer = consumer - 1 {
    if !reachable[consumer] {
      continue
    }
    let count = @checked.unit_result_import_count(program, consumer).unwrap_or(
      0,
    )
    for index in 0..<count {
      guard client_unit_result_import_at(program, consumer, index)
        is Some((producer, result)) else {
        return Err(ForeignDefinition)
      }
      if producer == unit && names.contains(result) {
        reachable[unit] = true
      } else if producer > unit {
        reachable[producer] = true
      }
    }
  }
  if !reachable[unit] {
    return Err(ForeignDefinition)
  }
  let policy = match compiled.source_free_result_policy {
    Some(original) => CapturedPolicy(original)
    None => {
      guard prepared_client_effect_has_checked_sources(
          allowed.compilation.owner,
        ) &&
        prepared_client_effect_publication_data_policy_cid(
          allowed.compilation.owner,
        )
        is Some(cid) else {
        return Err(ForeignRun)
      }
      AdoptedPolicy(cid)
    }
  }
  guard @publication.result_retention_policy_construction_geometry(
      retention,
      policy.cid(),
      max_bytes,
      max_nodes,
      max_depth,
    )
    is Ok(None) else {
    return Err(Context(@publication.ForeignRetention))
  }
  Ok(policy)
}

///|
pub struct ClientEffectPreconsumerInputProvenance {
  priv owner : PreparedClientEffectComputation
  priv inputs : @strategy.CapturedEffectLocalUnitInputs
  priv captured : @strategy.CapturedEffectRunDAG
  priv unit : Int32
  result_ordinals : ArrayView[Int32]
  direct_inputs : ArrayView[@checked.SourceExecution]
  priv lookup_inputs : ArrayView[@checked.SourceExecution]
}

///|
pub(all) enum ClientEffectPreconsumerInput {
  OriginalResult(
    Int32,
    ClientEffectLocalResultArtifact,
    ClientEffectLocalManifest,
  )
  OriginalLookup(ClientKeyedLookupInput)
  OriginalDirect(ClientEffectSourceUnitInputs)
}

///|
/// Classify the actual inputs of the completed Result occurrences. A Result
/// may borrow a Source through its producer, but only declarations reached in
/// this Unit can contribute new Source evidence here.
pub fn client_effect_preconsumer_input_provenance(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
) -> Result[
  ClientEffectPreconsumerInputProvenance,
  ClientEffectLocalInvocationIssue,
] {
  let run = @strategy.captured_effect_run_dag(captured)
  let graph = @strategy.captured_dag_graph(run)
  let program = @strategy.graph_program(graph)
  guard @strategy.captured_effect_local_unit_inputs_match_run(inputs, captured) &&
    @strategy.captured_effect_local_unit_inputs_match_unit(
      inputs,
      owner.graph,
      unit,
    ) &&
    @checked.unit_pipeline(program, unit) is Some(pipeline) &&
    client_effect_source_unit_without_model(pipeline) else {
    return Err(ForeignCapturedInput)
  }
  let imports = Set([])
  let sources : Map[Int32, @checked.SourceExecutionSubject] = Map([])
  let result_count = @strategy.captured_effect_local_unit_result_count(inputs)
  for index in 0..<result_count {
    guard @strategy.captured_effect_local_unit_result_at(inputs, index)
      is Some(result) &&
      @strategy_view.checked_result_provenance(
        graph,
        @strategy.captured_effect_local_result_task(result),
        @strategy.captured_any_result_borrow_occurrence(
          @strategy.captured_effect_local_result_borrow(result),
        ),
      )
      is Ok(provenance) else {
      return Err(ForeignCapturedInput)
    }
    for ordinal in provenance.result_import_ordinals() {
      imports.insert(ordinal)
    }
    for input in 0..<@pipeline.input_count(pipeline) {
      if provenance.receives_input(unit, input) &&
        @checked.unit_input_completeness(program, unit, input)
        is Some({ binding: @checked.Source(check), .. }) {
        let subject = @checked.source_execution_subject(check)
        guard subject.stage == unit else { return Err(ForeignCapturedInput) }
        if sources.get(subject.input) is Some(original) &&
          !physical_equal(original, subject) {
          return Err(ForeignCapturedInput)
        }
        sources[subject.input] = subject
      }
    }
  }
  let import_order = imports.to_array()
  import_order.sort()
  let direct_inputs = []
  let lookup_inputs = []
  for index in 0..<@checked.source_execution_count(program) {
    let check = @checked.source_execution_at(program, index).unwrap()
    let subject = @checked.source_execution_subject(check)
    guard subject.stage == unit &&
      sources.get(subject.input) is Some(reached) &&
      physical_equal(reached, subject) else {
      continue
    }
    match @checked.source_execution_kind(check) {
      @checked.CarrierResponse if subject.request is @acquisition.Direct(_, _) =>
        direct_inputs.push(check)
      @checked.KeyedRequest(_) => lookup_inputs.push(check)
      _ => ()
    }
  }
  guard direct_inputs.length() + lookup_inputs.length() == sources.length() else {
    return Err(ForeignCapturedInput)
  }
  Ok({
    owner,
    inputs,
    captured,
    unit,
    result_ordinals: import_order[:],
    direct_inputs: direct_inputs[:],
    lookup_inputs: lookup_inputs[:],
  })
}

///|
/// Use the exact Direct ports reached by these pinned producer outputs.
pub fn client_effect_preconsumer_direct_slots(
  original : ClientEffectPreconsumerInputProvenance,
  occurrences : ClientDirectAcquisitionOccurrences,
) -> Result[Array[Int32], ClientEffectLocalInvocationIssue] {
  guard client_direct_acquisition_occurrences_match_effect_program(
      occurrences,
      original.owner,
    ) &&
    @strategy.captured_effect_local_unit_inputs_match_run(
      original.inputs,
      original.captured,
    ) else {
    return Err(ForeignCapturedInput)
  }
  let slots = Array(capacity=original.direct_inputs.length())
  for check in original.direct_inputs {
    guard occurrences.checks.search_by(candidate => {
        physical_equal(candidate, check)
      })
      is Some(slot) else {
      return Err(MissingCapturedInput)
    }
    slots.push(slot)
  }
  Ok(slots)
}

///|
/// An acquisition retained by another Model can lend this completed Unit
/// only when it was selected for the same checked Lookup occurrence.
pub fn client_effect_preconsumer_uses_lookup(
  original : ClientEffectPreconsumerInputProvenance,
  lookup : ClientKeyedLookupInput,
) -> Bool {
  let keyed = lookup.left.acquisition
  keyed.program is KeyedEffect(owner) &&
  physical_equal(owner, original.owner) &&
  original.lookup_inputs
  .iter()
  .any(source => physical_equal(source, keyed.check))
}

///|
fn checked_preconsumer_lookup_original(
  original : ClientEffectPreconsumerInputProvenance,
  lookup : ClientKeyedLookupInput,
  source : @checked.SourceExecution,
) -> (ClientKeyedNativeCompletion, ClientEffectImportedLookupCustody)? {
  let run = @strategy.captured_effect_run_dag(original.captured)
  let graph = @strategy.captured_dag_graph(run)
  let keyed = lookup.left.acquisition
  guard keyed.program is KeyedEffect(owner) &&
    physical_equal(owner, original.owner) &&
    physical_equal(keyed.check, source) &&
    client_keyed_acquisition_coordinates(keyed) is Some((unit, task, _)) &&
    unit == original.unit &&
    bound_client_keyed_source_port(keyed, graph) is Some((_, slot, _)) &&
    slot.consumer == task &&
    client_keyed_lookup_native_completion(lookup) is Some(completed) else {
    return None
  }
  let custody = ClientEffectImportedLookupCustody::PreconsumerLookup(
    original.captured,
    lookup,
    task,
    slot.input,
    completed,
  )
  if custody.current() {
    Some((completed, custody))
  } else {
    None
  }
}

///|
/// Issue a computed predecessor using the original Result edges and the
/// acquired Sources retained in the same captured Run.
fn issue_completed_effect_preconsumer_unit(
  original : ClientEffectPreconsumerInputProvenance,
  originals : Array[ClientEffectPreconsumerInput],
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
  fund : (String, @encode.EncodingConstructionGeometry) -> Bool,
) -> Result[ClientEffectImportedEvidence, ClientEffectImportedEvidenceIssue] {
  let {
    owner,
    inputs,
    captured,
    unit,
    result_ordinals,
    direct_inputs,
    lookup_inputs,
  } = original
  guard @strategy.captured_effect_local_unit_inputs_match_run(inputs, captured) &&
    originals.length() <= max_nodes else {
    return Err(Invocation(IncompleteResultImports))
  }
  // Snapshot the supplied originals before the first reservation callback.
  let originals = originals.copy()
  let lookup = match lookup_inputs {
    [] => None
    [source] => {
      let mut selected = None
      for input in originals {
        guard input is OriginalLookup(candidate) else { continue }
        if checked_preconsumer_lookup_original(original, candidate, source)
          is Some((completed, custody)) {
          guard selected is None else {
            return Err(Invocation(ForeignSourceObservation))
          }
          selected = Some((candidate, completed, custody))
        }
      }
      guard selected is Some(_) else {
        return Err(Invocation(MissingCapturedInput))
      }
      selected
    }
    _ => return Err(Invocation(MissingCapturedInput))
  }
  let keyed : ClientEffectImportedLookupEvidence? = match lookup {
    None => None
    Some((selected, completed, custody)) => {
      guard selected.publication_identity is Some(identity) &&
        selected.known.length() <= max_nodes &&
        client_keyed_observed_request_cids(selected)
        is Some(response_request_cids) else {
        return Err(Invocation(ForeignSourceObservation))
      }
      Some({
        source: completed.source,
        scope: identity.scope,
        relation: completed.relation,
        response_request_cids,
        custody,
      })
    }
  }
  let mut direct = None
  for input in originals {
    guard input is OriginalDirect(value) else { continue }
    guard direct is None &&
      !direct_inputs.is_empty() &&
      physical_equal(value.owner, owner) &&
      @strategy.captured_effect_local_unit_inputs_run_definition_cid(inputs) ==
      Some(value.run_definition_cid) else {
      return Err(Invocation(ForeignSourceObservation))
    }
    direct = Some(value)
  }
  let direct_evidence : Array[ClientEffectImportedDirectEvidence] = []
  for check in direct_inputs {
    guard direct is Some(value) &&
      value.source.occurrences.checks.search_by(candidate => {
        physical_equal(candidate, check)
      })
      is Some(slot) else {
      return Err(Invocation(MissingCapturedInput))
    }
    let custody = ClientEffectImportedDirectCustody::{
      original: value,
      captured,
      slot,
    }
    guard custody.current() else {
      return Err(Invocation(ForeignSourceObservation))
    }
    let part = match
      prepare_imported_client_effect_direct_source(
        custody, retention, max_bytes, max_nodes, max_depth, fund,
      ) {
      Ok(value) => value
      Err(Invocation(issue)) => return Err(Invocation(issue))
      Err(Relation(issue)) => return Err(Relation(issue))
      Err(_) => return Err(Invocation(ForeignSourceObservation))
    }
    direct_evidence.push(part)
  }
  let original_fund = (name, geometry) => {
    fund(name, geometry) &&
    @strategy.captured_effect_local_unit_inputs_match_run(inputs, captured) &&
    direct_evidence.all(value => value.custody.current()) &&
    keyed.map(value => value.custody.current()).unwrap_or(true)
  }
  let custody = AcquiredUnit(inputs)
  let evidence = Array(
    capacity=Int32::min(originals.length(), result_ordinals.length() + 1),
  )
  for input in originals {
    guard input is OriginalResult(ordinal, artifact, manifest) else { continue }
    guard result_ordinals.iter().any(expected => expected == ordinal) &&
      artifact.custody is AcquiredUnit(producer) &&
      @strategy.capture_effect_local_unit_result_import(
        inputs, producer, ordinal, max_work,
      )
      is Ok(captured) &&
      @strategy.captured_effect_result_import_consumer(captured) == unit else {
      return Err(Invocation(ForeignResultImport))
    }
    match
      issue_original_effect_result_import_observation(
        owner,
        custody,
        captured,
        manifest,
        artifact,
        max_bytes,
        max_nodes,
        max_depth,
        Some(original_fund),
      ) {
      Ok(value) => evidence.push(ResultImportEvidence(value))
      Err(Encoding) => return Err(Invocation(Encoding))
      Err(_) => return Err(Invocation(ForeignResultImport))
    }
  }
  for completed in direct_evidence {
    evidence.push(DirectSourceEvidence(completed))
  }
  if keyed is Some(completed) {
    evidence.push(KeyedLookupEvidence(completed))
  }
  issue_original_effect_imported_evidence(
    PreconsumerUnit(original),
    evidence,
    max_bytes,
    max_nodes,
    max_depth,
    Some(original_fund),
  )
}

///|
/// Issue the complete private Result inventory of the original computed Unit.
/// Sibling Results share one Invocation. Only checked imports can borrow them.
pub fn issue_preconsumer_computed_effect_results(
  compiled : ClientCompiledRun,
  receiver : ClientInferPlanGraph,
  run_definition : @publication.PublicationContract,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  results : Array[
    (
      @strategy.CapturedEffectLocalResultExport,
      @execution.CompletedRelationExportReceipt,
    ),
  ],
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund : (Array[(String, @encode.EncodingConstructionGeometry)]) -> Bool,
  imported~ : ClientEffectImportedEvidence?,
) -> Result[
  (
    ClientEffectLocalInvocation,
    Array[ClientEffectLocalResultArtifact],
    @publication.PublicationContract,
  ),
  ClientEffectLocalResultArtifactIssue,
] {
  guard compiled.compilation is Effects(allowed) else { return Err(ForeignRun) }
  let owner = allowed.compilation.owner
  guard results.length() ==
    @strategy.captured_effect_local_unit_result_count(inputs) &&
    results.get(0) is Some((first, _)) else {
    return Err(ForeignDefinition)
  }
  let results = results.copy()
  let first = @strategy.captured_effect_local_result_export_result(first)
  let unit = @strategy.captured_effect_local_result_stage(first)
  let names = Array(capacity=results.length())
  for index, (exported, receipt) in results {
    let result = @strategy.captured_effect_local_result_export_result(exported)
    guard @strategy.captured_effect_local_unit_result_at(inputs, index)
      is Some(expected) &&
      physical_equal(result, expected) &&
      @strategy.captured_effect_local_unit_result_export_matches_receipt(
        inputs, exported, receipt,
      ) &&
      @strategy.captured_effect_local_result_export_origin(
        exported,
        owner.graph,
        unit,
        match imported {
          Some(value) =>
            value.direct_sources
            .iter()
            .filter_map(part => {
              let custody = part.custody
              custody.original.source.receipts
              .get(custody.slot)
              .bind(ClientInferSourceReceipt::effect_query_result_identity)
            })
          None => Iter::empty()
        },
      )
      is Some(_) else {
      return Err(ForeignExport)
    }
    let borrow = @strategy.captured_effect_local_result_borrow(result)
    names.push(
      @execution.managed_result_occurrence_name(
        @strategy.captured_any_result_borrow_occurrence(borrow),
      ),
    )
  }
  let captured_definition_cid = @strategy.captured_effect_local_unit_inputs_run_definition_cid(
    inputs,
  )
  let custody = AcquiredUnit(inputs)
  let (policy, retention_geometry) = match imported {
    None => {
      guard @strategy.captured_effect_local_unit_inputs_match_unit(
        inputs,
        owner.graph,
        unit,
      ) else {
        return Err(ForeignDefinition)
      }
      match
        checked_preconsumer_source_free_effect_result_policy(
          compiled, receiver, run_definition, captured_definition_cid, unit, names,
          retention, max_bytes, max_nodes, max_depth,
        ) {
        Ok(policy) => (policy.cid(), None)
        Err(issue) => return Err(issue)
      }
    }
    Some(original) => {
      guard captured_definition_cid ==
        Some(@publication.publication_contract_identity(run_definition)) &&
        check_client_compiled_run_definition(compiled, run_definition) is Ok(_) &&
        client_infer_occurrence_matches_plan(receiver.occurrence, receiver) &&
        client_infer_occurrence_matches_effect(receiver.occurrence, owner) &&
        unit < receiver.occurrence.stage &&
        original.invocation.unit == unit &&
        client_effect_imported_evidence_current(original, owner, custody) else {
        return Err(ForeignRun)
      }
      let declared = match compiled.source_free_result_policy {
        Some(policy) =>
          Some(@publication.captured_effect_dependency_body_cid(policy))
        None => prepared_client_effect_publication_data_policy_cid(owner)
      }
      guard declared is Some(policy) else {
        return Err(Context(@publication.ForeignRetention))
      }
      let geometry = match
        @publication.result_retention_policy_construction_geometry(
          retention, policy, max_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(_) => return Err(Context(@publication.ForeignRetention))
      }
      (policy, geometry)
    }
  }
  let current = () => {
    @strategy.captured_effect_local_unit_inputs_run_definition_cid(inputs) ==
    captured_definition_cid &&
    imported
    .map(value => client_effect_imported_evidence_current(value, owner, custody))
    .unwrap_or(true)
  }
  let retained = exported => {
    @strategy.captured_effect_local_unit_result_export_retained(
      inputs, exported,
    )
  }
  if !current() || !results.all(result => retained(result.0)) {
    return Err(ForeignExport)
  }
  // An imported predecessor keeps its original retention custody and times.
  // Its Result binds the checked policy before any Artifact refers to it.
  let retention = match retention_geometry {
    None => retention
    Some(geometry) => {
      if !fund([("result_retention_policy", geometry)]) ||
        !current() ||
        !results.all(result => retained(result.0)) {
        return Err(ForeignExport)
      }
      match
        @publication.issue_result_retention_for_data_policy(
          retention, policy, max_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(_) => return Err(Context(@publication.ForeignRetention))
      }
    }
  }
  let fund_body = (kind, geometry) => fund([(kind, geometry)]) && current()
  let (invocation, scope, relations) = match imported {
    Some(value) => (value.invocation, value.scope, value.relations)
    None => {
      guard issue_source_free_effect_unit_invocation(
          owner,
          unit,
          custody,
          max_bytes,
          max_nodes,
          max_depth,
          before_body=Some(fund_body),
        )
        is Ok(invocation) &&
        @publication.issue_empty_acquisition_scope(
          max_bytes,
          max_nodes,
          max_depth,
          before_body=Some(fund_body),
        )
        is Ok(scope) else {
        return Err(ForeignInvocation)
      }
      (invocation, scope, [])
    }
  }
  let artifacts = Array(capacity=results.length())
  for index, (exported, receipt) in results {
    let name = names[index]
    let result = @strategy.captured_effect_local_result_export_result(exported)
    let borrow = @strategy.captured_effect_local_result_borrow(result)
    let geometry = match
      measure_client_effect_unit_result_artifact(
        owner,
        invocation,
        relations,
        scope,
        retention,
        policy,
        name,
        receipt,
        allowed.admission,
        max_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !fund(geometry) || !current() || !retained(exported) {
      return Err(ForeignExport)
    }
    let definition = match
      issue_client_effect_local_result_definition(
        owner, unit, name, max_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(_) => return Err(ForeignDefinition)
    }
    let artifact = match
      build_client_effect_local_result_artifact(
        AcquiredUnit(inputs),
        ResultSource(borrow, definition),
        invocation,
        receipt,
        None,
        retention,
        @publication.publication_contract_identity(scope),
        policy,
        @publication.run_publication_execution_context(allowed.admission),
        relations.map(@publication.publication_contract_identity),
        max_bytes,
        max_nodes,
        max_depth,
        scope=Some(scope),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    artifacts.push(artifact)
  }
  if !current() || !results.all(result => retained(result.0)) {
    return Err(ForeignExport)
  }
  Ok((invocation, artifacts, scope))
}
