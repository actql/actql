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
  self.original_resources is Some(original) &&
  !original.interrupted &&
  original.active_phase is None &&
  original.store_operation is None &&
  original.return_metadata(owner)
}
