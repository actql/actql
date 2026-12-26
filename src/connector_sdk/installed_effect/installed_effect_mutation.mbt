///|
pub(all) struct InstalledEffectApprovedRow {
  // A Delete has no intended value and uses an empty wire.
  value_wire : String
  selector_wire : String
  dispatch_key_cid : String
  target_recovery_wire : String?
  saved_request_wire : String?
}

///|
pub(all) struct InstalledEffectBoundRow {
  logical_cid : String
  request_cid : String
  body : String
}

///|
/// The physical form of one checked installed mutation. The Host issues the
/// request and commits the projected outcome under its original claim.
pub(all) struct InstalledEffectMutationDelivery {
  original : InstalledEffectBoundRow
  recovery_wire : String
  request : @http.Request
  project : (String, @http.Response) -> Json?
}

///|
#derive(Eq)
pub(all) struct InstalledEffectMappingSelection {
  resource : String
  mapping_ref : String
  mapping_cid : String
}

///|
/// The Site and checked contract are selected once for the entire member.
#derive(Eq)
pub(all) struct InstalledEffectMutationBinding {
  connector_id : String
  origin : String
  selection : InstalledEffectMappingSelection
}

///|
pub(all) enum InstalledEffectTargetObservation {
  Verified
  // The original metadata was refreshed and explicitly denies this write.
  // Missing or invalid evidence is still represented by None.
  WriteDenied
  // Before value, version guard and optional original observation wire.
  Before(String, String, String?)
  Absent(String?)
}

///|
/// Optional response-dependent work after the fixed receiver and preflight.
/// The declaration's maximum remains the ceiling for this exact read.
pub(all) struct InstalledEffectReadInput {
  maximum : @execution.ExecutionCapacity
  measure : (Bytes) -> @execution.ExecutionCapacity?
}

///|
/// A missing target is evidence only for a declared point read. A lookup
/// with an empty successful result remains a regular Target read.
#derive(Eq)
pub(all) enum InstalledEffectMutationReadRole {
  Metadata
  Target
  TargetOrNotFound
}

///|
pub(all) struct InstalledEffectMutationRead {
  resource : String
  role : InstalledEffectMutationReadRole
  input : InstalledEffectReadInput?
  request : @http.Request
  capacity : @execution.ExecutionCapacity
  project : (@http.Receipt) -> InstalledEffectTargetObservation?
}

///|
/// The Host lends these bounds for the selected operation. The codec still
/// declares its own write and read shapes and receives no storage handle.
pub(all) struct InstalledEffectMutationDeliveryLimits {
  binding_units : Int32
  max_saved_response_bytes : Int32
}

///|
pub(all) struct InstalledEffectMutationWriteRecipe {
  operation : String
  verb : @http.Method
  max_request_bytes : Int32
  max_response_bytes : Int32
  response : @execution.ExecutionCapacity
}

///|
pub(all) struct InstalledEffectMutationRecipe {
  operation : String
  max_rows : Int32
  max_recovery_bytes : Int32
  row_input : @source.ParseLimits
  request : @execution.ExecutionCapacity
  finalization : @execution.ExecutionCapacity
  target : @execution.ExecutionCapacity
  writes : FixedArray[InstalledEffectMutationWriteRecipe]
}

///|
pub(all) struct InstalledEffectMutationReadRecipe {
  resource : String
  operation : String
  max_request_bytes : Int32
  max_response_bytes : Int32
  role : InstalledEffectMutationReadRole
  input : InstalledEffectReadInput?
  capacity : @execution.ExecutionCapacity
}

///|
/// Provider facts in the existing recovery domains. The Host combines them
/// with its original Site, checked Environment and ordered requests.
pub(all) struct InstalledEffectMutationRecovery {
  site_binding_version : String
  generation_version : String
  envelope_version : String
  kind : String
  binding_fields : Map[String, Json]
  writes : Array[Json]
}

///|
pub(all) struct InstalledEffectMutationCandidate {
  logical_cid : String
  footprint : Json
  checks : FixedArray[InstalledEffectMutationRead]
}

///|
/// The registered operation can narrow the Account's commit route. Only
/// the Host evaluates the current Account and issues a signed Checkpoint.
pub(all) enum InstalledEffectCommitPolicy {
  AccountDecision
  SignedReview
}

///|
pub(all) struct InstalledEffectMutationCodec {
  commit_policy : InstalledEffectCommitPolicy
  revision : String
  site_scope : String
  binding : InstalledEffectMutationBinding
  describe : FixedArray[InstalledEffectMutationRead]
  target_read_recipes : FixedArray[InstalledEffectMutationReadRecipe]
  recovery : InstalledEffectMutationRecovery
  candidate : (String, String, (Int64, Int64) -> Bool) -> Result[
    InstalledEffectMutationCandidate,
    InstalledHttpEffectDeclarationIssue,
  ]
  prepare : (InstalledEffectApprovedRow, (Int64, Int64) -> Bool) -> Result[
    InstalledEffectMutationDelivery,
    InstalledHttpEffectDeclarationIssue,
  ]
  recipe : InstalledEffectMutationRecipe
}

///|
pub fn InstalledEffectMutationRead::recipe(
  self : Self,
) -> InstalledEffectMutationReadRecipe {
  {
    resource: self.resource,
    operation: self.request.operation,
    max_request_bytes: self.request.max_request_bytes,
    max_response_bytes: self.request.max_response_bytes,
    role: self.role,
    input: self.input,
    capacity: self.capacity,
  }
}

///|
/// Select the parser inventory for the already owned response. No request
/// or authority is constructed here, and the caller must still fund the quote.
pub fn InstalledEffectMutationRead::input_capacity(
  self : Self,
  body : Bytes,
) -> Result[@execution.ExecutionCapacity?, InstalledHttpEffectDeclarationIssue] {
  guard body.length() <= self.request.max_response_bytes else {
    return Err(ConfigurationCapacity)
  }
  guard self.input is Some(input) else { return Ok(None) }
  guard (input.measure)(body) is Some(capacity) &&
    capacity.retained_bytes <= input.maximum.retained_bytes &&
    capacity.execution_bytes <= input.maximum.execution_bytes else {
    return Err(ConfigurationCapacity)
  }
  Ok(Some(capacity))
}

///|
fn same_mutation_read_input(
  left : InstalledEffectReadInput?,
  right : InstalledEffectReadInput?,
) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => physical_equal(a, b)
    _ => false
  }
}

///|
/// Admit the actual reads under the predeclared, ordered capacity recipe.
pub fn InstalledEffectMutationCodec::prepare_candidate(
  self : Self,
  value : String,
  selector : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  InstalledEffectMutationCandidate,
  InstalledHttpEffectDeclarationIssue,
] {
  (self.candidate)(value, selector, fund).bind(candidate => {
    guard candidate.checks.length() == self.target_read_recipes.length() else {
      return Err(InvalidConfiguration)
    }
    for index, check in candidate.checks {
      let recipe = self.target_read_recipes[index]
      guard !recipe.resource.is_empty() &&
        check.resource == recipe.resource &&
        check.role == recipe.role &&
        (
          check.role != TargetOrNotFound ||
          (check.request.verb is Get && check.request.body.is_empty())
        ) &&
        same_mutation_read_input(check.input, recipe.input) &&
        check.request.operation == recipe.operation &&
        check.request.max_request_bytes == recipe.max_request_bytes &&
        check.request.max_response_bytes == recipe.max_response_bytes &&
        check.capacity.retained_bytes <= recipe.capacity.retained_bytes &&
        check.capacity.execution_bytes <= recipe.capacity.execution_bytes else {
        return Err(InvalidConfiguration)
      }
    }
    Ok(candidate)
  })
}

///|
/// Finalize under one of the original physical declarations. An Upsert can
/// select a different write operation for an absent target on the same row.
pub fn InstalledEffectMutationCodec::prepare_delivery(
  self : Self,
  binding : InstalledEffectMutationBinding,
  row : InstalledEffectApprovedRow,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  InstalledEffectMutationDelivery,
  InstalledHttpEffectDeclarationIssue,
] {
  guard self.binding == binding &&
    @publication.valid_contract_cid(row.dispatch_key_cid) else {
    return Err(InvalidConfiguration)
  }
  (self.prepare)(row, fund).bind(delivery => {
    let request = delivery.request
    guard row.saved_request_wire.map_or(true, wire => {
        wire == delivery.recovery_wire
      }) &&
      self.recipe.writes
      .iter()
      .any(write => {
        write.operation == request.operation &&
        write.verb.name() == request.verb.name() &&
        write.max_request_bytes == request.max_request_bytes &&
        write.max_response_bytes == request.max_response_bytes &&
        request.body.length() <= write.max_request_bytes
      }) else {
      return Err(InvalidConfiguration)
    }
    Ok(delivery)
  })
}
