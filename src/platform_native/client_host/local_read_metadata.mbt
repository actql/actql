///|
/// Metadata retained by one use of the original Read. A suspended owner can
/// keep its extent while another Read borrows the same physical resources.
pub struct NativeLocalReadMetadata {
  priv mut retained : Int64
}

///|
fn NativeLocalJournalOriginalResources::metadata_retained(self : Self) -> Int64 {
  self.metadata_owners
  .iter()
  .fold(init=self.host_metadata_retained, (total, owner) => {
    total + owner.retained
  })
}

///|
fn NativeLocalJournalOriginalResources::retain_metadata_total(
  self : Self,
  total : Int64,
) -> Unit {
  // Constructors quote a cumulative extent against all simultaneously live owners.
  // Charge its increment to the owner that admitted this construction.
  let increment = total - self.metadata_retained()
  if increment <= 0L {
    return
  }
  match self.metadata_read {
    Some(owner) => owner.retained += increment
    None => self.host_metadata_retained += increment
  }
}

///|
fn NativeLocalJournalOriginalResources::lend_metadata(
  self : Self,
) -> NativeLocalReadMetadata {
  let owner = NativeLocalReadMetadata::{ retained: 0L, }
  self.metadata_owners.push(owner)
  owner
}

///|
fn NativeLocalJournalOriginalResources::use_metadata(
  self : Self,
  owner : NativeLocalReadMetadata,
) -> Bool {
  if self.metadata_read is Some(_) ||
    !self.metadata_owners
    .iter()
    .any(candidate => physical_equal(candidate, owner)) {
    return false
  }
  self.metadata_read = Some(owner)
  true
}

///|
fn NativeLocalJournalOriginalResources::return_metadata(
  self : Self,
  owner : NativeLocalReadMetadata,
) -> Bool {
  if self.metadata_read is Some(active) && physical_equal(active, owner) {
    return false
  }
  match
    self.metadata_owners.search_by(candidate => physical_equal(candidate, owner)) {
    None => false
    Some(index) => {
      ignore(self.metadata_owners.remove(index))
      true
    }
  }
}

///|
pub fn NativeLocalJournalCapture::lend_original_read_metadata(
  self : Self,
) -> NativeLocalReadMetadata? {
  guard !self.closing && self.original_resources is Some(original) else {
    return None
  }
  Some(original.lend_metadata())
}

///|
pub fn NativeLocalJournalCapture::return_original_read_metadata(
  self : Self,
  owner : NativeLocalReadMetadata,
) -> Bool {
  self.original_resources is Some(original) && original.return_metadata(owner)
}

///|
/// Grow beside the current working peak. Keep only the new frame in the
/// original metadata prefix so later, larger Read peaks also include it.
pub fn NativeLocalJournalCapture::retain_original_read_frame(
  self : Self,
  read : @arena.InstalledArenaOriginalRead,
  bytes : Int64,
) -> Result[Unit, @arena.InstalledArenaOriginalReadIssue] {
  guard !self.closing &&
    self.original_resources is Some(original) &&
    physical_equal(original.read, read) else {
    return Err(Read(@resources.ChangedOriginalState))
  }
  original.retain_read_frame(bytes)
}

///|
fn NativeLocalJournalOriginalResources::retain_read_frame(
  original : Self,
  bytes : Int64,
) -> Result[Unit, @arena.InstalledArenaOriginalReadIssue] {
  guard !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) &&
    @execution.checked_preparation_add_product(
      original.metadata_retained(),
      bytes,
      1L,
    )
    is Some(total) else {
    return Err(Read(@resources.ChangedOriginalState))
  }
  original.host
  .prepare_domain_original_read_retained_construction(
    original.read,
    bytes,
    bytes,
    bytes,
    optional_limit=true,
  )
  .map(_ => original.retain_metadata_total(total))
}

///|
// The cached Run owns the decoded value until its existing retirement edge.
// Once detached, the original Read retains the loan through all overlapping
// Journal callbacks that can still borrow the old row.
priv struct NativeLocalRunDecodeLoan {
  original : NativeLocalJournalOriginalResources
  metadata : NativeLocalReadMetadata
}

///|
fn NativeLocalRunDecodeLoan::retire(self : Self) -> Unit {
  self.original.retired_run_decodes.push(self.metadata)
}

///|
fn NativeLocalJournalOriginalResources::finish_run_decode_callback(
  self : Self,
  returned : Bool,
  journal : NativeClientRunJournal,
) -> Bool {
  self.journal_callbacks -= 1
  self.return_retired_run_decodes(returned, journal)
}

///|
fn NativeLocalJournalOriginalResources::return_retired_run_decodes(
  self : Self,
  returned : Bool,
  journal : NativeClientRunJournal,
) -> Bool {
  if !returned {
    self.run_decode_return_unconfirmed = true
  }
  if self.journal_callbacks > 0 ||
    journal.transaction_active ||
    self.run_decode_return_unconfirmed {
    return true
  }
  while self.retired_run_decodes.length() > 0 {
    let index = self.retired_run_decodes.length() - 1
    let owner = self.retired_run_decodes[index]
    if !self.return_metadata(owner) {
      self.run_decode_return_unconfirmed = true
      return false
    }
    ignore(self.retired_run_decodes.pop())
  }
  true
}

///|
// Existing parent and child reservations already cover these same objects.
// Move the owned increment without quoting the Run again.
fn NativeLocalRunDecodeLoan::transfer_to_parent(self : Self) -> Bool {
  let original = self.original
  guard !original.interrupted &&
    original.active_phase is Some(@arena.HostRead) &&
    original.metadata_owners.any(owner => physical_equal(owner, self.metadata)) &&
    !(original.metadata_read is Some(active) &&
    physical_equal(active, self.metadata)) else {
    return false
  }
  let total = original.metadata_retained()
  self.metadata.retained = 0L
  original.retain_metadata_total(total)
  true
}

///|
// The Run and its companion use one loan. Other metadata, including the
// checked adoption material and proofs built by the caller, stays on its owner.
fn NativeLocalJournalOriginalResources::lend_run_decode(
  self : Self,
  decode : () -> Result[NativeClientRunRecord, NativeClientRunJournalIssue],
) -> Result[
  (NativeClientRunRecord, NativeLocalRunDecodeLoan),
  NativeClientRunJournalIssue,
] {
  guard self.journal_callbacks > 0 &&
    !self.interrupted &&
    self.active_phase is Some(@arena.HostRead) else {
    return Err(CustodyLost)
  }
  let owner : NativeLocalRunDecodeLoan = {
    original: self,
    metadata: self.lend_metadata(),
  }
  let parent = self.metadata_read
  self.metadata_read = None
  defer {
    self.metadata_read = parent
  }
  let result = if self.use_metadata(owner.metadata) {
    decode()
  } else {
    Err(CustodyLost)
  }
  match result {
    Ok(record) => Ok((record, owner))
    Err(issue) => {
      owner.retire()
      Err(issue)
    }
  }
}
