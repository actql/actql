///|
/// Immutable completed inputs and their exactly bound consumer. This is an
/// internal realization request, not an alternative canonical Program or Plan.
struct FixedComputeRequest {
  owner : @lower.BoundPrepared
  inputs : Array[@execution.FixedRelationRead]
  origins : ArrayView[@execution.TaskInputOrigin]
  capacity : FixedComputeCapacity
}

///|
/// Host-selected consumer contract, common to every realization of this owned
/// request. A common fragment is not an implementation-local fallback budget.
pub(all) struct FixedComputeCapacity {
  contract_cid : String
  max_rows : Int32
  max_value_bytes : Int32
  common_fragment : @lower.SequenceRequirements?
}

///|
pub(all) enum ModelInputEgressRefusal {
  UnknownDataClassification
  DataPolicyDenied
}

///|
pub(all) enum FixedComputeIssue {
  UnsupportedInputShape
  InputUnavailable
  ForeignPreparation
  ForeignRequest(Int32)
  ForeignCapability(Int32)
  CapabilityClosed
  ComputeUnsupported
  NotSelected
  InvalidLimits
  CapacityContract
  CommonInputRows
  ModelItemLimit
  ModelAdditionalRequestRefused
  ComputeAuthorizationDenied
  ModelInputEgressRejected(ModelInputEgressRefusal)
  CommonFragmentUnsupported
  LogicalIdentityUnsupported
  PlanningLimit
  NegativeQuantity
  Cost(@cost.CostIssue)
  Execution(@execution.SequenceRunIssue)
  GraphPropertyConflict
  Guard(@execution.FixedInputGuardIssue)
  ControlWorkLimit
  GraphEndpointConflict
  GraphDeltaRejected(GraphDeltaRejection)
  GraphWorkLimit
  GraphWorkspaceLimit
  GraphOutputLimit
  GraphNumericPropertyInput
  GraphSubgraphSelectionRejected
  GraphDuplicateNodeKey
  GraphDuplicateEdgeKey
  SerializationRowLimit
  SerializationByteLimit
  ModelRetentionLimit
  ModelExecutionLimit
}

///|
pub fn FixedComputeIssue::is_data_rejection(self : Self) -> Bool {
  match self {
    Execution(issue) => issue.is_data_rejection()
    GraphPropertyConflict
    | GraphEndpointConflict
    | GraphDeltaRejected(_)
    | GraphNumericPropertyInput
    | GraphOutputLimit
    | GraphSubgraphSelectionRejected
    | GraphDuplicateNodeKey
    | GraphDuplicateEdgeKey => true
    _ => false
  }
}

///|
pub(all) enum GraphDeltaRejection {
  Malformed
  WrongBase
  BeforeMismatch
  WrongTarget
}

///|
/// Admit the ordered ports already selected by the checked Task. The authored
/// origin and its receiving slot can differ anywhere in the checked interval.
pub fn prepare_bound_fixed_compute_request(
  owner : @lower.BoundPrepared,
  origins : ArrayView[@execution.TaskInputOrigin],
  inputs : Array[@execution.FixedRelationRead],
  capacity : FixedComputeCapacity,
) -> Result[FixedComputeRequest, FixedComputeIssue] {
  match validate_managed_fixed_capacity(capacity) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if inputs.length() != origins.length() {
    return Err(UnsupportedInputShape)
  }
  if capacity.common_fragment is Some(sequence) &&
    !physical_equal(@lower.sequence_requirements_owner(sequence), owner) {
    return Err(ForeignPreparation)
  }
  for slot, input in inputs {
    if !physical_equal(@execution.fixed_relation_read_receiver(input), owner) {
      return Err(ForeignPreparation)
    }
    if !@execution.fixed_relation_read_available(input) {
      return Err(InputUnavailable)
    }
    if !@execution.fixed_relation_read_has_task_input(
        input,
        owner,
        origins[slot],
      ) {
      return Err(UnsupportedInputShape)
    }
    if @execution.fixed_relation_read_row_count(input) > capacity.max_rows {
      return Err(CommonInputRows)
    }
  }
  Ok({ owner, inputs: inputs.copy(), origins: origins.to_owned()[:], capacity, })
}

///|
pub fn fixed_compute_request_capacity(
  request : FixedComputeRequest,
) -> FixedComputeCapacity {
  request.capacity
}

///|
pub fn fixed_compute_request_input_origins(
  request : FixedComputeRequest,
) -> ArrayView[@execution.TaskInputOrigin] {
  request.origins
}

///|
pub fn fixed_compute_request_input(
  request : FixedComputeRequest,
  index : Int32,
) -> @execution.FixedRelationRead? {
  request.inputs.get(index)
}

///|
pub fn fixed_compute_request_has_supplied_input(
  request : FixedComputeRequest,
) -> Bool {
  request.inputs.any(input => {
    @execution.fixed_relation_read_supplied(input) is Some(_)
  })
}

///|
pub fn fixed_compute_request_input_count(
  request : FixedComputeRequest,
) -> Int32 {
  request.inputs.length()
}

///|
/// Snapshot only the bounded immutable input handles. The caller cannot replace
/// owned ports; retained row storage is shared without copying or re-admission.
pub fn fixed_compute_request_inputs(
  request : FixedComputeRequest,
) -> Array[@execution.FixedRelationRead] {
  request.inputs.copy()
}

///|
pub fn fixed_compute_request_owner(
  request : FixedComputeRequest,
) -> @lower.BoundPrepared {
  request.owner
}
