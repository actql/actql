///|
/// Input admission limits and semantic preparation limits measure different
/// resources. Reusing an admitted Program does not repeat input admission.
#derive(Eq, Debug)
pub(all) struct CheckLimits {
  input : @syntax.Limits
  compilation : CompileLimits
}

///|
// Configuration owns exact admitted handles. It is not an admitted execution
// environment or a claim that any particular Program passes checking.
struct CheckEnvironment {
  wire : @environment.WireEnvironment
  expressions : @context.ExpressionProfiles
  operations : @context.PureOperationProfiles
  graph : Bool
  numeric : @numeric.Profile?
  calendar : @environment.SelectedCalendarProfile?
  text_rank : @environment.SelectedTextRankProfile?
  model_tasks : @environment.ModelTasks?
  request_value_policies : Array[HostRequestValuePolicyEvidence]
}

///|
/// Configure available contracts and complete checker profile declarations.
/// These declarations do not assert backend capability. Profile data and exact
/// environment ownership are still verified when the Program is checked.
pub fn checking_environment(
  wire : @environment.WireEnvironment,
  expression_profiles : @context.ExpressionProfiles,
  operation_profiles : @context.PureOperationProfiles,
  numeric_profile~ : @numeric.Profile? = None,
  calendar~ : @environment.SelectedCalendarProfile? = None,
  text_rank~ : @environment.SelectedTextRankProfile? = None,
  graph~ : Bool = false,
  model_tasks~ : @environment.ModelTasks? = None,
  request_value_policies~ : Array[HostRequestValuePolicyEvidence] = [],
) -> CheckEnvironment {
  {
    wire,
    expressions: expression_profiles,
    operations: operation_profiles,
    graph,
    numeric: numeric_profile,
    calendar,
    text_rank,
    model_tasks,
    request_value_policies: request_value_policies.copy(),
  }
}

///|
/// Extend an admitted checker with a new declaration wire. Only an explicit
/// ModelTask extension admits tasks when the original had no ModelTask owner.
/// Nominal profile and ModelTask owners still have to name the new wire.
pub fn checking_environment_with_extended_wire(
  original : CheckEnvironment,
  wire : @environment.WireEnvironment,
  admit_model_tasks~ : Bool = false,
) -> CheckEnvironment? {
  let calendar = match original.calendar {
    None => None
    Some(previous) => {
      guard physical_equal(
          @environment.calendar_selection_environment(
            @environment.selected_calendar_selection(previous),
          ),
          original.wire,
        ) &&
        @environment.rebind_selected_calendar_profile(previous, wire)
        is Some(profile) else {
        return None
      }
      Some(profile)
    }
  }
  let text_rank = match original.text_rank {
    None => None
    Some(previous) => {
      guard physical_equal(
          @environment.text_rank_selection_environment(
            @environment.selected_text_rank_selection(previous),
          ),
          original.wire,
        ) &&
        @environment.rebind_selected_text_rank_profile(previous, wire)
        is Some(profile) else {
        return None
      }
      Some(profile)
    }
  }
  if original.model_tasks is Some(previous) &&
    !physical_equal(
      @environment.model_tasks_environment(previous),
      original.wire,
    ) {
    return None
  }
  let model_tasks = if admit_model_tasks || original.model_tasks is Some(_) {
    guard @environment.original_model_tasks_admission_limits(wire)
      is Some(limits) &&
      @environment.check_model_tasks(wire, limits) is Ok(tasks) else {
      return None
    }
    Some(tasks)
  } else {
    None
  }
  Some({ ..original, wire, calendar, text_rank, model_tasks, })
}

///|
/// Return the exact ModelTask owner selected for this checker. The owner is
/// retained by every CheckedProgram produced from this environment; callers
/// must not replace it with a same-shaped task registry later.
pub fn checking_environment_model_tasks(
  value : CheckEnvironment,
) -> @environment.ModelTasks? {
  value.model_tasks
}

///|
/// Return the exact optional Calendar owner already selected by this checker.
/// Source preparation retains its environment provenance; no profile is chosen
/// by authored syntax, an ambient timezone database or a default installation.
pub fn checking_environment_calendar_profile(
  value : CheckEnvironment,
) -> @environment.SelectedCalendarProfile? {
  value.calendar
}

///|
/// Trusted Host-only supplementation of the original checker configuration.
/// Each opaque proof is still matched to the checked subjects during recheck.
/// This does not change the admitted wire Environment or grant any execution.
pub fn checking_environment_with_request_value_policies(
  value : CheckEnvironment,
  evidence : Array[HostRequestValuePolicyEvidence],
) -> CheckEnvironment {
  { ..value, request_value_policies: evidence.copy(), }
}

///|
/// Exact original evidence DATA already selected on this immutable checking
/// configuration. Equal wire/CID values or reconstructed proofs do not match.
/// This observes no Host currentness and supplies no verification authority.
pub fn checking_environment_request_value_policies_match(
  value : CheckEnvironment,
  evidence : Array[HostRequestValuePolicyEvidence],
) -> Bool {
  if value.request_value_policies.length() != evidence.length() {
    return false
  }
  for index in 0..<evidence.length() {
    if !physical_equal(value.request_value_policies[index], evidence[index]) {
      return false
    }
  }
  true
}

///|
/// Return the exact admitted Check Environment selected for this checker.
/// This CID is preparation evidence, not a later Host execution decision.
pub fn checking_environment_cid(value : CheckEnvironment) -> String {
  @environment.cid(value.wire)
}

///|
/// A caller that owns the same installed environment may reuse its checker
/// only for unchanged declaration bytes, semantic profiles and policy loans.
pub fn checking_environment_matches_retained_base(
  original : CheckEnvironment,
  candidate : CheckEnvironment,
) -> Bool {
  checking_environment_cid(original) == checking_environment_cid(candidate) &&
  checking_environment_profile_selection(original) ==
  checking_environment_profile_selection(candidate) &&
  checking_environment_request_value_policies_match(
    candidate,
    original.request_value_policies,
  )
}

///|
/// Observe checker selections independently of the private wire inventory.
/// These declarations identify checking semantics, not execution authority.
#derive(Eq)
pub(all) struct CheckProfileSelection {
  expressions : @context.ExpressionProfiles
  operations : @context.PureOperationProfiles
  graph : Bool
  model_tasks : Bool
  numeric_profile_cid : String?
  calendar_profile_cid : String?
  text_rank_profile_cid : String?
}

///|
pub fn checking_environment_profile_selection(
  value : CheckEnvironment,
) -> CheckProfileSelection {
  {
    expressions: value.expressions,
    operations: value.operations,
    graph: value.graph,
    model_tasks: value.model_tasks is Some(_),
    numeric_profile_cid: value.numeric.map(profile => @numeric.cid(profile)),
    calendar_profile_cid: value.calendar.map(selected => {
      @environment.calendar_selection_cid(
        @environment.selected_calendar_selection(selected),
      )
    }),
    text_rank_profile_cid: value.text_rank.map(selected => {
      @environment.text_rank_selection_cid(
        @environment.selected_text_rank_selection(selected),
      )
    }),
  }
}

///|
/// Observe the exact admitted wire owner configured for a check. A later
/// checked Program must retain this owner before any downstream Effect closure
/// can use its Catalog and Mapping evidence.
pub fn checking_environment_wire(
  value : CheckEnvironment,
) -> @environment.WireEnvironment {
  value.wire
}

///|
/// Check an admitted Program using its original immutable admission. Current
/// input restrictions still apply; semantic checking uses the current values,
/// environment and compilation budget. No parser or Host I/O is invoked.
pub fn check_parsed(
  program : @syntax.Program,
  environment : CheckEnvironment,
  supplied : @decode.Cursor?,
  limits : CheckLimits,
  source_catalog~ : PreparedSourceCatalog? = None,
  source_preparation~ : @stages.Source? = None,
) -> CheckOutcome {
  check_parsed_with_evidence(
    program,
    environment,
    supplied,
    [],
    limits,
    source_catalog~,
    source_preparation~,
  )
}

///|
/// Document admission and checking, without file or network access. Source
/// syntax errors retain their original typed cause and locations.
pub fn check_document(
  document : String,
  environment : CheckEnvironment,
  supplied : @decode.Cursor?,
  limits : CheckLimits,
  format~ : @syntax.Format = Auto,
  source_path~ : String = "<memory>",
) -> CheckOutcome {
  check_document_with_evidence(
    document,
    environment,
    supplied,
    [],
    limits,
    format~,
    source_path~,
  )
}

///|
/// Advanced document entry for external definition evidence. Evidence does not
/// replace application checks and cannot be supplied as a successful result.
pub fn check_document_with_evidence(
  document : String,
  environment : CheckEnvironment,
  supplied : @decode.Cursor?,
  evidence : Array[@context.StageCapacityInput],
  limits : CheckLimits,
  format~ : @syntax.Format = Auto,
  source_path~ : String = "<memory>",
) -> CheckOutcome {
  if !compile_limits_valid(limits.compilation) {
    return rejected(InvalidLimits)
  }
  let program = match
    @syntax.parse(document, limits.input, format~, source_path~) {
    Ok(program) => program
    Err(issue) => return rejected(Program(issue))
  }
  check_parsed_with_evidence(program, environment, supplied, evidence, limits)
}
