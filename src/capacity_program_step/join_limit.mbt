///|
#derive(Eq, Debug)
pub(all) enum JoinLimitIssue {
  InvalidLimits
  WorkLimit
  InvalidStep
  WrongOperation
  UnresolvedAuthorSource
  ForeignGuardOwner
  MissingGuard
  ForeignClaims
  MissingMixedClosure
  MissingLimit
  SubjectMismatch
  WrongEnforcement
  UnsupportedCandidate(Int32)
  CandidateScopeMismatch(Int32)
  MissingHostCandidate
  HostRowsExceeded
  MissingProgramCandidate(Int32)
}

///|
/// Local output-limit application, not complete source authority or execution.
struct JoinLimit {
  pipeline : @pipeline.CheckedPipeline
  step : Int32
  sources : @host.HostSources
  program : Applications
  policy : @policy.Policy
  limit : @wire.LimitClaim
  index : Int32
  work : Int32
  guards : @pipeline.BoundAuthorGuards?
  output_guard : Int32?
}

///|
/// Bind a join-family limit to all applicable registered local Program proofs
/// and any selected Host field. Authored guards require a later source boundary.
pub fn check_join_limit(
  pipeline : @pipeline.CheckedPipeline,
  step : Int32,
  sources : @host.HostSources,
  program : Applications,
  policy : @policy.Policy,
  index : Int32,
  guards~ : @pipeline.BoundAuthorGuards? = None,
  max_work~ : Int32,
) -> Result[JoinLimit, JoinLimitIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  guard @pipeline.step_at(pipeline, step) is Some(checked) else {
    return Err(InvalidStep)
  }
  let (authored, guard_scope) = match checked.operation {
    @pipeline.Join(checked~, ..) =>
      (@join.output_guard(checked) is Some(_), Some(@pipeline.JoinOutputRows))
    @pipeline.CrossJoin(checked~, ..) =>
      (
        @join.cross_output_guard(checked) is Some(_),
        Some(@pipeline.CrossJoinOutputRows),
      )
    @pipeline.IntervalJoin(checked~, ..) =>
      (
        @join.interval_output_guard(checked) is Some(_),
        Some(@pipeline.IntervalJoinOutputRows),
      )
    @pipeline.AsOfJoin(..) => (false, None)
    _ => return Err(WrongOperation)
  }
  if authored && guards is None {
    return Err(UnresolvedAuthorSource)
  }
  if !physical_equal(@host.source_claims(sources), program.claims) {
    return Err(ForeignClaims)
  }
  guard @wire.program_claim_mixed(program.claims) is Some(mixed) else {
    return Err(MissingMixedClosure)
  }
  guard @wire.mixed_limit_at(mixed, index) is Some(limit) else {
    return Err(MissingLimit)
  }
  if @wire.limit_subject(limit) !=
    "join:checked-step:" + step.to_string() + ":output" {
    return Err(SubjectMismatch)
  }
  if @wire.limit_enforcement(limit) != @wire.EngineAtomic {
    return Err(WrongEnforcement)
  }
  let mut work = 0
  let mut output_guard = None
  if guards is Some(bound) {
    let occurrences = @pipeline.bound_guard_occurrences(bound)
    if !physical_equal(@pipeline.author_guards_pipeline(occurrences), pipeline) {
      return Err(ForeignGuardOwner)
    }
    let (first, end) = @pipeline.author_guard_step_range(occurrences, step).unwrap()
    if end - first > max_work {
      return Err(WorkLimit)
    }
    work += end - first
    for guard_index in first..<end {
      if Some(
          @pipeline.author_guard_scope(
            @pipeline.author_guard_at(occurrences, guard_index).unwrap(),
          ),
        ) ==
        guard_scope {
        output_guard = Some(guard_index)
      }
    }
    if authored != (output_guard is Some(_)) {
      return Err(MissingGuard)
    }
  }
  let relation_ceiling = @policy.ceiling(policy, "max_relation_output_rows")
  let temporal = checked.operation is @pipeline.IntervalJoin(..) ||
    checked.operation is @pipeline.AsOfJoin(..)
  let ceiling = if temporal && relation_ceiling is None {
    @policy.ceiling(policy, "max_temporal_output_rows")
  } else {
    relation_ceiling
  }
  let candidate_work = match
    check_limit_candidates(
      pipeline,
      step,
      sources,
      program,
      policy,
      limit,
      @arithmetic.Rows,
      ceiling.map(@policy.ceiling_field),
      false,
      // A resolved output depends on this minimum; it is not an independent
      // candidate for the minimum that produced it.
      app => app.enforcement is None,
      max_work - work,
    ) {
    Ok(n) => n
    Err(WorkLimit) => return Err(WorkLimit)
    Err(WrongUnit) => return Err(SubjectMismatch)
    Err(UnsupportedCandidate(i)) => return Err(UnsupportedCandidate(i))
    Err(CandidateScopeMismatch(i)) => return Err(CandidateScopeMismatch(i))
    Err(MissingHostCandidate) => return Err(MissingHostCandidate)
    Err(MissingProgramCandidate(i)) => return Err(MissingProgramCandidate(i))
    Err(MissingProgramEvidence) => return Err(MissingHostCandidate)
  }
  if ceiling is Some(ceiling) &&
    @pipeline.row_count(pipeline, @pipeline.Step(step))
    is Some({ exact: true, upper, }) &&
    upper > @policy.ceiling_value(ceiling) {
    return Err(HostRowsExceeded)
  }
  work += candidate_work
  Ok({
    pipeline,
    step,
    sources,
    program,
    policy,
    limit,
    index,
    work,
    guards,
    output_guard,
  })
}

///|
pub fn join_limit_pipeline(v : JoinLimit) -> @pipeline.CheckedPipeline {
  v.pipeline
}

///|
pub fn join_limit_step(v : JoinLimit) -> Int32 {
  v.step
}

///|
pub fn join_limit_sources(v : JoinLimit) -> @host.HostSources {
  v.sources
}

///|
pub fn join_limit_program(v : JoinLimit) -> Applications {
  v.program
}

///|
pub fn join_limit_policy(v : JoinLimit) -> @policy.Policy {
  v.policy
}

///|
pub fn join_limit_claim(v : JoinLimit) -> @wire.LimitClaim {
  v.limit
}

///|
pub fn join_limit_guards(v : JoinLimit) -> @pipeline.BoundAuthorGuards? {
  v.guards
}

///|
pub fn join_limit_guard_index(v : JoinLimit) -> Int32? {
  v.output_guard
}

///|
pub fn join_limit_guard_value(v : JoinLimit) -> Int64? {
  guard v.guards is Some(guards) && v.output_guard is Some(index) else {
    return None
  }
  @pipeline.bound_guard_value_at(guards, index)
}

///|
pub fn join_limit_effective_maximum(v : JoinLimit) -> Int64 {
  let maximum = @arithmetic.minimum_value(@wire.limit_minimum(v.limit))
  match join_limit_guard_value(v) {
    Some(value) => maximum.min(value)
    None => maximum
  }
}

///|
pub fn join_limit_index(v : JoinLimit) -> Int32 {
  v.index
}

///|
pub fn join_limit_work(v : JoinLimit) -> Int32 {
  v.work
}
