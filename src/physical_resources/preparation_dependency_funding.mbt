///|
/// The original borrowed Run body whose reservation backs dependent work.
/// This adds no borrower, Ledger or retirement responsibility.
struct PreparationDependencyFunding[P] {
  holder : PreparationBodyBorrow[P]
  body : P
}

///|
pub fn[P] preparation_dependency_funding(
  holder : PreparationBodyBorrow[P],
  body : P,
) -> PreparationDependencyFunding[P] {
  { holder, body, }
}

///|
/// Retained results coexist with everything already held. Execution is the
/// high-water mark of the existing reservation and the next synchronous
/// extent, including its live retained inputs.
pub fn[P] PreparationDependencyFunding::reserve(
  self : PreparationDependencyFunding[P],
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Result[Unit, PreparationCapacityIssue] {
  guard retained_bytes >= 0L && execution_bytes >= 0L else {
    return Err(InvalidExtent)
  }
  let (retained, execution) = match
    preparation_body_borrow_reserved_extents(self.holder) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @preparation_counts.checked_nonnegative_add_product(
      retained, retained_bytes, 1L,
    )
    is Some(next_retained) &&
    @preparation_counts.checked_nonnegative_add_product(
      retained, execution_bytes, 1L,
    )
    is Some(next_execution) else {
    return Err(InvalidExtent)
  }
  reserve_preparation_publication_phase(
    self.holder,
    self.body,
    next_retained,
    Int64::max(execution, next_execution),
  )
}
