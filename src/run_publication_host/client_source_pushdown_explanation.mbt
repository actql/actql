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
struct ClientStaticSourcePushdown {
  stage : Int32
  steps : ArrayView[@environment.SourcePushdownStepDecision]
}

///|
pub fn client_static_source_pushdown(
  stage : Int32,
  steps : ArrayView[@environment.SourcePushdownStepDecision],
) -> ClientStaticSourcePushdown {
  { stage, steps, }
}

///|
pub fn client_static_source_pushdown_wire(
  original : ClientStaticPureExplanationOriginal,
  decision : ClientStaticSourcePushdown,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Result[String, ClientStaticExplanationSourceIssue] {
  try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    write_client_static_source_pushdown(original, decision, writer, max_work)
    Ok(@encode.finish(writer))
  } catch {
    StaticExplanationWorkLimited => Err(WorkLimit)
    @encode.InvalidStructure => Err(Encoding(@encode.InvalidStructure))
    @encode.InvalidUnicode => Err(Encoding(@encode.InvalidUnicode))
    @encode.InvalidNumber => Err(Encoding(@encode.InvalidNumber))
    @encode.OutputLimit => Err(Encoding(@encode.OutputLimit))
    @encode.ClosedWriter => Err(Encoding(@encode.ClosedWriter))
    _ => Err(ForeignOriginal)
  }
}

///|
fn write_client_static_source_pushdown(
  original : ClientStaticPureExplanationOriginal,
  decision : ClientStaticSourcePushdown,
  writer : @encode.Writer,
  max_work : Int32,
) -> Unit raise {
  guard @canonical.object_field(original.map, "steps") is Some(Array(steps)) else {
    raise @encode.InvalidStructure
  }
  let remaining = Ref(max_work)
  let ids : Map[Int32, String] = Map([])
  for index in 0..<@canonical.array_count(steps) {
    spend_static_explanation_work(remaining)
    let step = @canonical.array_at(steps, index).unwrap()
    let key = explanation_original_field(step, "key")
    let occurrence = explanation_original_field(key, "occurrence")
    if explanation_original_ordinal(key, "stage_ordinal") == decision.stage &&
      explanation_original_text(occurrence, "kind") == "operation" {
      ids[explanation_original_ordinal(occurrence, "operation_ordinal")] = explanation_original_text(
        step, "step_id",
      )
    }
  }
  emit_client_source_pushdown_steps(writer, decision.steps, ordinal => {
    ids.get(ordinal)
  })
}
