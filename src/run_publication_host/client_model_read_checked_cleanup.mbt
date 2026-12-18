///|
/// The original installed Run acknowledges its read child's physical cleanup.
/// Authenticate the retained original binding even after its consumer stopped;
/// availability is not cleanup authority. Whole-Run census cleanup remains a
/// separate existing operation, and failed cleanup retains the same read.
pub fn settle_client_model_read_checked(
  value : ClientModelReadPreparation,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
  physical_cleanup_complete : Bool,
) -> Result[Unit, ClientModelReadPreparationIssue] {
  if !client_model_read_origin_matches(value, compiled, definition, plan) {
    return Err(ForeignRun)
  }
  settle_client_model_read(value, physical_cleanup_complete)
}

///|
// Stop the original read even if no Model execution could be constructed.
// This binds the retained scope to its own read without returning capacity
// or manufacturing a physical-cleanup acknowledgement.
pub fn stop_client_model_read_checked(
  scope : ClientModelReadScope,
  value : ClientModelReadPreparation,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : ClientInferPlanGraph,
) -> Result[Unit, ClientModelReadPreparationIssue] {
  if !physical_equal(scope.origin, value.origin) ||
    !client_model_read_origin_matches(value, compiled, definition, plan) {
    return Err(ForeignRun)
  }
  stop_client_model_read(value)
}

///|
/// Retire a completed Model Work's original reads and scopes. Keep each read
/// with its owner until settlement succeeds, so a later close can continue
/// from the same census after a failed return.
pub fn finish_client_model_work_reads(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  plans : Array[ClientInferPlanGraph],
  scopes : Array[ClientModelReadScope],
  reads : Array[ClientModelReadPreparation?],
  physical_cleanup_complete : Bool,
) -> Result[Bool, ClientModelReadPreparationIssue] {
  guard plans.length() == scopes.length() && plans.length() == reads.length() else {
    return Err(ForeignRun)
  }
  if scopes.get(0) is Some(first) {
    match first.group {
      Some(group) => {
        guard scopes.length() == group.scopes.length() else {
          return Err(ForeignRun)
        }
        for index, scope in scopes {
          if !physical_equal(scope, group.scopes[index]) {
            return Err(ForeignRun)
          }
        }
      }
      None => if scopes.length() != 1 { return Err(ForeignRun) }
    }
  }
  for index, scope in scopes {
    let plan = plans[index]
    if reads[index] is Some(read) {
      match
        stop_client_model_read_checked(scope, read, compiled, definition, plan).bind(_ => {
            settle_client_model_read_checked(
              read, compiled, definition, plan, physical_cleanup_complete,
            )
          },
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => reads[index] = None
      }
    }
    match
      finish_client_model_read_scope(
        scope, compiled, definition, plan, physical_cleanup_complete,
      ) {
      Err(issue) => return Err(issue)
      Ok(true) => return Ok(true)
      Ok(false) => ()
    }
  }
  Ok(false)
}
