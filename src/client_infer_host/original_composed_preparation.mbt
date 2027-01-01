///|
fn original_composed_source_matches(
  occurrence : @publication_host.ClientInferOccurrence,
  sources : @publication_host.ClientInferComposedSources?,
) -> Bool {
  match sources {
    Some(original) =>
      @publication_host.client_infer_composed_sources_matches(
        original, occurrence,
      )
    None =>
      !@publication_host.client_infer_occurrence_has_checked_sources(occurrence)
  }
}

///|
/// Enter the original read consumer before the existing composed input owner
/// allocates or advances. The Local driver retains its actual producer ports;
/// no serialization generation, replacement rows or second Ledger is invented.
pub fn start_original_composed(
  occurrence : @publication_host.ClientInferOccurrence,
  plan : @publication_host.ClientInferPlanGraph,
  prefix : @relation.GeneratedSequence,
  inputs : Array[@local.ManagedProviderInput],
  provider : @model.ModelProvider,
  limits : Limits,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  sources~ : @publication_host.ClientInferComposedSources? = None,
  input_body_read~ : @publication_host.ClientModelReadPreparation? = None,
  prior_input_work~ : Int64 = 0L,
) -> Result[Execution, Issue] {
  if !original_composed_source_matches(occurrence, sources) {
    return Err(OriginalCapacity(@publication_host.ForeignInput))
  }
  match
    enter_original_model_preparation(
      occurrence, compiled, definition, plan, consumer, read_retained_bytes, read_execution_bytes,
      model_retained_bytes, model_execution_bytes,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let identity_body = match
    prepare_original_infer_identity_body(
      input_body_read, consumer, compiled, definition, plan, read_retained_bytes,
      read_execution_bytes,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // Any input refusal leaves this already-entered consumer with its existing
  // read/Scope cleanup owner. Never claim again or fall back to unowned start.
  start_composed(
    occurrence,
    plan,
    prefix,
    inputs,
    provider,
    limits,
    sources~,
    prior_input_work~,
  ).map(active => {
    retain_original_model_preparation(
      active,
      compiled,
      definition,
      consumer,
      model_retained_bytes,
      model_execution_bytes,
      shared_mock=true,
    )
    active.identity_body = identity_body

    active
  })
}

///|
/// Restore authenticated input on the same already funded read consumer.
/// The saved call scope remains its original Run binding; it is not a new
/// dispatch grant, a replacement Ledger or permission to resend a call.
pub fn start_original_restored_composed(
  occurrence : @publication_host.ClientInferOccurrence,
  plan : @publication_host.ClientInferPlanGraph,
  prefix : @relation.GeneratedSequence,
  provider : @model.ModelProvider,
  binding : String,
  descriptor_wire : String,
  rows : Array[String],
  custody_available : () -> Bool,
  saved_scope : @publication_host.ClientInferSavedCallScope,
  limits : Limits,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  reference_issuer? : @admitted.ReferenceIssuer,
  input_body_read~ : @publication_host.ClientModelReadPreparation? = None,
) -> Result[Execution, Issue] {
  start_original_restored_composed_rows(
    occurrence,
    plan,
    prefix,
    [],
    provider,
    binding,
    descriptor_wire,
    rows,
    custody_available,
    saved_scope,
    limits,
    compiled,
    definition,
    consumer,
    read_retained_bytes,
    read_execution_bytes,
    model_retained_bytes,
    model_execution_bytes,
    reference_issuer?,
    input_body_read~,
  )
}

///|
pub fn[R : @input.ClientInferRetainedRows] start_original_restored_composed_rows(
  occurrence : @publication_host.ClientInferOccurrence,
  plan : @publication_host.ClientInferPlanGraph,
  prefix : @relation.GeneratedSequence,
  task_inputs : Array[@local.ManagedProviderInput],
  provider : @model.ModelProvider,
  binding : String,
  descriptor_wire : String,
  rows : R,
  custody_available : () -> Bool,
  saved_scope : @publication_host.ClientInferSavedCallScope,
  limits : Limits,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  reference_issuer? : @admitted.ReferenceIssuer,
  sources~ : @publication_host.ClientInferComposedSources? = None,
  input_body_read~ : @publication_host.ClientModelReadPreparation? = None,
) -> Result[Execution, Issue] {
  if !@publication_host.client_infer_saved_call_scope_matches_run(
      saved_scope, compiled, definition,
    ) ||
    !@publication_host.client_infer_saved_call_scope_matches_occurrence(
      saved_scope, occurrence, plan,
    ) {
    return Err(CallScope(ForeignInput))
  }
  match
    enter_original_model_preparation(
      occurrence, compiled, definition, plan, consumer, read_retained_bytes, read_execution_bytes,
      model_retained_bytes, model_execution_bytes,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let identity_body = match
    prepare_original_infer_identity_body(
      input_body_read, consumer, compiled, definition, plan, read_retained_bytes,
      read_execution_bytes,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // The existing retained-input owner checks binding, descriptor, rows and
  // current custody. Failure keeps the same entered consumer for cleanup.
  let original_read = identity_body.map(body => {
    (
      input_body_read.unwrap(),
      consumer,
      compiled,
      definition,
      plan,
      Ref((body.retained, body.execution)),
    )
  })
  let started = if @publication_host.client_infer_occurrence_has_result_operand(
      occurrence,
    ) {
    // The saved scope still verifies the receipt obtained from this exact
    // checked receiving view, including the original Artifact and Manifest.
    // The authenticated fixed input supplies no replacement publisher.
    start_composed(
      occurrence,
      plan,
      prefix,
      task_inputs,
      provider,
      limits,
      sources~,
    ).map(active => {
      active.durable_calls = true
      active.saved_call_scope = Some(saved_scope)
      active
    })
  } else {
    start_restored_composed_input_rows(
      occurrence,
      plan,
      prefix,
      provider,
      binding,
      binding,
      descriptor_wire,
      rows,
      custody_available,
      limits,
      saved_scope=Some(saved_scope),
      sources~,
      reference_issuer?,
      original_read~,
    )
  }
  // A failed constructor still leaves its actual Resource growth retained.
  if identity_body is Some(body) && original_read is Some((_, _, _, _, _, held)) {
    body.retained = held.val.0
    body.execution = held.val.1
  }
  started.map(active => {
    retain_original_model_preparation(
      active,
      compiled,
      definition,
      consumer,
      model_retained_bytes,
      model_execution_bytes,
      shared_mock=true,
    )
    active.identity_body = identity_body

    active
  })
}

///|
/// Reopen an authenticated fixed input on the existing Model Read scope.
/// This constructor supplies no permission to enter a Model call.
pub fn start_original_retained_composed(
  plan : @publication_host.ClientInferPlanGraph,
  sequence : @relation.GeneratedSequence,
  inputs : Array[@local.ManagedProviderInput],
  provider : @model.ModelProvider,
  input : @publication_host.ClientModelResumeInputOriginal,
  authority_scope_cid : String,
  custody_available : () -> Bool,
  limits : Limits,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  reference_issuer? : @admitted.ReferenceIssuer,
  sources~ : @publication_host.ClientInferComposedSources? = None,
  input_body_read~ : @publication_host.ClientModelReadPreparation? = None,
) -> Result[Execution, Issue] {
  guard input.receipt.run_definition_cid ==
    @publication.publication_contract_identity(definition) else {
    return Err(CallScope(ForeignInput))
  }
  let occurrence = plan.occurrence
  @publication_host.read_client_infer_saved_call_scope(
    compiled,
    definition,
    occurrence,
    plan,
    input.call_scope_snapshot_wire,
    authority_scope_cid,
    custody_available,
  )
  .map_err(issue => CallScope(issue))
  .bind(saved_scope => {
    start_original_restored_composed_rows(
      occurrence,
      plan,
      sequence,
      inputs,
      provider,
      input.input_binding,
      input.descriptor_wire,
      input.rows,
      custody_available,
      saved_scope,
      limits,
      compiled,
      definition,
      consumer,
      read_retained_bytes,
      read_execution_bytes,
      model_retained_bytes,
      model_execution_bytes,
      reference_issuer?,
      sources~,
      input_body_read~,
    )
  })
}

///|
/// Observe the same opened Model on its original composed Run. The
/// constructor already validated the complete Source tuple before claiming
/// the Read. This immutable comparison is safe inside the Journal cut.
pub fn original_composed_model_journal_matches(
  active : Execution,
  plan : @publication_host.ClientInferPlanGraph,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Bool {
  !active.reclaimed &&
  active.original_preparation is Some({ read: Claimed(_), .. }) &&
  active.run_binding is Some(binding) &&
  physical_equal(binding.compiled, compiled) &&
  physical_equal(binding.definition, definition) &&
  active.plan is Some(original_plan) &&
  physical_equal(original_plan, plan) &&
  active.composed_sources is Some(sources) &&
  @publication_host.client_infer_composed_unkeyed_sources_original(
    sources,
    active.occurrence,
  )
}
