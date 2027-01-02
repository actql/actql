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
    @host.SubmittedJournalStateManifest(bytes, _, _, _, _) => bytes
    @host.SubmittedJournalRetained(_, _, _, _) => return None
  }
  // Pinned Native constructors: UTF16 builder doubles from one; any tree
  // collection's contiguous backing is bounded independently by node count.
  let mut capacity = 1L
  // The nested request, reference and admission keep their fixed codecs.
  while capacity < Int64::max(8192L, bytes.to_int64()) {
    capacity *= 2L
  }
  guard @resources.managed_text_reference_placement(
      capacity,
      reference_slots=12L + 3L * Int32::max(nodes, 32).to_int64(),
    )
    is Some(raw) else {
    return None
  }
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
  guard self.journal_body_copy_working(bytes, false) is Some(working) else {
    return Err(CustodyLost)
  }
  self.prepare_submitted_working(working)
}

///|
// Both callers charge the owned copy and its header. The Native C copy adds
// its terminator to the physical span. The JS binding copies into JS memory.
fn NativeLocalJournalReadQueries::journal_body_copy_working(
  self : NativeLocalJournalReadQueries,
  body_bytes : Int64,
  logical_terminator : Bool,
) -> (Int64, Int64, Int64)? {
  let terminator = if logical_terminator { 1L } else { 0L }
  if !@resources.has_managed_allocator_placement() {
    guard @execution.checked_preparation_add_product(body_bytes, terminator, 1L)
      is Some(wire_bytes) &&
      @execution.preparation_representation_cost({
        record_headers: 1L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: wire_bytes,
      })
      is Some(retained) &&
      @execution.checked_preparation_add_product(0L, retained, 2L)
      is Some(execution) else {
      return None
    }
    return Some((retained, execution, 0L))
  }
  guard self.original.read.physical_copy_buffer_extent(body_bytes)
    is Some(physical) else {
    return None
  }
  guard @execution.checked_preparation_add_product(
      physical - 1L,
      terminator,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(0L, retained, 2L)
    is Some(execution) else {
    return None
  }
  Some((retained, execution, physical))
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
  self
  .prepare_submitted_working(working)
  .map(_ => {
    if stage is @host.SubmittedJournalStateManifest(_, _, _, _, _) {
      self.original.retain_metadata_total(
        self.original.metadata_retained() + working.0,
      )
    }
  })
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
      self.original.metadata_retained(),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      working.1,
      self.original.metadata_retained(),
      1L,
    )
    is Some(execution) else {
    return Err(CustodyLost)
  }
  match
    self.original.host.prepare_domain_original_read_construction_outcome(
      self.original.read,
      retained,
      execution,
      working.2,
      optional_limit=self.optional_placement,
    ) {
    Ok(None) => Ok(())
    Ok(Some(_)) => Err(CustodyLost)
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
        self.original.metadata_retained(),
        working.0,
        1L,
      )
      is Some(total) else {
      return Err(CustodyLost)
    }
    self.original.retain_metadata_total(total)
    return Ok(())
  }
  self.prepare_submitted_working(working)
}
