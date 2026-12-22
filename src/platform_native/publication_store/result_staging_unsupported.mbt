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
pub fn Store::defer_unconfirmed_publication_cleanup(
  _ : Self,
  _ : Array[String],
  _ : String,
) -> Bool {
  false
}

///|
pub fn Store::begin_result_staging(
  _ : Self,
  _ : @publication.PublicationContract,
  _ : @publication.PublicationContract,
  _ : String,
  _ : String,
  _ : Int64,
  _ : @run_host.PublicationOutputExport,
) -> Result[NativeStagedResult, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn[Issue] NativeStagedResult::append_exported(
  _ : Self,
  _ : () -> Int32,
  _ : (Int32) -> Result[Unit, Issue],
) -> Result[Result[Bool, Issue], NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeStagedResult::seal(
  _ : Self,
  _ : @payload.PublicationPayloadRequest,
  _ : Int32,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeStagedResult::cancel(
  _ : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::pending_result_writer_return(
  _ : Self,
  _ : String,
  _ : String,
) -> (() -> Bool)? {
  None
}
