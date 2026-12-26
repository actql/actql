///|
/// Reuse the complete bounded validator with the original completed evidence
/// and admitted physical Store contracts. The view permits one validation only;
/// equal-looking later inputs cannot replace it or restart its logical work.
/// This does not inspect a Store, grant publisher access or acknowledge a Run.
pub fn PublicationCommitPreparation::begin_observed_commit(
  preparation : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  stored_request : PublicationContract,
  stored_attempt : PublicationContract,
  stored_index : PublicationContract,
) -> Result[Unit, PublicationCommitIssue] {
  let inputs = match preparation.read_view_inputs(view) {
    Ok(inputs) => inputs
    Err(issue) => return Err(issue)
  }
  if view.observed is Some(_) {
    return Err(CommitEncoding)
  }
  if stored_request.identity != inputs.request.identity {
    return Err(CommitReferenceMismatch("stored_request"))
  }
  let remaining = preparation.max_workspace - preparation.live
  if remaining < 12 {
    return Err(CommitEncoding)
  }
  if preparation.checked_effectful_receipt is Some(_) && remaining < 13 {
    return Err(CommitEncoding)
  }
  let child = new_publication_commit_preparation(
    {
      ..inputs,
      origin: BorrowedInputs,
      request: stored_request,
      attempt: stored_attempt,
      index_entry: stored_index,
    },
    remaining,
  )
  child.checked_effectful_receipt = preparation.checked_effectful_receipt
  if child.checked_effectful_receipt is Some(_) {
    child.live += 1
    child.peak = child.live
  }

  // A stored read or an owned Plan may observe the exact three immutable
  // contracts its completed view just fully validated. Both own private copied
  // inventories. General borrowed arrays, copied contracts and changed
  // observations still take the complete validator above. Physical reads,
  // current checks, the observed child and separate cleanup remain unchanged.
  let stored_inputs = match inputs.origin {
    StoredInputs(_) | OwnedInputs => true
    BorrowedInputs => false
  }
  if stored_inputs &&
    physical_equal(stored_request, inputs.request) &&
    physical_equal(stored_attempt, inputs.attempt) &&
    physical_equal(stored_index, inputs.index_entry) {
    child.phase = OriginalStored
  }
  view.observed = Some(child)
  preparation.peak = Int32::max(preparation.peak, preparation.live + child.peak)
  Ok(())
}

///|
/// The caller charges returned work to the same original invocation limit and
/// retains physical input/output loans. No new work budget is issued here.
pub fn PublicationCommitPreparation::advance_observed_commit(
  preparation : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  quantum : Int32,
) -> Result[(Bool, Int32), PublicationCommitIssue] {
  match preparation.read_view_inputs(view) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard view.observed is Some(child) else { return Err(CommitEncoding) }
  let result = child.advance(quantum)
  preparation.peak = Int32::max(preparation.peak, preparation.live + child.peak)
  result
}

///|
/// Both terminal publication and a later Read validate the same committed
/// originals. Each phase has its own ceiling and stops on actual completion.
/// These bounds neither enlarge the stored wire nor grant another Read.
pub const STORED_READ_VALIDATION_ROUNDS : Int32 = 250000

///|
pub const STORED_READ_VALIDATION_QUANTUM : Int32 = 256

///|
/// Bounded progress of a stored publication's two immutable checks.
pub(all) enum PublicationStoredReadProgress {
  StoredReadPending(PublicationCommitReadView?, Int32)
  StoredReadAwaitingCurrent(PublicationCommitReadView)
  StoredReadRefused(PublicationCommitReadView?, Bool, Bool)
}

///|
/// Drive both existing validators without a physical supplier. The caller
/// still owns current authorization, observed Store rows and cleanup. Retain
/// the actual view on refusal if its borrow was already issued.
pub fn PublicationCommitPreparation::advance_stored_read(
  owner : PublicationCommitPreparation,
  original_view : PublicationCommitReadView?,
  remaining : Int32,
  per_phase : Int32,
) -> PublicationStoredReadProgress {
  if remaining <= 0 || remaining > per_phase {
    return StoredReadRefused(
      original_view,
      original_view is Some({ observed: Some(_), .. }),
      true,
    )
  }
  let mut view = original_view
  let mut steps = remaining
  // Eight existing 256-operation slices fit in one turn. Large originals
  // still yield with the same per-phase work ceiling.
  for _ in 0..<8 {
    let result = match view {
      None => owner.advance(STORED_READ_VALIDATION_QUANTUM)
      Some(original) =>
        owner.advance_observed_commit(original, STORED_READ_VALIDATION_QUANTUM)
    }
    match result {
      Err(_) =>
        return StoredReadRefused(
          view,
          view is Some({ observed: Some(_), .. }),
          false,
        )
      Ok((false, _)) => {
        if steps <= 1 {
          return StoredReadRefused(view, view is Some(_), true)
        }
        steps -= 1
      }
      Ok((true, _)) =>
        match view {
          Some(original) => return StoredReadAwaitingCurrent(original)
          None => {
            guard owner.finish_view() is Ok(original) else {
              return StoredReadRefused(None, false, false)
            }
            guard owner.read_view_inputs(original) is Ok(inputs) &&
              owner.begin_observed_commit(
                original,
                inputs.request,
                inputs.attempt,
                inputs.index_entry,
              )
              is Ok(_) else {
              return StoredReadRefused(Some(original), false, false)
            }
            view = Some(original)
            steps = per_phase
          }
        }
    }
  }
  StoredReadPending(view, steps)
}

///|
/// Return the actually stored index after complete original-chain validation.
/// Different attempt/time is allowed by the existing committed-content rule;
/// the candidate is never re-issued or substituted for this stored contract.
/// Current six physical facts/publisher authority and durable ACK remain separate.
pub fn PublicationCommitPreparation::finish_observed_commit(
  preparation : PublicationCommitPreparation,
  view : PublicationCommitReadView,
) -> Result[PublicationContract, PublicationCommitIssue] {
  let original = match preparation.read_view_inputs(view) {
    Ok(inputs) => inputs
    Err(issue) => return Err(issue)
  }
  guard view.observed is Some(child) &&
    !child.closed &&
    child.phase is Done &&
    child.inputs is Some(stored) else {
    return Err(CommitEncoding)
  }
  if !public_index_same_committed_content(
      stored.index_entry,
      original.index_entry,
    ) {
    return Err(CommitReferenceMismatch("stored_index"))
  }
  Ok(stored.index_entry)
}

///|
/// Retire only the same stored-chain borrow after physical loan/output cleanup.
/// Cancellation prevents reads but does not itself prove that physical cleanup
/// completed. The original view remains held until release_view succeeds.
pub fn PublicationCommitPreparation::release_observed_commit(
  preparation : PublicationCommitPreparation,
  view : PublicationCommitReadView,
) -> Result[Unit, PublicationCommitIssue] {
  guard preparation.view is Some(original) &&
    physical_equal(original, view) &&
    !view.released &&
    view.owner is Some(owner) &&
    physical_equal(owner, preparation) &&
    view.observed is Some(child) else {
    return Err(CommitEncoding)
  }
  child.cancel()
  Ok(())
}
