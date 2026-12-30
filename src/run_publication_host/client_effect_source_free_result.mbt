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
fn source_free_effect_result_scope_for_run(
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
/// Select the original completed predecessor before the consumer's Artifact
/// is published. The producer's opaque Artifact lends its existing pin.
pub fn issue_client_effect_preconsumer_imports(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  unit : Int32,
  originals : Array[
    (ClientEffectLocalResultArtifact, ClientEffectLocalManifest),
  ],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
  fund : (String, @encode.EncodingConstructionGeometry) -> Bool,
) -> Result[ClientEffectImportedEvidence, ClientEffectImportedEvidenceIssue] {
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard @checked.unit_pipeline(program, unit) is Some(pipeline) &&
    client_effect_source_unit_without_model(pipeline) &&
    @pipeline.input_count(pipeline) == originals.length() &&
    originals.length() <= max_nodes else {
    return Err(Invocation(IncompleteResultImports))
  }
  let custody = AcquiredUnit(inputs)
  let observations = Array(capacity=originals.length())
  for index, (artifact, manifest) in originals {
    guard artifact.custody is AcquiredUnit(producer) &&
      @strategy.capture_effect_local_unit_result_import(
        inputs, producer, index, max_work,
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
        Some(fund),
      ) {
      Ok(value) => observations.push(value)
      Err(Encoding) => return Err(Invocation(Encoding))
      Err(_) => return Err(Invocation(ForeignResultImport))
    }
  }
  issue_original_effect_imported_evidence(
    owner,
    custody,
    unit,
    observations,
    max_bytes,
    max_nodes,
    max_depth,
    Some(fund),
    None,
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
      @strategy.captured_effect_local_result_export_matches_computed_unit(
        exported,
        owner.graph,
        unit,
      ) else {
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
