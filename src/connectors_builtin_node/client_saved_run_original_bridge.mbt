///|
pub type ClientNodeSavedRunRowReply = Result[
  @publication_host.ClientJournalPhysicalRow?,
  Int,
]

///|
pub type ClientNodeSavedRunRowRead = (
  String,
  String,
  (String, Double, Double, Bytes) -> ClientNodeSavedRunRowReply,
  ClientNodeSavedRunRowReply,
) -> ClientNodeSavedRunRowReply

///|
/// Observe the existing saved original through one paid physical Read. Run
/// inspection comes from the installed Common validator for this exact owner.
#export_name("clientReadJournalSavedRunOriginal")
pub fn client_read_journal_saved_run_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  physical_read : ClientNodeSavedRunRowRead,
  inspect_run : (@publication_host.ClientJournalPhysicalRow) -> Result[
    @publication_host.ClientRunJournalInspection,
    Int,
  ],
  current : () -> Bool,
) -> Result[@publication_host.ClientSavedSubmissionSnapshot, Int] {
  if !current() {
    return Err(1)
  }
  let read = (namespace_name, key) => {
    physical_read(
      namespace_name,
      key,
      (actual, low, high, body) => {
        guard actual == key &&
          client_journal_read_stamp_word(low) is Some(low) &&
          client_journal_read_stamp_word(high) is Some(high) else {
          return Err(2)
        }
        let revision = @publication_host.client_journal_physical_join_word64({
          low,
          high,
        }).reinterpret_as_int64()
        if revision < 0L {
          Err(2)
        } else {
          Ok(Some({ key: actual, revision, body, }))
        }
      },
      Ok(None),
    )
  }
  let snapshot = match
    @publication_host.read_client_saved_run_reference(
      namespace_id,
      authority_scope_cid,
      definition_cid,
      read,
      inspect_run,
      2,
      confirm_original_locator=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    @publication_host.confirm_client_saved_submission_cancellation(
      snapshot, read, 2,
    ) {
    Ok(true) => ()
    Ok(false) => return Err(2)
    Err(issue) => return Err(issue)
  }
  if !current() {
    return Err(1)
  }
  Ok(snapshot)
}
