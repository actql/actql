///|
// Closed constructor DATA only. The static literals borrow no payload, name,
// expression or exception text. Projection never executes, checks current or
// reads a later Ledger; a composite refusal is not a work/memory diagnosis.
pub fn local_managed_failure_cause(issue : LocalDispatchIssue) -> String? {
  match issue {
    Configuration(original) | Execution(@strategy.Compute(original)) =>
      local_managed_compute_failure_cause(original)
    Execution(original) =>
      Some(
        match original {
          @strategy.UnsupportedGraph => "execution.unsupported_graph"
          @strategy.ForeignCapture => "execution.foreign_capture"
          @strategy.NotReady => "execution.not_ready"
          @strategy.Stopped => "execution.stopped"
          @strategy.ForeignCandidate => "execution.foreign_candidate"
          @strategy.PreviewWorkLimit => "execution.preview_work_limit"
          @strategy.MissingOutput => "execution.missing_output"
          @strategy.Capture(_) => "execution.capture"
          @strategy.Binding(_) => "execution.binding"
          @strategy.Read(_) => "execution.read"
          @strategy.Compute(compute) =>
            return local_managed_compute_failure_cause(compute)
          @strategy.Implementation(_) => "execution.implementation"
          @strategy.Physical(resource) =>
            local_managed_resource_failure_cause(resource)
          @strategy.ActivationNotAuthorized =>
            "execution.activation_not_authorized"
        },
      )
    UnsupportedManagedTask(_, _) => Some("compute.unsupported")
    Preparation(_) => Some("local.preparation")
    Dispatch(_) => Some("local.dispatch")
    Search(_) => Some("local.search")
    ManagedValues(_) => Some("local.managed_values")
    ManagedCopy(_) => Some("local.managed_copy")
    ManagedRetention(_) => Some("local.managed_retention")
    ManagedCompletion(_) => Some("local.managed_completion")
    IdentityExport(_) => Some("local.identity_export")
    CarrierSnapshot(_) => Some("local.carrier_snapshot")
    ControlWorkLimit(_) => Some("local.control_work_limit")
    LogicalWorkLimit(_, _, _) => Some("logical.work_limit")
    CaptureWorkRefusal(_, _, _, _) => Some("capture.work_refusal")
    ExecutionCapacityRefusal(resource, _, _, _) =>
      Some(local_managed_resource_failure_cause(resource))
  }
}

///|
// Keep the existing Effect Model timing reason and reuse the closed cause
// for the CLI label when the original execution failure can be classified.
pub fn local_dispatch_failure_diagnostic(
  issue : LocalDispatchIssue,
) -> (String, Int32) {
  match issue {
    Configuration(original) => {
      let (name, reason, _) = local_managed_compute_failure_diagnostic(original)
      (name, reason)
    }
    UnsupportedManagedTask(_, _) => ("UnsupportedManagedTask", 37)
    Preparation(_) => ("Preparation", 19)
    Dispatch(_) => ("Dispatch", 20)
    Execution(original) => {
      let reason = match original {
        NotReady => 21
        ForeignCandidate => 22
        Binding(_) => 23
        Read(_) => 24
        Physical(_) => 25
        _ => 26
      }
      let name = match local_managed_failure_cause(issue) {
        Some(cause) => "Execution:" + cause
        None => "Execution"
      }
      (name, reason)
    }
    Search(_) => ("Search", 27)
    ManagedValues(_) => ("ManagedValues", 28)
    ManagedCopy(_) => ("ManagedCopy", 28)
    ManagedRetention(_) => ("ManagedRetention", 28)
    ManagedCompletion(_) => ("ManagedCompletion", 28)
    IdentityExport(_) => ("IdentityExport", 29)
    CarrierSnapshot(_) => ("CarrierSnapshot", 29)
    ExecutionCapacityRefusal(_, _, _, _) => ("ExecutionCapacityRefusal", 30)
    ControlWorkLimit(_) => ("ControlWorkLimit", 31)
    LogicalWorkLimit(_, _, _) => ("LogicalWorkLimit", 31)
    CaptureWorkRefusal(_, _, _, _) => ("CaptureWorkRefusal", 31)
  }
}

///|
fn local_managed_compute_failure_cause(
  issue : @connector.FixedComputeIssue,
) -> String? {
  let (_, _, cause) = local_managed_compute_failure_diagnostic(issue)
  cause
}

///|
fn local_managed_compute_failure_diagnostic(
  issue : @connector.FixedComputeIssue,
) -> (String, Int32, String?) {
  let (name, reason, cause) = match issue {
    @connector.UnsupportedInputShape =>
      (
        "Configuration:UnsupportedInputShape", 32, "compute.unsupported_input_shape",
      )
    @connector.InputUnavailable =>
      ("Configuration:InputUnavailable", 11, "compute.input_unavailable")
    @connector.ForeignPreparation =>
      ("Configuration:ForeignPreparation", 33, "compute.foreign_preparation")
    @connector.ForeignRequest(_) =>
      ("Configuration:ForeignRequest", 34, "compute.foreign_request")
    @connector.ForeignCapability(_) =>
      ("Configuration:ForeignCapability", 35, "compute.foreign_capability")
    @connector.CapabilityClosed =>
      ("Configuration:CapabilityClosed", 36, "compute.capability_closed")
    @connector.ComputeUnsupported =>
      ("Configuration:ComputeUnsupported", 37, "compute.unsupported")
    @connector.NotSelected =>
      ("Configuration:NotSelected", 38, "compute.not_selected")
    @connector.InvalidLimits =>
      ("Configuration:InvalidLimits", 39, "compute.invalid_limits")
    @connector.CapacityContract =>
      ("Configuration:CapacityContract", 40, "compute.capacity_contract")
    @connector.CommonInputRows =>
      ("Configuration:CommonInputRows", 41, "compute.common_input_rows")
    @connector.ModelItemLimit =>
      ("Configuration:ModelItemLimit", 42, "compute.model_item_limit")
    @connector.ModelAdditionalRequestRefused =>
      (
        "Configuration:ModelAdditionalRequestRefused", 43, "compute.model_additional_request_refused",
      )
    @connector.ComputeAuthorizationDenied =>
      (
        "Configuration:ComputeAuthorizationDenied", 44, "compute.authorization_denied",
      )
    @connector.ModelInputEgressRejected(UnknownDataClassification) =>
      (
        "Configuration:ModelInputEgressRejected:UnknownDataClassification", 45, "compute.model_input_provenance_unknown",
      )
    @connector.ModelInputEgressRejected(DataPolicyDenied) =>
      (
        "Configuration:ModelInputEgressRejected:DataPolicyDenied", 46, "compute.model_input_egress_denied",
      )
    @connector.CommonFragmentUnsupported =>
      (
        "Configuration:CommonFragmentUnsupported", 47, "compute.common_fragment_unsupported",
      )
    @connector.LogicalIdentityUnsupported =>
      (
        "Configuration:LogicalIdentityUnsupported", 48, "compute.logical_identity_unsupported",
      )
    @connector.PlanningLimit =>
      ("Configuration:PlanningLimit", 49, "compute.planning_limit")
    @connector.NegativeQuantity =>
      ("Configuration:NegativeQuantity", 50, "compute.negative_quantity")
    @connector.Cost(_) => ("Configuration:Cost", 51, "compute.cost")
    @connector.GraphPropertyConflict =>
      (
        "Configuration:GraphPropertyConflict", 52, "compute.graph_property_conflict",
      )
    @connector.GraphEndpointConflict =>
      (
        "Configuration:GraphEndpointConflict", 55, "compute.graph_endpoint_conflict",
      )
    @connector.GraphDeltaRejected(Malformed) =>
      ("Configuration:GraphDeltaRejected", 56, "compute.graph_delta_malformed")
    @connector.GraphDeltaRejected(WrongBase) =>
      ("Configuration:GraphDeltaRejected", 56, "compute.graph_delta_wrong_base")
    @connector.GraphDeltaRejected(BeforeMismatch) =>
      (
        "Configuration:GraphDeltaRejected", 56, "compute.graph_delta_before_mismatch",
      )
    @connector.GraphDeltaRejected(WrongTarget) =>
      (
        "Configuration:GraphDeltaRejected", 56, "compute.graph_delta_wrong_target",
      )
    @connector.GraphNumericPropertyInput =>
      (
        "Configuration:GraphNumericPropertyInput", 60, "compute.graph_numeric_property_input",
      )
    @connector.GraphSubgraphSelectionRejected =>
      (
        "Configuration:GraphSubgraphSelectionRejected", 61, "compute.graph_subgraph_selection_rejected",
      )
    @connector.GraphDuplicateNodeKey =>
      (
        "Configuration:GraphDuplicateNodeKey", 62, "compute.graph_duplicate_node_key",
      )
    @connector.GraphDuplicateEdgeKey =>
      (
        "Configuration:GraphDuplicateEdgeKey", 63, "compute.graph_duplicate_edge_key",
      )
    @connector.GraphWorkLimit =>
      ("Configuration:GraphWorkLimit", 57, "compute.graph_work_limit")
    @connector.GraphWorkspaceLimit =>
      ("Configuration:GraphWorkspaceLimit", 58, "compute.graph_workspace_limit")
    @connector.GraphOutputLimit =>
      ("Configuration:GraphOutputLimit", 59, "compute.graph_output_limit")
    @connector.SerializationRowLimit =>
      ("Configuration:SerializationRowLimit", 64, "serialization.row_limit")
    @connector.SerializationByteLimit =>
      ("Configuration:SerializationByteLimit", 65, "serialization.byte_limit")
    @connector.ModelRetentionLimit =>
      ("Configuration:ModelRetentionLimit", 66, "model.retention_limit")
    @connector.ModelExecutionLimit =>
      ("Configuration:ModelExecutionLimit", 67, "model.execution_limit")
    @connector.Guard(_) => ("Configuration:Guard", 53, "compute.guard")
    @connector.ControlWorkLimit =>
      ("Configuration:ControlWorkLimit", 54, "compute.control_work_limit")
    @connector.Execution(original) =>
      return local_managed_sequence_failure_diagnostic(original)
  }
  (name, reason, Some(cause))
}

///|
fn local_managed_sequence_failure_diagnostic(
  issue : @execution.SequenceRunIssue,
) -> (String, Int32, String?) {
  let (name, reason, cause) = match issue {
    @execution.InvalidLimits =>
      ("Configuration:Execution", 17, "sequence.invalid_limits")
    @execution.InputOwnership =>
      ("Configuration:Execution:InputOwnership", 13, "sequence.input_ownership")
    @execution.InputSet =>
      ("Configuration:Execution:InputSet", 12, "sequence.input_set")
    @execution.InputExecutionEvidencePending(_) =>
      (
        "Configuration:Execution:InputExecutionEvidencePending", 14, "sequence.input_execution_evidence_pending",
      )
    @execution.InputRepresentationRequired(_) =>
      (
        "Configuration:Execution:InputRepresentationRequired", 15, "sequence.input_representation_required",
      )
    @execution.InputLimit =>
      ("Configuration:Execution:InputLimit", 16, "sequence.input_limit")
    @execution.InputKey(_, _) =>
      ("Configuration:Execution", 17, "sequence.input_key")
    @execution.InputScore(_, _) =>
      ("Configuration:Execution", 17, "sequence.input_score")
    @execution.Wiring(_) => ("Configuration:Execution", 17, "sequence.wiring")
    @execution.Capture(_, original) =>
      (
        "Configuration:Execution",
        17,
        local_managed_capture_failure_cause(original),
      )
    @execution.Rows(step, original) => {
      let cause = if step < 0 {
        None
      } else {
        match @execution.row_failure_diagnostic_cause(original) {
          Some(_) as cause => cause
          None => Some("sequence.rows")
        }
      }
      return ("Configuration:Execution", 17, cause)
    }
    @execution.Store(_) => ("Configuration:Execution", 17, "sequence.store")
    @execution.OrderedContext(_, _) =>
      ("Configuration:Execution", 17, "sequence.ordered_context")
    @execution.FragmentContext(_, _) =>
      ("Configuration:Execution", 17, "sequence.fragment_context")
    @execution.MissingFragmentContext(_) =>
      ("Configuration:Execution", 17, "sequence.missing_fragment_context")
    @execution.MixedExecutionConfiguration =>
      ("Configuration:Execution", 17, "sequence.mixed_execution_configuration")
    @execution.UnsupportedRowComparison(_, _) =>
      ("Configuration:Execution", 17, "sequence.unsupported_row_comparison")
    @execution.BoundedProvider(_, original) => {
      let cause = original.diagnostic_name()
      ("Configuration:Execution:" + cause, 12, cause)
    }
    @execution.SerializationInput(original) => {
      let cause = original.diagnostic_name()
      ("Configuration:Execution:" + cause, 12, cause)
    }
  }
  (name, reason, Some(cause))
}

///|
fn local_managed_capture_failure_cause(
  issue : @execution.CaptureIssue,
) -> String {
  match issue {
    @execution.InvalidCaptureLimits => "capture.invalid_limits"
    @execution.CaptureLimit => "capture.capture_limit"
    @execution.NotValuesNode => "capture.not_values_node"
    @execution.MissingParameter(_) => "capture.missing_parameter"
    @execution.InvalidCheckedRow => "capture.invalid_checked_row"
    @execution.NotRelationInput => "capture.not_relation_input"
    @execution.NotRelationOutput => "capture.not_relation_output"
    @execution.ScopedInputNotImplemented =>
      "capture.scoped_input_not_implemented"
    @execution.ConditionalInputRequiresPresence =>
      "capture.conditional_input_requires_presence"
    @execution.InputValue(_, _) => "capture.input_value"
    @execution.ClosedCapture => "capture.closed"
    @execution.ForeignCheckedValue(_, _) => "capture.foreign_checked_value"
    @execution.CaptureWorkLimit(_) => "capture.work_limit"
    @execution.CaptureWorkRefusal(_, _) => "capture.work_refusal"
  }
}

///|
/// Closed resource vocabulary shared by execution and publication failures.
pub fn local_managed_resource_failure_cause(
  issue : @resources.LedgerIssue,
) -> String {
  match issue {
    @resources.InvalidLimits => "resource.invalid_limits"
    @resources.PlanningLimit => "resource.planning_limit"
    @resources.AttemptLimit => "resource.attempt_limit"
    @resources.HoldingLimit => "resource.holding_limit"
    @resources.TransferLimit => "resource.transfer_limit"
    @resources.RetentionLimit => "resource.retention_limit"
    @resources.ExecutionLimit => "resource.execution_limit"
    @resources.ForeignOwner => "resource.foreign_owner"
    @resources.ClosedReservation => "resource.closed_reservation"
    @resources.ClosedHolding => "resource.closed_holding"
    @resources.InvalidCharge => "resource.invalid_charge"
    @resources.IdentityOverflow => "resource.identity_overflow"
    @resources.TokenLimit => "resource.token_limit"
    @resources.CostLimit => "resource.cost_limit"
    @resources.DurationLimit => "resource.duration_limit"
    @resources.ResourceParked => "resource.resource_parked"
    @resources.ChildFundingUnavailable => "resource.child_funding_unavailable"
  }
}

///|
/// Original sequence step, or -1 when this failure has no such row occurrence.
/// This ordinal DATA is not a current proof, retry or execution permission.
pub fn local_managed_failure_row_step(issue : LocalDispatchIssue) -> Int32 {
  match issue {
    LogicalWorkLimit(step, _, _) if step >= 0 => step
    Configuration(@connector.Execution(@execution.Rows(step, _)))
    | Execution(
      @strategy.Compute(@connector.Execution(@execution.Rows(step, _))),
    ) if step >= 0 => step
    _ => -1
  }
}

///|
/// Project the already-retained immutable limit only for this original
/// provider's closed work failure. No new counter or allowance is created.
fn local_managed_provider_failure(
  issue : @connector.FixedComputeIssue,
  initial_work_limit : Int32,
  work_policy~ : LocalWorkPolicy = Unspecified,
) -> LocalDispatchIssue {
  match issue {
    @connector.ControlWorkLimit => ControlWorkLimit(initial_work_limit)
    @connector.Execution(
      @execution.Capture(step, @execution.CaptureWorkRefusal(limit, remaining)),
    ) => CaptureWorkRefusal(step, limit, remaining, work_policy)
    _ => Configuration(issue)
  }
}

///|
// Retain immutable policy DATA before the original provider/sequence aliases
// can be retired. No later Ledger observation, shape test or equal max_work
// value establishes which installation selected this Fragment's policy.
fn local_managed_provider_failure_for_sequence(
  issue : @connector.FixedComputeIssue,
  initial_work_limit : Int32,
  installed : LocalDispatchModule,
  task : Int32,
  sequence : @execution.GeneratedSequence,
) -> LocalDispatchIssue {
  let preparation = installed.preparation
  let slot = task - @strategy.graph_captured_prefix(preparation.graph)
  if !physical_equal(
      preparation.graph,
      @strategy.captured_dag_graph(installed.run),
    ) ||
    !physical_equal(preparation.implementation, installed.implementation) ||
    !@local.local_module_original_occurrence(
      preparation.implementation,
      slot,
      sequence,
    ) {
    return local_managed_provider_failure(issue, initial_work_limit)
  }
  match issue {
    @connector.Execution(@execution.Rows(step, original)) if @execution.row_failure_is_logical_work_limit(
        original,
      ) =>
      match @execution.generated_sequence_logical_work_limit(sequence, step) {
        Some(limit) =>
          LogicalWorkLimit(
            step,
            limit,
            local_dispatch_preparation_work_policy(preparation),
          )
        None => Configuration(issue)
      }
    _ =>
      local_managed_provider_failure(
        issue,
        initial_work_limit,
        work_policy=local_dispatch_preparation_work_policy(preparation),
      )
  }
}

///|
/// Core selects the explanatory setting from the original construction path.
/// Other and legacy origins keep an honest unavailable setting. In particular,
/// an acquired 10M policy never becomes the source-free installation knob.
pub fn local_managed_advance_logical_work_policy(
  issue : LocalDispatchIssue,
) -> (Int32, Int64, String)? {
  match issue {
    LogicalWorkLimit(step, limit, origin) if step >= 0 && limit >= 0L =>
      Some(
        (
          step,
          limit,
          match origin {
            SourceFreeInstallation => "native.run.source_free.max_work"
            Unspecified => "unavailable"
          },
        ),
      )
    _ => None
  }
}

///|
/// Inert diagnosis of one closed original failure. Exhausted slice quantum is
/// not a failure; physical ExecutionLimit is memory and must stay unclassified.
pub fn local_managed_advance_control_work_limit(
  issue : LocalDispatchIssue,
) -> Int32? {
  match issue {
    ControlWorkLimit(limit) if limit >= 0 => Some(limit)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) struct LocalManagedCaptureWorkLocation {
  step : Int32
  limit : Int32
}

///|
/// The original value-capture work allowance and Capture step are distinct
/// from the provider control counter. No generic CaptureLimit is classified.
pub fn local_managed_advance_capture_work(
  issue : LocalDispatchIssue,
) -> LocalManagedCaptureWorkLocation? {
  if local_managed_failure_budget(issue)
    is Some(CaptureWork(_, step~, limit~, ..)) {
    return Some({ step, limit, })
  }
  match issue {
    Configuration(
      @connector.Execution(
        @execution.Capture(step, @execution.CaptureWorkLimit(limit)),
      ),
    ) if step >= 0 && limit >= 0 => Some({ step, limit, })
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum LocalManagedMemoryDimension {
  RetainedMemory
  ExecutionMemory
}

///|
#derive(Eq, Debug)
pub(all) enum LocalManagedBudgetFailure {
  Memory(
    LocalManagedMemoryDimension,
    requested~ : Int64,
    remaining~ : Int64,
    limit~ : Int64,
  )
  CaptureWork(
    LocalWorkPolicy,
    step~ : Int32,
    remaining~ : Int32,
    limit~ : Int32,
  )
}

///|
pub fn LocalManagedMemoryDimension::diagnostic_name(self : Self) -> String {
  match self {
    RetainedMemory => "retained_bytes"
    ExecutionMemory => "execution_bytes"
  }
}

///|
/// Project only the exact original physical quota constructor, never a
/// generic configuration, row, capture, current or cleanup refusal.
pub fn local_managed_failure_resource_dimension(
  issue : LocalDispatchIssue,
) -> String? {
  match issue {
    ExecutionCapacityRefusal(@resources.RetentionLimit, _, _, _) =>
      Some("retained_bytes")
    ExecutionCapacityRefusal(@resources.ExecutionLimit, _, _, _) =>
      Some("execution_bytes")
    Execution(@strategy.Physical(@resources.RetentionLimit)) =>
      Some("retained_bytes")
    Execution(@strategy.Physical(@resources.ExecutionLimit)) =>
      Some("execution_bytes")
    _ => None
  }
}

///|
/// Closed diagnostic quantities from this original failed reserve/probe.
/// Memory preserves the exact demand. Capture preserves the original step,
/// remaining work and policy, without inventing an exact attempted work count.
pub fn local_managed_failure_budget(
  issue : LocalDispatchIssue,
) -> LocalManagedBudgetFailure? {
  match issue {
    ExecutionCapacityRefusal(original, needed, available, policy) if needed >
      available &&
      available >= 0L &&
      policy >= available => {
      let dimension = match original {
        @resources.RetentionLimit => RetainedMemory
        @resources.ExecutionLimit => ExecutionMemory
        _ => return None
      }
      Some(
        Memory(dimension, requested=needed, remaining=available, limit=policy),
      )
    }
    CaptureWorkRefusal(step, limit, remaining, origin) if step >= 0 &&
      limit >= 0 &&
      remaining >= 0 &&
      remaining <= limit => Some(CaptureWork(origin, step~, remaining~, limit~))
    _ => None
  }
}
