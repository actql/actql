///|
priv struct NativeModelReadScratch {
  original : NativeLocalJournalOriginalResources
  mut call : @model.ModelPhysicalCall?
  mut bytes : Int64
}

///|
fn NativeLocalJournalCapture::fund_model_read_scratch(
  self : Self,
  scratch : Int64,
  proof : Int64,
  contiguous : Int64,
) -> Result[NativeModelReadScratch, NativeClientModelHttpIssue] {
  guard self.original_resources is Some(original) else {
    return Err(Original(OriginalResourceScopePending))
  }
  let placement = @resources.managed_record_placement(2L, 1L)
  guard @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 2L,
      scalar_words: 1L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(control) &&
    @execution.checked_preparation_add_product(scratch, control, 1L)
    is Some(bytes) else {
    return Err(Original(ConfigurationLimit))
  }
  self
  .fund_model_read_scratch_bytes(
    original,
    bytes,
    proof,
    Int64::max(contiguous, placement),
  )
  .map(_ => NativeModelReadScratch::{ original, call: None, bytes, })
}

///|
fn NativeLocalJournalCapture::fund_model_read_scratch_bytes(
  self : Self,
  original : NativeLocalJournalOriginalResources,
  bytes : Int64,
  proof : Int64,
  contiguous : Int64,
) -> Result[Unit, NativeClientModelHttpIssue] {
  guard self.original_resources is Some(current) &&
    physical_equal(current, original) &&
    !original.model_scratch_changing else {
    return Err(ForeignOriginal)
  }
  guard @execution.checked_preparation_add_product(
      original.model_scratch_live,
      bytes,
      1L,
    )
    is Some(live) else {
    return Err(Original(ConfigurationLimit))
  }
  original.model_scratch_changing = true
  defer {
    original.model_scratch_changing = false
  }
  self
  .check_original_read_lifetime()
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(_ => {
    original.host
    .prepare_domain_original_read_reusable_construction(
      original.read,
      live,
      proof,
      contiguous,
    )
    .map_err(issue => Original(OriginalResources(@arena.Read(issue))))
  })
  .map(_ => original.model_scratch_live = live)
}

///|
fn NativeModelReadScratch::grow(
  self : Self,
  capture : NativeLocalJournalCapture,
  bytes : Int64,
  contiguous : Int64,
) -> Result[Unit, NativeClientModelHttpIssue] {
  guard self.bytes > 0L &&
    @execution.checked_preparation_add_product(self.bytes, bytes, 1L)
    is Some(total) else {
    return Err(ForeignOriginal)
  }
  capture
  .fund_model_read_scratch_bytes(self.original, bytes, 0L, contiguous)
  .map(_ => self.bytes = total)
}

///|
fn NativeModelReadScratch::return_settled(
  self : Self,
  capture : NativeLocalJournalCapture,
  call : @model.ModelPhysicalCall,
) -> Bool {
  guard capture.original_resources is Some(original) &&
    physical_equal(original, self.original) &&
    !original.model_scratch_changing &&
    self.bytes > 0L &&
    self.bytes <= original.model_scratch_live &&
    self.call is Some(bound) &&
    physical_equal(bound, call) &&
    @model.model_physical_call_settled_and_retired(call) else {
    return false
  }
  original.model_scratch_live -= self.bytes
  self.bytes = 0L
  self.call = None
  true
}
