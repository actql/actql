///|
type NativeStagedResult

///|
pub fn Store::note_result_publication_acknowledgement(
  _ : Self,
  _ : Array[String],
  _ : String,
) -> Unit {
  ()
}

///|
pub fn Store::begin_result_staging(
  _ : Self,
  _ : @publication.PublicationContract,
  _ : @publication.PublicationContract,
  _ : String,
  _ : String,
  _ : Int64,
) -> Result[NativeStagedResult, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeStagedResult::append(
  _ : Self,
  _ : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeStagedResult::seal(
  _ : Self,
  _ : @payload.PublicationPayloadRequest,
  _ : String,
  _ : Int32,
  _ : Int32,
  observe_bytes? : (Int32) -> Result[Unit, NativePublicationStoreIssue],
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  ignore(observe_bytes)
  Err(UnsupportedTarget)
}

///|
pub fn NativeStagedResult::cancel(
  _ : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}
