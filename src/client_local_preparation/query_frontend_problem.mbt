///|
fn query_frontend_issue_kind(issue : @frontend.Issue) -> String {
  match issue {
    MissingQueryContext => "source_missing_input"
    Encoding => "source_encoding"
    QueryLowering(issue) =>
      match issue {
        CommandTargetBinding(WorkLimit) => "source_limit"
        CommandTargetBinding(_) => "source_unresolved"
        UnknownRelation | UnresolvedRelation(_) => "source_unresolved"
        UnsupportedProjection
        | UnsupportedAnonymousProjection
        | UnsupportedSourceFreeStar
        | UnsupportedGrouping
        | UnsupportedAggregate
        | UnsupportedHaving
        | UnsupportedOrdering
        | UnsupportedAnalytic
        | UnsupportedConstantAnalyticPartition
        | UnsupportedOrdinaryRangeJoinKey
        | UnsupportedSet
        | UnsupportedJoin
        | UnsupportedCte
        | UnsupportedGraph
        | UnsupportedKeyedEndpointLabel
        | UnsupportedGraphElementProjection
        | Expression({ issue: UnsupportedFunction | UnsupportedCast, .. }) =>
          "source_implementation_limit"
        BindingPreparation(issue) | BindingPreparationSource(issue, _) =>
          query_binding_refusal_kind(issue)
        // Only the original frontend's typed construction/admission
        // budget is an analysis limit. Opaque Source/array limits above
        // retain their existing protected fallback.
        Construction(
          InputLimit
          | NodeLimit
          | DepthLimit
          | StringLimit
          | OriginLimit
          | OutputLimit
          | Admission({ kind: BudgetExceeded, .. }),
        )
        | Admission(
          Structure(StageLimit, ..)
          | RetentionLimit(_, ..)
          | Decode({ kind: BudgetExceeded, .. }),
        ) => "source_analysis_limit"
        // These typed facts come from the existing lowerer. The public
        // submission projection must still establish audience disclosure.
        InvalidQuery
        | InvalidAnalyticFrame
        | GraphExpected(_)
        | AmbiguousParameterDeclaration
        | UnboundGraphCompositionPeer
        | InferKeyLabel(
          EmptyOrAmbiguousLabel
          | ReservedRole
          | DuplicateLabel,
          _,
        )
        | RangeAliasRequiresRelation
        | UnknownColumn
        | AmbiguousColumn
        | AmbiguousRelation
        | DuplicateOutput
        | ExpressionTyping(
          {
            kind: UnknownField(_)
            | UnknownParameter(_)
            | TypeMismatch(_)
            | UnsupportedSigned64ToNumberCast
            | UnsupportedSigned64ToDecimalCast
            | MissingJoinScope(_)
            | ForbiddenConstructorValue
            | InvalidStaticOption(_)
            | InvalidJsonLiteral(_)
            | NullTypeUnresolved,
            ..
          },
        )
        | Expression(
          {
            issue: UnknownReference
            | InvalidArguments
            | InvalidNumber
            | Construction(DuplicateKey(_)),
            ..
          },
        ) => "source_invalid_input"
        // Incomplete internal correspondence is not an authored label
        // conflict, even when the lowerer retains the INFER token origin.
        InferKeyLabel(MissingCorrespondence | DuplicateSlot, _) =>
          "source_rejected"
        _ => "source_rejected"
      }
    QuerySyntax({ issue: Limit(_), .. }) => "source_analysis_limit"
    _ => "source_invalid_input"
  }
}

///|
fn query_binding_refusal_kind(issue : @query.BindingPreparationIssue) -> String {
  let typed = match issue {
    LocalProgram(Pipeline(_, typed))
    | SourceProgram(Program(Pipeline(_, typed))) => typed
    _ => return "source_rejected"
  }
  match typed.kind {
    GraphMatch(Structure(UnsupportedGraphOperation)) =>
      "source_implementation_limit"
    _ if @checked.pipeline_diagnostic_category(typed.kind) is InvalidInput =>
      "source_invalid_input"
    _ => "source_rejected"
  }
}

///|
/// A confirmed refusal comes from the authored input or a known limit.
/// Unclassified lowering and encoding failures retain their original error.
pub fn client_query_frontend_submission_problem(
  issue : @frontend.Issue,
) -> (String, String)? {
  // The Source CTE checks its bindings before the final Program exists.
  if issue
    is QueryLowering(
      BindingPreparation(SourceProgram(cause))
      | BindingPreparationSource(SourceProgram(cause), _),
    ) &&
    @checked.diagnostic_undeclared_parameter(
      @checked.source_context_diagnostic(
        @context.source_program_diagnostic_issue(cause),
      ),
    )
    is Some(_) {
    return Some(
      (@host.client_authored_query_parameter_problem, "invalid_input"),
    )
  }
  if issue is QueryLowering(UnsupportedKeyedEndpointLabel) {
    return Some(
      (
        @host.client_authored_graph_endpoint_label_problem, "implementation_limit",
      ),
    )
  }
  if issue
    is QueryLowering(
      AmbiguousParameterDeclaration
      | UnboundGraphCompositionPeer,
    ) {
    return Some(("ClientProgramRejected", "invalid_input"))
  }
  if issue is QueryLowering(UnsupportedGraphElementProjection) {
    return Some(
      (
        @host.client_authored_graph_element_projection_problem, "implementation_limit",
      ),
    )
  }
  if issue is QueryLowering(UnsupportedAnonymousProjection) {
    return Some(
      (
        @host.client_authored_anonymous_projection_problem, "implementation_limit",
      ),
    )
  }
  if issue is QueryLowering(UnsupportedSourceFreeStar) {
    return Some(
      (@host.client_authored_source_free_star_problem, "implementation_limit"),
    )
  }
  if issue is QueryLowering(UnsupportedConstantAnalyticPartition) {
    return Some(
      (
        @host.client_authored_constant_analytic_partition_problem, "implementation_limit",
      ),
    )
  }
  if issue is QueryLowering(UnsupportedOrdinaryRangeJoinKey) {
    return Some(
      (
        @host.client_authored_ordinary_range_join_key_problem, "implementation_limit",
      ),
    )
  }
  if client_query_order_problem(issue) is Some(problem) {
    return Some(problem)
  }
  let code = match query_frontend_issue_kind(issue) {
    "source_invalid_input" => "ClientProgramInvalidInput"
    "source_analysis_limit" => "ClientProgramAnalysisLimit"
    "source_implementation_limit" => "ClientProgramImplementationLimit"
    "source_missing_input" => "ClientProgramNeedsInputs"
    _ => return None
  }
  Some((code, @host.client_submit_problem_classification(code)))
}

///|
/// Use the same visible target selection for Check and the saved refusal.
/// Neither the unresolved nor ambiguous states expose a target or mapping.
fn client_write_target_check_disposition(
  issue : @frontend.Issue,
) -> @effect_results.EffectStaticCheckDisposition? {
  match issue {
    QueryLowering(StoreTargetBinding(issue)) =>
      match issue {
        WorkLimit => Some(AnalysisBudget)
        UnresolvedTarget
        | AmbiguousTarget
        | UnresolvedMapping
        | AmbiguousMapping => Some(ProtectedTarget)
        InvalidPublication | ForeignEnvironment => Some(ProtectedContextFailure)
      }
    QueryLowering(CommandTargetBinding(issue)) =>
      match issue {
        WorkLimit => Some(AnalysisBudget)
        UnresolvedTarget | AmbiguousTarget | UnresolvedCommand =>
          Some(ProtectedTarget)
        InvalidPublication => Some(ProtectedContextFailure)
      }
    QueryLowering(UpdateTargetBinding(issue)) =>
      match issue {
        WorkLimit => Some(AnalysisBudget)
        UnresolvedTarget
        | AmbiguousTarget
        | UnresolvedMapping
        | AmbiguousMapping => Some(ProtectedTarget)
        InvalidPublication => Some(ProtectedContextFailure)
      }
    QueryLowering(TableWriteBinding(issue)) =>
      match issue {
        UnknownTable => Some(ProtectedTarget)
        AmbiguousTable | ActionMismatch => Some(InvalidProgram)
        WorkLimit => Some(AnalysisBudget)
        InvalidBinding => Some(InvalidContext)
      }
    _ => None
  }
}

///|
pub fn client_static_effect_submission_problem(
  issue : @effect_results.EffectStaticCandidateIssue,
) -> (String, String)? {
  effect_check_submission_problem(
    @effect_results.effect_static_check_disposition(issue),
  )
}

///|
pub let client_effect_mapping_rule_mismatch_code : String = "ACTQL_E_EFFECT_MAPPING_RULE_MISMATCH"

///|
pub fn client_write_target_submission_problem(
  issue : @frontend.Issue,
) -> (String, String)? {
  client_write_target_check_disposition(issue).bind(
    effect_check_submission_problem,
  )
}

///|
fn effect_check_submission_problem(
  disposition : @effect_results.EffectStaticCheckDisposition,
) -> (String, String)? {
  match disposition {
    InvalidProgram | ProtectedTarget =>
      Some(("ClientProgramRejected", "operation_failed"))
    UnsupportedProgram =>
      Some(("ClientProgramUnsupported", "implementation_limit"))
    MappingRuleMismatch =>
      Some((client_effect_mapping_rule_mismatch_code, "operation_failed"))
    ProtectedContextFailure
    | AnalysisBudget
    | InvalidContext
    | InternalCheckFailure
    | Unclassified => None
  }
}
