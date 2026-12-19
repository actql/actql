///|
/// Classify the original typed frontend cause for Local and installed Sources.
pub fn client_query_frontend_issue_code(issue : @frontend.Issue) -> String {
  client_query_order_problem(issue)
  .map(problem => problem.0)
  .unwrap_or_else(() => query_frontend_issue_kind(issue))
}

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
        | UnsupportedGrouping
        | UnsupportedAggregate
        | UnsupportedHaving
        | UnsupportedOrdering
        | UnsupportedAnalytic
        | UnsupportedSet
        | UnsupportedJoin
        | UnsupportedCte
        | UnsupportedGraph
        | Expression({ issue: UnsupportedFunction | UnsupportedCast, .. }) =>
          "source_implementation_limit"
        // The same checked selector cause survives Local or published-Catalog
        // preparation; the wrapper does not change its support category.
        // Malformed Graph bodies and incomplete bindings retain rejection.
        BindingPreparation(
          LocalProgram(
            Pipeline(
              _,
              { kind: GraphMatch(Structure(UnsupportedGraphOperation)), .. },
            ),
          ),
        )
        | BindingPreparationSource(
          LocalProgram(
            Pipeline(
              _,
              { kind: GraphMatch(Structure(UnsupportedGraphOperation)), .. },
            ),
          ),
          _,
        )
        | BindingPreparation(
          SourceProgram(
            Program(
              Pipeline(
                _,
                { kind: GraphMatch(Structure(UnsupportedGraphOperation)), .. },
              ),
            ),
          ),
        )
        | BindingPreparationSource(
          SourceProgram(
            Program(
              Pipeline(
                _,
                { kind: GraphMatch(Structure(UnsupportedGraphOperation)), .. },
              ),
            ),
          ),
          _,
        ) => "source_implementation_limit"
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
        // Closed strategy values are authored DATA, not case-folded field
        // names. Preserve the Common owner's exact invalid-input cause.
        BindingPreparation(
          LocalProgram(
            Pipeline(_, { kind: Graph(InvalidPropertyStrategy(_)), .. }),
          ),
        )
        | BindingPreparationSource(
          LocalProgram(
            Pipeline(_, { kind: Graph(InvalidPropertyStrategy(_)), .. }),
          ),
          _,
        )
        | BindingPreparation(
          SourceProgram(
            Program(
              Pipeline(_, { kind: Graph(InvalidPropertyStrategy(_)), .. }),
            ),
          ),
        )
        | BindingPreparationSource(
          SourceProgram(
            Program(
              Pipeline(_, { kind: Graph(InvalidPropertyStrategy(_)), .. }),
            ),
          ),
          _,
        ) => "source_invalid_input"
        // The published-Catalog wrapper retains this exact authored
        // missing Event field from the common pipeline owner.
        BindingPreparation(
          SourceProgram(
            Program(Pipeline(_, { kind: Event(Decode(MissingField)), .. })),
          ),
        )
        | BindingPreparationSource(
          SourceProgram(
            Program(Pipeline(_, { kind: Event(Decode(MissingField)), .. })),
          ),
          _,
        ) => "source_invalid_input"
        // These typed facts come from the existing lowerer. The public
        // submission projection must still establish audience disclosure.
        InvalidQuery
        | GraphExpected(_)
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
            | MissingJoinScope(_)
            | ForbiddenConstructorValue
            | InvalidStaticOption(_)
            | InvalidJsonLiteral(_)
            | NullTypeUnresolved,
            ..
          },
        )
        | Expression(
          { issue: UnknownReference | InvalidArguments | InvalidNumber, .. },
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
/// A confirmed refusal comes from the authored input or a known limit.
/// Unclassified lowering and encoding failures retain their original error.
pub fn client_query_frontend_submission_problem(
  issue : @frontend.Issue,
) -> (String, String)? {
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
