///|
// The Common quote owns logical decoder construction. The Native allocator
// separately needs the largest contiguous allocation for this stage.
fn journal_submitted_decode_working(
  stage : @host.ClientSubmittedJournalConstruction,
) -> (Int64, Int64, Int64)? {
  guard @host.client_submitted_journal_decode_construction(stage)
    is Some((retained, execution, nodes)) else {
    return None
  }
  let bytes = match stage {
    @host.SubmittedJournalParse(bytes) => bytes
    @host.SubmittedJournalIntent(bytes, _, _, _) => bytes
    @host.SubmittedJournalCanonical(bytes, _, _, _) => bytes
    @host.SubmittedJournalRetained(_, _, _, _) => return None
  }
  // Pinned Native constructors: UTF16 builder doubles from one; any tree
  // collection's contiguous backing is bounded independently by node count.
  let (header, unit, terminator, array_header, pointer) = @bootstrap.native_managed_value_layout()
  if header <= 0L || unit != 2L || terminator != unit || pointer <= 0L {
    return None
  }
  let mut capacity = 1L
  // The nested request, reference and admission keep their fixed codecs.
  while capacity < Int64::max(8192L, bytes.to_int64()) {
    capacity *= 2L
  }
  let raw = Int64::max(
    header + (capacity + 1L) * unit,
    array_header + (12L + 3L * Int32::max(nodes, 32).to_int64()) * pointer,
  )
  Some((retained, execution, raw))
}

///|
fn NativeLocalJournalReadQueries::prepare_submitted_copy(
  self : NativeLocalJournalReadQueries,
  bytes : Int64,
) -> Result[Unit, @host.ClientJournalDecodingIssue] {
  if bytes <= 0L || bytes >= 2147483519L {
    return Err(CustodyLost)
  }
  let (header, _, _, _, _) = @bootstrap.native_managed_value_layout()
  self.prepare_submitted_working(
    (header + bytes, 2L * (header + bytes), header + bytes + 1L),
  )
}

///|
fn NativeLocalJournalReadQueries::prepare_submitted_decode(
  self : NativeLocalJournalReadQueries,
  stage : @host.ClientSubmittedJournalConstruction,
) -> Result[Unit, @host.ClientJournalDecodingIssue] {
  // The Native Read interval owns the physical scratch until its existing
  // return. This handoff constructs nothing and does not resize that arena.
  if stage is @host.SubmittedJournalRetained(_, _, _, _) {
    return Ok(())
  }
  guard journal_submitted_decode_working(stage) is Some(working) else {
    return Err(CustodyLost)
  }
  self.prepare_submitted_working(working)
}

///|
fn NativeLocalJournalReadQueries::prepare_submitted_working(
  self : NativeLocalJournalReadQueries,
  working : (Int64, Int64, Int64),
) -> Result[Unit, @host.ClientJournalDecodingIssue] {
  if self.failure is Some(_) ||
    self.original.interrupted ||
    !(self.original.active_phase is Some(@arena.HostRead)) {
    return Err(CustodyLost)
  }
  // The metadata constructor may already have returned originals retained by
  // this SAME Read. A later row/copy peak must coexist with them; the host's
  // max-of-peaks backing is not a credit for previous retained allocation.
  guard @execution.checked_preparation_add_product(
      working.0,
      self.original.metadata_retained,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      working.1,
      self.original.metadata_retained,
      1L,
    )
    is Some(execution) else {
    return Err(CustodyLost)
  }
  match
    self.original.host.prepare_domain_original_read_construction(
      self.original.read,
      retained,
      execution,
      working.2,
    ) {
    Ok(_) => Ok(())
    Err(issue) => {
      self.failure = Some(OriginalResources(@arena.Read(issue)))
      Err(CustodyLost)
    }
  }
}

///|
// The Run row has a distinct closed outer shape. Reuse only the same physical
// constructor recipes, not the submitted row's smaller 16-node/2-depth quote.
fn NativeLocalJournalReadQueries::prepare_run_decode(
  self : NativeLocalJournalReadQueries,
  stage : @host.ClientRunJournalConstruction,
) -> Result[Unit, @host.ClientJournalDecodingIssue] {
  guard journal_run_decode_working(stage) is Some(working) else {
    return Err(CustodyLost)
  }
  if stage is @host.RunJournalRetained(_, _, _, _) {
    // The invocation wrapper accepts this exact handoff once, only after its
    // canonical reservation and successful codec equality. Never grant or
    // prepare here: merely carry the already-funded output into later peaks.
    if self.failure is Some(_) ||
      self.original.interrupted ||
      !(self.original.active_phase is Some(@arena.HostRead)) {
      return Err(CustodyLost)
    }
    guard @execution.checked_preparation_add_product(
        self.original.metadata_retained,
        working.0,
        1L,
      )
      is Some(total) else {
      return Err(CustodyLost)
    }
    self.original.metadata_retained = total
    return Ok(())
  }
  self.prepare_submitted_working(working)
}
