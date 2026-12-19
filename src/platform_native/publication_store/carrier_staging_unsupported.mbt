///|
type NativeCarrierSnapshotStage

///|
pub fn Store::prepare_carrier_snapshot_stage(
  _ : Self,
  _ : @publication.PublicationContract,
  _ : Int32,
  _ : Int32,
) -> Result[NativeCarrierSnapshotStage, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeCarrierSnapshotStage::open(
  _ : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeCarrierSnapshotStage::append(
  _ : Self,
  _ : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeCarrierSnapshotStage::seal(
  _ : Self,
  _ : String,
  _ : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeCarrierSnapshotStage::available(_ : Self) -> Bool {
  false
}

///|
pub fn NativeCarrierSnapshotStage::release_confirmed(_ : Self) -> Bool {
  false
}

///|
pub fn NativeCarrierSnapshotStage::open_reader(
  _ : Self,
) -> Result[
  @retained_file.NativeRetainedTaskReader,
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeCarrierSnapshotStage::release(
  _ : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}
