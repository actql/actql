///|
/// Bind an already checked capability decision to the compiler's original
/// stable Step ID. The explanation owns neither predicates nor provider SQL.
fn emit_client_source_pushdown_steps(
  writer : @encode.Writer,
  steps : ArrayView[@environment.SourcePushdownStepDecision],
  original_id : (Int32) -> String?,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(writer)
  for step in steps {
    guard original_id(step.step) is Some(id) else {
      raise @encode.InvalidStructure
    }
    @encode.begin_object(writer)
    @encode.key(writer, "decision")
    @encode.string_value(
      writer,
      match step.decision {
        Exact => "exact"
        Prefilter => "prefilter"
        Residual(_) => "residual"
      },
    )
    @encode.key(writer, "operation")
    @encode.string_value(
      writer,
      match step.operation {
        Projection => "projection"
        Filter => "filter"
        OrderBy => "order_by"
        Limit => "limit"
      },
    )
    match step.decision {
      Exact => ()
      Prefilter => {
        @encode.key(writer, "reason")
        @encode.string_value(writer, "host_rechecks")
      }
      Residual(reason) => {
        @encode.key(writer, "reason")
        @encode.string_value(
          writer,
          client_source_pushdown_residual_reason(reason),
        )
      }
    }
    @encode.key(writer, "step_id")
    @encode.string_value(writer, id)
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
}

///|
fn client_source_pushdown_residual_reason(
  reason : @environment.PushdownResidualReason,
) -> String {
  match reason {
    OperationUndeclared => "operation_undeclared"
    ImplementationUnavailable => "implementation_unavailable"
    ColumnCapabilityUnknown(_) => "column_capability_unknown"
    ColumnCapabilityUnsupported(_) => "column_capability_unsupported"
    OperatorCapabilityUnknown(_) => "operator_capability_unknown"
    OperatorCapabilityUnsupported(_) => "operator_capability_unsupported"
    SemanticMismatch => "semantic_mismatch"
    EarlierResidual => "earlier_residual"
  }
}

///|
fn static_source_decision_fields(
  decision : @strategy_view.SourceDecision,
) -> (String, String?)? {
  let acquisition = match decision.delivery {
    Lookup(_, _, _) => "lookup"
    Supply(_) => "whole"
    OrderedCandidate(_) => "ordered_candidate"
    Completed(_, _) =>
      match decision.query_placement {
        QueryAtSource => return Some(("query", None))
        QueryAtHostPreferred => return Some(("query", Some("host_preferred")))
        QueryAtHostEstimatedFastest =>
          return Some(("query", Some("estimated_fastest")))
        QueryUsesDeclaredRows => "query"
        UnspecifiedQueryPlacement | SelectedQueryWithoutPlacement => return None
      }
  }
  let reason = match decision.stopped_by {
    EndOfChain => None
    SharedInput => Some("shared_input")
    HostOperation => Some("host_operation")
    RecheckPrefilter => Some("host_rechecks")
    LookupBoundary => Some("lookup_boundary")
    Residual(reason) => Some(client_source_pushdown_residual_reason(reason))
  }
  Some((acquisition, reason))
}
