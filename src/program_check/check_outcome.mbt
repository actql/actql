///|
/// Missing inputs are a partial checking frontier, not a valid remainder or a
/// partially constructed CheckedProgram. Rejection retains its typed cause.
pub enum CheckOutcome {
  Checked(CheckedProgram)
  NeedsInputs(InputRequests)
  Rejected(CheckDiagnostic)
}

///|
struct CheckDiagnostic {
  cause : LocalConstructionFailure
  category : DiagnosticCategory
  independent_supplied : IndependentSuppliedBinding?
}

///|
// A completed original input read made before Program Source resolution.
// This is diagnostic DATA, not a CheckedProgram or permission to reuse limits.
priv struct IndependentSuppliedBinding {
  program : @syntax.Program
  source : @stages.Source
  supplied : @decode.Cursor
  result : Result[@parameters.BindingResult, @parameters.Issue]
}

///|
/// Borrow only the same original input's independently observed refusal.
/// A different Program/tree position or an absent read supplies no finding.
pub fn independent_supplied_binding_issue(
  outcome : CheckOutcome,
  program : @syntax.Program,
  supplied : @decode.Cursor?,
) -> @parameters.Issue? {
  let diagnostic = match outcome {
    Rejected(value) => value
    NeedsInputs(value) => value.diagnostic
    Checked(_) => return None
  }
  guard diagnostic.independent_supplied is Some(original) &&
    physical_equal(original.program, program) &&
    @stages.complete_program(original.source) is Some(source_program) &&
    physical_equal(source_program, program) &&
    supplied is Some(supplied) &&
    @decode.tree_index(original.supplied, supplied) ==
    @decode.tree_index(original.supplied, original.supplied) else {
    return None
  }
  match original.result {
    Err(issue) => Some(issue)
    Ok(_) => None
  }
}

///|
pub fn diagnostic_cause(value : CheckDiagnostic) -> LocalConstructionFailure {
  value.cause
}

///|
struct InputRequests {
  program : @syntax.Program
  environment : CheckEnvironment
  inventory : RequestInventory
  diagnostic : CheckDiagnostic
}

///|
priv enum RequestInventory {
  Parameters(@parameters.MissingNames)
  CapacityPolicy
  TextTimePolicy
  TextRankSelection
  TextRankArtifact(@environment.TextRankSelection)
  CalendarSelection
  CalendarArtifact(@environment.CalendarSelection)
  NumericProfile(@decode.Cursor)
  AggregateStringLimit(@decode.Cursor)
  SearchRows(@decode.Cursor, Bool, Bool)
}

///|
#derive(Eq, Debug)
pub(all) enum SearchInputSide {
  Left
  Right
}

///|
pub enum InputRequestKind {
  ParameterValue(@parameters.Declaration)
  HostCapacityPolicy
  HostTextTimePolicy
  HostTextRankSelection
  TextRankProfileArtifact(@environment.TextRankSelection)
  HostCalendarSelection
  CalendarProfileArtifact(@environment.CalendarSelection)
  NumericReductionProfile(@decode.Cursor)
  AggregateStringByteLimit(@decode.Cursor)
  TemporalSearchInputRows(@decode.Cursor, SearchInputSide)
}

///|
pub struct InputRequest {
  program : @syntax.Program
  environment : CheckEnvironment
  kind : InputRequestKind
}

///|
pub fn input_request_count(value : InputRequests) -> Int32 {
  match value.inventory {
    Parameters(missing) => @parameters.missing_count(missing)
    SearchRows(_, left, right) =>
      (if left { 1 } else { 0 }) + (if right { 1 } else { 0 })
    CapacityPolicy
    | TextTimePolicy
    | TextRankSelection
    | TextRankArtifact(_)
    | CalendarSelection
    | CalendarArtifact(_)
    | NumericProfile(_)
    | AggregateStringLimit(_) => 1
  }
}

///|
/// Exact declarations retain name, required type, metadata and original source
/// location. This O(1) reader neither reconstructs the declaration nor resumes
/// checking. Supplied responses must enter the ordinary checking path again.
pub fn input_request_at(value : InputRequests, index : Int32) -> InputRequest? {
  let kind = match value.inventory {
    Parameters(missing) => {
      guard @parameters.missing_at(missing, index) is Some(declaration) else {
        return None
      }
      ParameterValue(declaration)
    }
    CapacityPolicy => {
      if index != 0 {
        return None
      }
      HostCapacityPolicy
    }
    TextTimePolicy => {
      if index != 0 {
        return None
      }
      HostTextTimePolicy
    }
    TextRankSelection => {
      if index != 0 {
        return None
      }
      HostTextRankSelection
    }
    TextRankArtifact(selection) => {
      if index != 0 {
        return None
      }
      TextRankProfileArtifact(selection)
    }
    CalendarSelection => {
      if index != 0 {
        return None
      }
      HostCalendarSelection
    }
    CalendarArtifact(selection) => {
      if index != 0 {
        return None
      }
      CalendarProfileArtifact(selection)
    }
    NumericProfile(source) => {
      if index != 0 {
        return None
      }
      NumericReductionProfile(source)
    }
    AggregateStringLimit(source) => {
      if index != 0 {
        return None
      }
      AggregateStringByteLimit(source)
    }
    SearchRows(source, left, right) => {
      let side = if index == 0 && left {
        Left
      } else if right && index == (if left { 1 } else { 0 }) {
        Right
      } else {
        return None
      }
      TemporalSearchInputRows(source, side)
    }
  }
  Some({ program: value.program, environment: value.environment, kind, })
}

///|
/// Paths are relative to the Program for ParameterValue and to the admitted
/// Check Environment for Host policies. Missing properties have no span.
pub fn input_request_path(value : InputRequest) -> Array[@decode.PathSegment] {
  match value.kind {
    ParameterValue(declaration) =>
      @decode.cursor_path(@parameters.declaration_source(declaration))
    HostCapacityPolicy => [Key("host_policy_profile"), Key("capacity")]
    HostTextTimePolicy =>
      [Key("host_policy_profile"), Key("text_time_evaluation")]
    HostTextRankSelection => [Key("host_policy_profile"), Key("text_rank")]
    TextRankProfileArtifact(_) =>
      [Key("host_policy_profile"), Key("text_rank"), Key("profile_bytes_cid")]
    HostCalendarSelection => [Key("host_policy_profile"), Key("calendar")]
    CalendarProfileArtifact(_) =>
      [Key("host_policy_profile"), Key("calendar"), Key("table_bytes_cid")]
    NumericReductionProfile(source) => @decode.cursor_path(source)
    AggregateStringByteLimit(source) => @decode.cursor_path(source)
    TemporalSearchInputRows(source, _) => @decode.cursor_path(source)
  }
}

///|
pub fn input_request_source(value : InputRequest) -> @decode.Cursor? {
  match value.kind {
    ParameterValue(declaration) =>
      Some(@parameters.declaration_source(declaration))
    HostCapacityPolicy
    | HostTextTimePolicy
    | HostTextRankSelection
    | HostCalendarSelection => None
    TextRankProfileArtifact(selection) =>
      Some(@environment.text_rank_selection_source(selection))
    CalendarProfileArtifact(selection) =>
      Some(@environment.calendar_selection_source(selection))
    NumericReductionProfile(source) => Some(source)
    AggregateStringByteLimit(source) => Some(source)
    TemporalSearchInputRows(source, _) => Some(source)
  }
}

///|
/// Retain an existing construction failure for diagnostic projection only. This
/// classification does not construct a checked Program or execution permission.
pub fn construction_failure_diagnostic(
  cause : LocalConstructionFailure,
) -> CheckDiagnostic {
  {
    cause,
    category: classify_diagnostic_cause(cause),
    independent_supplied: None,
  }
}

///|
fn rejected(
  cause : LocalConstructionFailure,
  independent_supplied~ : IndependentSuppliedBinding? = None,
) -> CheckOutcome {
  Rejected({ ..construction_failure_diagnostic(cause), independent_supplied, })
}

///|
/// Retain the failure that established this partial request frontier. Its typed
/// cause is not a claim that later checks would succeed after supplementation.
pub fn input_requests_diagnostic(value : InputRequests) -> CheckDiagnostic {
  value.diagnostic
}

///|
fn calendar_request_inventory(
  cause : LocalConstructionFailure,
) -> RequestInventory? {
  match cause {
    Source(SourceView(Program(MissingCalendarArtifact(selection))))
    | Closure(Operations(Calendar(MissingArtifact(selection)))) =>
      Some(CalendarArtifact(selection))
    Source(SourceView(Program(MissingCalendarSelection(_, _))))
    | Closure(Operations(Calendar(MissingProfile(_, _, _)))) =>
      Some(CalendarSelection)
    _ =>
      if diagnostic_pipeline_cause(cause)
        is Some({ kind: Calendar(MissingProfile), .. }) {
        Some(CalendarSelection)
      } else {
        None
      }
  }
}

///|
/// Only the existing Calendar selection or artifact obligation.
pub fn diagnostic_calendar_requirement(
  value : CheckDiagnostic,
) -> InputRequestKind? {
  match calendar_request_inventory(value.cause) {
    Some(CalendarSelection) => Some(HostCalendarSelection)
    Some(CalendarArtifact(selection)) =>
      Some(CalendarProfileArtifact(selection))
    _ => None
  }
}

///|
fn checking_outcome(
  program : @syntax.Program,
  environment : CheckEnvironment,
  run : () -> CheckedProgram raise LocalConstructionFailure,
  independent_supplied~ : IndependentSuppliedBinding? = None,
) -> CheckOutcome {
  Checked(run()) catch {
    error => {
      let inventory = match error {
        Source(SourceView(Binding(NeedsBindings(missing)))) =>
          Parameters(missing)
        Source(SourceView(Context(Policy(MissingCapacity)))) => CapacityPolicy
        Source(Checks(Patterns(Timestamp(MissingPolicy(_)))))
        | Source(Checks(Patterns(Regex(MissingPolicy(_)))))
        | Source(Checks(TextBounds(MissingPolicy(_)))) => TextTimePolicy
        Closure(Operations(Lexical(MissingArtifact(selection)))) =>
          TextRankArtifact(selection)
        Closure(Operations(Lexical(MissingProfile(_, _, _)))) =>
          TextRankSelection
        Closure(GroupStringLimits(MissingFiniteBound(source))) =>
          AggregateStringLimit(source)
        Closure(UnresolvedOperation(site)) if environment.numeric is None => {
          guard site.requirement is @pipeline.RelationRequirement(pending) &&
            pending.kind is @relation.NumericAggregateObservation &&
            @pipeline.step_at(site.pipeline, site.step) is Some(step) else {
            return rejected(error, independent_supplied~)
          }
          let supported = match step.operation {
            @pipeline.WindowGroup(_) => true
            @pipeline.Unary(operation) =>
              @relation.group(operation) is Some(_) ||
              @relation.analytic(operation) is Some(_) ||
              @relation.pivot(operation) is Some(_)
            _ => false
          }
          guard supported &&
            @pipeline.operation_obligation_source_at(
              site.obligations,
              site.index,
            )
            is Some(source) else {
            return rejected(error, independent_supplied~)
          }
          NumericProfile(source)
        }
        _ if calendar_request_inventory(error) is Some(calendar) => calendar
        _ => {
          guard search_request_parts(error) is Some((source, left, right)) else {
            return rejected(error, independent_supplied~)
          }
          SearchRows(source, left, right)
        }
      }
      NeedsInputs({
        program,
        environment,
        inventory,
        diagnostic: {
          cause: error,
          category: MissingInput,
          independent_supplied,
        },
      })
    }
  }
}
