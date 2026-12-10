///|
#derive(Eq, Debug)
pub(all) enum PublicationRowLimitIssue {
  InvalidLimits
  InvalidResult
  BudgetExceeded
  MissingHostCeiling
}

///|
/// Static selection for a Result's output-row scope. The Host ceiling is an
/// enforcement restriction, never proof that this many rows were observed.
/// Canonical resolved-limit emission and binding to the final semantic subject
/// are separate; this value is not a runnable Plan or an execution receipt.
struct PublicationRowLimit {
  owner : ProgramPublicationClosure
  result : Int32
  host : @policy.Ceiling?
  maximum : Int64?
  first : Int32
  count : Int32
  work : Int32
}

///|
/// Select every retained applicable Program candidate plus the exact context's
/// Host artifact-row ceiling. The Result grammar has no authored row guard.
/// No caller-supplied policy, bound, or numeric override is accepted.
pub fn select_publication_row_limit(
  owner : ProgramPublicationClosure,
  result : Int32,
  max_work : Int32,
  max_candidates : Int32,
) -> Result[PublicationRowLimit, PublicationRowLimitIssue] {
  if max_work < 0 || max_candidates < 0 {
    return Err(InvalidLimits)
  }
  guard owner.entries.get(result) is Some(publication) else {
    return Err(InvalidResult)
  }
  let (first, count) = owner.row_ranges[result]
  let policy = @capacity.application_closure_policy(
    publication.context.capacity,
  )
  let host = @policy.ceiling(policy, "max_artifact_rows")
  let host_count = if host is Some(_) { 1 } else { 0 }
  if max_work <= owner.work ||
    count > max_work - owner.work - 1 ||
    count > max_candidates - host_count {
    return Err(BudgetExceeded)
  }
  let maximum = publication_row_candidate_minimum(host, count, index => {
    owner.rows[first + index].membership
  })
  Ok({
    owner,
    result,
    host,
    maximum,
    first,
    count,
    work: owner.work + count + 1,
  })
}

///|
// Both prebinding and bound publication select the same scope-correct numeric
// minimum. Indexed access retains all candidates without copying their arrays.
fn publication_row_candidate_minimum(
  host : @policy.Ceiling?,
  count : Int32,
  candidate_at : (Int32) -> @capacity.TargetMembership,
) -> Int64? {
  let mut maximum = host.map(@policy.ceiling_value)
  for index in 0..<count {
    let rows = @capacity.target_membership_rows(candidate_at(index))
    let candidate = @step_bounds.target_rows_value(rows)
    maximum = Some(
      maximum.map(value => Int64::min(value, candidate)).unwrap_or(candidate),
    )
  }
  maximum
}

///|
pub fn publication_row_limit_owner(
  v : PublicationRowLimit,
) -> ProgramPublicationClosure {
  v.owner
}

///|
pub fn publication_row_limit_result(
  v : PublicationRowLimit,
) -> PublicationResolution {
  v.owner.entries[v.result]
}

///|
pub fn publication_row_limit_host(v : PublicationRowLimit) -> @policy.Ceiling? {
  v.host
}

///|
pub fn publication_row_limit_maximum(v : PublicationRowLimit) -> Int64? {
  v.maximum
}

///|
pub fn publication_row_limit_program_count(v : PublicationRowLimit) -> Int32 {
  v.count
}

///|
pub fn publication_row_limit_program_at(
  v : PublicationRowLimit,
  index : Int32,
) -> PublicationRowCandidate? {
  if index < 0 || index >= v.count {
    None
  } else {
    Some(v.owner.rows[v.first + index])
  }
}

///|
pub fn publication_row_limit_work(v : PublicationRowLimit) -> Int32 {
  v.work
}
