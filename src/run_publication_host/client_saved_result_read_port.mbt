///|
/// The Journal is already bound to the adopted Run.
pub(all) struct ClientSavedResultReadRequest {
  principal_id : String
  purpose : String
  result_name : String
  attempt_id : String
  format : String
  chunk_bytes : Int32
  max_output_bytes : Int64?
  limits : @publication.CommittedPublicationLimits
}

///|
pub(all) enum ClientSavedResultReadPlan[Mark] {
  ReadSavedResult(ClientSavedResultReadRequest, String)
  ObserveSavedResultWrite(Mark?, FixedArray[ClientJournalPhysicalMutation])
}

///|
pub(all) enum ClientSavedResultOriginal[Evidence] {
  SavedResultReadOriginal(ClientSavedResultAdmission[Evidence])
  SavedResultWriteOriginal(FixedArray[ClientJournalPhysicalRow?])
}

///|
pub type ClientSavedResultJournal[Mark, Evidence, Attempt, Cause] = ClientOperationJournal[
  ClientSavedResultReadPlan[Mark],
  ClientSavedResultOriginal[Evidence],
  Mark,
  Evidence,
  Attempt,
  Cause,
  ClientSavedResultReadIssue[Cause],
]

///|
pub(all) enum ClientSavedResultWritePhase {
  SavedResultStartWrite
  SavedResultTerminalWrite
}

///|
pub(all) enum ClientSavedResultReadIssue[Cause] {
  SavedResultInvalidChunkBound
  SavedResultUnavailable
  SavedResultAccessDenied
  SavedResultCancelled
  SavedResultOriginalMismatch
  SavedResultAttemptUnresolved
  SavedResultAttemptClosed
  SavedResultMaterialFailure(Cause)
  SavedResultMaterialReturnFailure(ClientSavedResultReadIssue[Cause]?, Cause)
  SavedResultSinkWriteFailure(Cause)
  SavedResultSinkFinishFailure(Cause)
  SavedResultClockFailure(Cause)
  SavedResultStorageFailure(Cause)
  SavedResultIssuanceFailure(@publication.DeliveryIssuanceIssue)
  SavedResultGrantUseFailure(@publication.FirstDeliveryGrantUseIssue)
  SavedResultProgressFailure(@publication.DeliverySinkProgressIssue)
  SavedResultCommitUnknown(ClientSavedResultWritePhase, String, Cause?)
  SavedResultCompletionUnrecorded(
    ClientSavedResultReadIssue[Cause],
    ClientSavedResultTerminalCleanup[SavedResultCompletion, Cause],
  )
  SavedResultFailureUnrecorded(
    ClientSavedResultReadIssue[Cause],
    ClientSavedResultReadIssue[Cause],
    ClientSavedResultFailureCleanup[Cause]?,
  )
  SavedResultExecutionFailure(Error)
}

///|
pub type ClientSavedResultFailureCleanup[Cause] = ClientSavedResultTerminalCleanup[
  Unit,
  Cause,
]

///|
/// Resume the original terminal write or its lookup.
pub struct ClientSavedResultTerminalCleanup[Value, Cause] {
  retry : async () -> Result[Value, ClientSavedResultReadIssue[Cause]]
}

///|
pub async fn[Value, Cause] ClientSavedResultTerminalCleanup::retry_write(
  self : Self[Value, Cause],
) -> Result[Value, ClientSavedResultReadIssue[Cause]] {
  (self.retry)()
}

///|
/// One owned, encoded chunk. Format headers and trailers may have zero rows.
pub(all) struct ClientSavedResultChunk {
  bytes : Bytes
  rows : Int64
}

///|
pub(all) struct ClientSavedResultMaterialLease[Cause] {
  read : async (Int64, Int32) -> Result[ClientSavedResultChunk?, Cause]
  release : async () -> Result[Unit, Cause]
}

///|
pub(all) struct ClientSavedResultMaterialPort[Evidence, Cause] {
  open : async (@publication.CommittedResultRead, String, Evidence) -> Result[
    ClientSavedResultMaterialLease[Cause],
    Cause,
  ]
}

///|
pub(all) struct ClientSavedResultSink[Cause] {
  write : async (Bytes) -> Result[
    Unit,
    (Cause, @publication.DeliverySinkFailureObservation),
  ]
  finish : async () -> Result[Unit, Cause]
}

///|
pub(all) struct ClientSavedResultClock[Cause] {
  read : () -> Result[String, Cause]
}
