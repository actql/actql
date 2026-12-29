///|
// The managed listing has one original response borrow and one final page.
// Transport, reference issuance and physical retirement stay with the caller.
pub struct NativeFileListingRows {
  priv run : @rows.RowRun
  priv responses : @rows.RowRunResponseBorrow
  priv mut phase : NativeFileListingRowsPhase
}

///|
priv enum NativeFileListingRowsPhase {
  AwaitPage
  DecodePage
  BeginCapture
  Capture
  Captured
}

///|
pub(all) enum NativeFileListingProgress {
  ListingPending
  ListingPageReturned
  ListingCaptured(@rows.RowSourceCapture)
}

///|
/// Retain the borrow before binding cleanup, including on a partial setup.
pub fn prepare_native_file_listing_rows(
  run : @rows.RowRun,
  limits : @rows.RowPageLimits,
  issuer : @admitted.ReferenceIssuer,
  borrow : () -> Result[@rows.RowRunResponseBorrow, @rows.RowHostIssue],
  retain : (@rows.RowRunResponseBorrow) -> Unit,
  stopped : () -> Bool,
) -> Result[NativeFileListingRows, @rows.RowHostIssue] {
  @rows.begin_row_run_with_page_limits(
    run,
    limits,
    limits.max_rows,
    reference_issuer=Some(issuer),
  )
  .bind(_ => borrow())
  .bind(responses => {
    retain(responses)
    @rows.bind_row_run_response_borrow_cleanup(responses, stopped).map(_ => {
      run,
      responses,
      phase: AwaitPage,
    })
  })
}

///|
/// Open the listing parser over the same cleanup-bound File RowRun borrow.
pub fn borrow_native_file_listing_rows(
  responses : @rows.RowRunResponseBorrow,
) -> Result[NativeFileListingRows, @rows.RowHostIssue] {
  @rows.row_run_response_original(responses).map(original => {
    let (run, _) = original
    { run, responses, phase: AwaitPage, }
  })
}

///|
pub fn NativeFileListingRows::begin_request(
  self : Self,
) -> Result[Unit, @rows.RowHostIssue] {
  @rows.begin_row_run_listing_request(self.run, None, 0L)
}

///|
pub fn NativeFileListingRows::begin_response(
  self : Self,
) -> Result[Unit, @rows.RowHostIssue] {
  @rows.begin_row_run_response_attempt(self.responses)
}

///|
pub fn NativeFileListingRows::charge(
  self : Self,
  physical : Bytes,
) -> Result[@rows.RowPageCharge, @rows.RowHostIssue] {
  @rows.charge_row_run_page(self.run, physical)
}

///|
/// The ticket describes the physical response. The projected page can be a
/// different wire, as when the Native document provider translates its rows.
pub fn NativeFileListingRows::begin_page(
  self : Self,
  charge : @rows.RowPageCharge,
  page : Bytes,
  elapsed : Int64,
) -> Result[Unit, @rows.RowHostIssue] {
  guard self.phase is AwaitPage else { return Err(InvalidState) }
  @rows.begin_charged_row_run_listing_page(self.run, charge, page, elapsed).map(_ => {
      self.phase = DecodePage
    },
  )
}

///|
/// Finish the accounted listing page and leave its original report ready for
/// the common Host's capture. The protocol does not hand off a RowCapture.
pub fn NativeFileListingRows::advance_page(
  self : Self,
  quantum : Int32,
  elapsed : Int64,
) -> Result[Bool, @rows.RowHostIssue] {
  guard self.phase is DecodePage else { return Err(InvalidState) }
  @rows.advance_row_run_listing_page(self.run, quantum, elapsed).bind(poll => {
    match poll {
      @rows.ListingPageContinue(_) => Ok(false)
      @rows.ListingPageComplete(..) =>
        @rows.finish_row_run(self.run).map(_ => {
          self.phase = BeginCapture
          true
        })
    }
  })
}

///|
/// Page return is separate from the next capture step. The physical provider
/// retires its own document and transport before advancing the capture.
pub fn NativeFileListingRows::advance(
  self : Self,
  quantum : Int32,
  elapsed : Int64,
) -> Result[NativeFileListingProgress, @rows.RowHostIssue] {
  match self.phase {
    DecodePage =>
      self
      .advance_page(quantum, elapsed)
      .map(done => if done { ListingPageReturned } else { ListingPending })
    BeginCapture =>
      @rows.begin_row_capture(self.run).map(_ => {
        self.phase = Capture
        ListingPending
      })
    Capture =>
      @rows.advance_row_capture(self.run, quantum).bind(result => {
        if result.0 {
          @rows.capture_row_run(self.run).map(capture => {
            self.phase = Captured
            ListingCaptured(capture)
          })
        } else {
          Ok(ListingPending)
        }
      })
    AwaitPage | Captured => Err(InvalidState)
  }
}

///|
/// The driver aliases the funded RowRun and response borrow. This quote
/// covers its own record, retained optional reference and phase.
pub fn native_file_listing_rows_inventory() -> @execution.PreparationRepresentationUnits {
  {
    record_headers: 2L,
    reference_slots: 3L,
    scalar_words: 2L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}
