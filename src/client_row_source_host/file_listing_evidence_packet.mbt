///|
/// A synchronous loan of the original completed listing's parent and pages.
/// Returning from the recipient revokes the loan and detaches its backing.
pub struct RowListingEvidenceLoan {
  priv mut backing : RowListingEvidenceLoanBacking?
}

///|
priv struct RowListingEvidenceLoanBacking {
  capture : RowSourceCapture
  physical : RowPhysical
  parent : @publication.RunEvidenceValue
  pages : Array[@publication.RunEvidenceValue]
}

///|
pub fn row_listing_evidence_loan_original(
  loan : RowListingEvidenceLoan,
  source : @query.CapturedInputSource,
) -> (@publication.RunEvidenceValue, Int)? {
  guard loan.backing is Some(backing) &&
    row_listing_evidence_packet_current(backing.capture, backing.physical) &&
    row_capture_source(backing.capture) is Ok(original) &&
    physical_equal(original, source) else {
    return None
  }
  Some((backing.parent, backing.pages.length()))
}

///|
pub fn row_listing_evidence_loan_page(
  loan : RowListingEvidenceLoan,
  index : Int,
) -> @publication.RunEvidenceValue? {
  guard loan.backing is Some(backing) &&
    row_listing_evidence_packet_current(backing.capture, backing.physical) else {
    return None
  }
  backing.pages.get(index)
}

///|
fn row_listing_evidence_packet_current(
  capture : RowSourceCapture,
  physical : RowPhysical,
) -> Bool {
  row_run_listing_reports_borrowed(capture.run) &&
  row_capture_source(capture) is Ok(_) &&
  row_listing_encoding_reservation_live(physical) &&
  capture.run.physical is Some(original) &&
  physical_equal(original, physical)
}

///|
fn row_listing_evidence_capacity(
  inventory : @publication.FileListingReportPageInventory,
) -> @execution.ExecutionCapacity? {
  @execution.preparation_execution_capacity({
    retained: {
      record_headers: inventory.retained.record_headers,
      reference_slots: inventory.retained.reference_slots,
      scalar_words: inventory.retained.scalar_words,
      owned_utf16_units: inventory.retained_utf16_units,
      owned_wire_bytes: 0L,
    },
    workspace: {
      record_headers: inventory.workspace.record_headers,
      reference_slots: inventory.workspace.reference_slots,
      scalar_words: inventory.workspace.scalar_words,
      owned_utf16_units: inventory.workspace_utf16_units,
      owned_wire_bytes: inventory.workspace_wire_bytes,
    },
    retained_nodes: 0L,
    retained_bytes: 0L,
    workspace_nodes: 0L,
    workspace_bytes: 0L,
  })
}

///|
fn row_listing_evidence_packet_issue(
  issue : @publication.FileListingReportPageIssue[RowHostIssue],
) -> RowHostIssue {
  match issue {
    ReportPageFunding(issue) => issue
    ReportPageEvidence(issue) => SourceEvidence(Evidence(issue))
  }
}

///|
// Entered only while the exact report array is borrowed from its completed
// capture. The recipient may inspect these same sealed pages synchronously;
// any retained recipient references must use that recipient's own funding.
fn issue_row_listing_evidence_packet(
  capture : RowSourceCapture,
  physical : RowPhysical,
  fields : @publication.CompletedSourceObservationBody,
  rows : Array[@publication.CompletedFileListingReportRow],
  receive : (RowListingEvidenceLoan) -> Result[Unit, RowHostIssue],
) -> Result[@publication.RunEvidenceValue, RowHostIssue] {
  match @publication.try_seal_completed_file_listing_inline(fields, rows) {
    Ok(Some(value)) => return Ok(value)
    Err(issue) => return Err(SourceEvidence(Evidence(issue)))
    Ok(None) => ()
  }
  if rows.is_empty() {
    return Err(SourceEvidence(Evidence(RunEvidenceEncoding)))
  }
  let (base_r, base_e) = match
    row_reservation_with_remainder(physical, 0L, 0L) {
    Err(issue) => return Err(issue)
    Ok(amounts) => amounts
  }
  // Each page is nonempty. The parent format cannot refer to more than
  // its complete document node limit; a wider Source gains no new policy.
  let page_limit = Int::min(rows.length(), 256)
  guard @execution.preparation_array_representation(
      1L,
      page_limit.to_int64(),
      true,
    )
    is Some(array) &&
    @execution.preparation_representation_cost({
      ..array,
      // Funding and lending closures, scalar state cells, current/return
      // carriers, and the single loan liveness cell.
      record_headers: array.record_headers + 16L,
      reference_slots: array.reference_slots + 24L,
      scalar_words: array.scalar_words + 12L,
    })
    is Some(initial) else {
    return Err(Physical(InvalidLimits))
  }
  match grow_row_reservation_remainder(physical, initial, initial) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard row_listing_evidence_packet_current(capture, physical) else {
    return Err(SourceEvidence(ObservationUnavailable))
  }
  let pages : Array[@publication.RunEvidenceValue] = []
  let mut retained = initial
  let mut peak = initial
  let fund = inventory => {
    guard row_listing_evidence_packet_current(capture, physical) else {
      return Err(SourceEvidence(ObservationUnavailable))
    }
    guard row_listing_evidence_capacity(inventory) is Some(capacity) &&
      @execution.checked_preparation_add_product(
        retained,
        @execution.execution_capacity_execution_bytes(capacity),
        1L,
      )
      is Some(demand) else {
      return Err(Physical(InvalidLimits))
    }
    let added = @execution.execution_capacity_retained_bytes(capacity)
    let next_peak = Int64::max(peak, demand)
    // Each invocation owns only one active construction. Earlier pages
    // stay retained while the phase workspace contributes to this peak.
    match grow_row_reservation_remainder(physical, added, next_peak - peak) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    retained += added
    peak = next_peak
    guard row_listing_evidence_packet_current(capture, physical) else {
      return Err(SourceEvidence(ObservationUnavailable))
    }
    Ok(())
  }
  let mut first = 0
  while first < rows.length() {
    if pages.length() == page_limit {
      return Err(SourceEvidence(Evidence(RunEvidenceEncoding)))
    }
    match
      @publication.issue_next_completed_file_listing_report_page(
        fields,
        pages.length(),
        first,
        rows,
        (_, inventory) => fund(inventory),
      ) {
      Err(issue) => return Err(row_listing_evidence_packet_issue(issue))
      Ok((next, page)) => {
        pages.push(page)
        first = next
      }
    }
  }
  let parent = match
    @publication.issue_completed_file_listing_paged_observation(
      fields,
      rows.length(),
      pages,
      fund,
    ) {
    Err(issue) => return Err(row_listing_evidence_packet_issue(issue))
    Ok(value) => value
  }
  let loan : RowListingEvidenceLoan = {
    backing: Some({ capture, physical, parent, pages, }),
  }
  let result = receive(loan)
  loan.backing = None
  match result {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard row_listing_evidence_packet_current(capture, physical) else {
    return Err(SourceEvidence(ObservationUnavailable))
  }
  let (current_r, current_e) = match
    row_reservation_with_remainder(physical, 0L, 0L) {
    Err(issue) => return Err(issue)
    Ok(amounts) => amounts
  }
  if current_r != base_r + retained || current_e != base_e + peak {
    return Err(Physical(InvalidCharge))
  }
  // Both the constructors and the recipient returned. Keep the packet's
  // retention debit through the original close and return proven scratch.
  @resources.reduce_execution_reservation_capacity(
    physical.ledger,
    physical.reservation,
    current_r,
    base_e + retained,
  )
  .map_err(issue => Physical(issue))
  .map(_ => parent)
}
