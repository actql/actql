///|
struct OriginalModelPreparation {
  consumer : @publication_host.ClientModelReadConsumer
  retained_bytes : Int64
  execution_bytes : Int64
  mut startup : @model.OriginalModelStartup?
}

///|
/// Check the complete already funded read envelope, not aggregate free bytes.
/// Bootstrap funds this authentication itself. This issues no send permission
/// and supplies no physical profile coefficients.
pub fn original_model_preparation_available(
  read : @publication_host.ClientModelReadPreparation,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
) -> Bool {
  read_retained_bytes > 0L &&
  read_execution_bytes >= 0L &&
  @publication_host.client_model_read_preparation_available(
    read,
    compiled,
    definition,
    plan,
    read_execution_bytes,
    retained_bytes=read_retained_bytes,
  )
}

///|
// Shared only by checked input branches in this existing Owner. Serialization
// suppliers validate their nominal producer/generation before calling; no input
// allocation or caller callback belongs in this authentication/enter seam.
fn enter_original_model_preparation(
  occurrence : @publication_host.ClientInferOccurrence,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
) -> Result[Unit, Issue] {
  if read_retained_bytes <= 0L ||
    read_execution_bytes < 0L ||
    model_retained_bytes <= 0L ||
    model_execution_bytes < 0L {
    return Err(Model(@model.InvalidLimits))
  }
  if !@publication_host.client_infer_occurrence_matches_compiled_run(
      occurrence, compiled,
    ) ||
    !@publication_host.client_infer_occurrence_matches_plan(occurrence, plan) {
    return Err(OriginalCapacity(@publication_host.ForeignInput))
  }
  // The same one-shot ticket enters before the first input/Execution allocation.
  // A refused child start keeps original cleanup custody; there is no re-claim.
  @publication_host.enter_client_model_read_consumer(
    consumer, compiled, definition, plan, read_retained_bytes, read_execution_bytes,
  ).map_err(issue => OriginalCapacity(@publication_host.Read(issue)))
}

///|
// Nonfallible retention after that same checked branch starts its input child.
// The Model startup seal still comes from actual Identity/current rows later.
fn retain_original_model_preparation(
  active : Execution,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  consumer : @publication_host.ClientModelReadConsumer,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
) -> Unit {
  active.run_binding = Some({ compiled, definition, })
  active.original_preparation = Some({
    consumer,
    retained_bytes: model_retained_bytes,
    execution_bytes: model_execution_bytes,
    startup: None,
  })
}
