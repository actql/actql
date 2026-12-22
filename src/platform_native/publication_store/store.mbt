///|
pub const CANCELLABLE_SAVE_NAMESPACE : String = @payload.CANCELLABLE_SAVE_NAMESPACE

///|
pub const CANCELLABLE_SAVE_MAX_BYTES : Int64 = @payload.CANCELLABLE_SAVE_MAX_BYTES

///|
pub(all) enum NativePublicationStoreIssue {
  UnsupportedTarget
  CheckpointEvidence(@checkpoint.CheckpointIssue)
  PreviewAdmission(@publication.EffectPreviewIdentityIssue)
  PrivateEvidence(@signature.NativePrivateEvidenceIssue)
  PrivateCaptureRollback(NativePublicationStoreIssue, @sqlite.NativeSqliteIssue)
  Closed
  InvalidConfiguration
  UnknownStoreFormat(String)
  StoreFormatIo(String)
  Protocol(@payload.PublicationPayloadIssue)
  Filesystem(@filesystem.NativeFilesystemIssue)
  Database(@sqlite.NativeSqliteIssue)
  PublicationInspection(@journal.NativeRemoteJournalIssue)
  PublicationInitialization(@sqlite.NativeSqliteJournalCommitFailure)
  StateCollision
  RecoveryRequired
  ExistingPayload
  DigestMismatch
  Delivery(@publication.DeliverySerializationIssue)
  RowFrame(@publication.DurableResultRowFrameIssue)
  SinkProgress(@publication.DeliverySinkProgressIssue)
  DeliveryIssuance(@publication.DeliveryIssuanceIssue)
  DeliveryGrantUsage(@publication.DeliveryGrantUsageIssue)
  DeliveryStartCommit(@sqlite.NativeSqliteJournalCommitFailure)
  DeliveryReaderPreparation(NativePublicationStoreIssue)
  DeliveryTerminalCommit(@sqlite.NativeSqliteJournalCommitFailure)
  PublicationPreparation(@local.ClientProgramValidationIssue)
  PublicationCommit(@publication.PublicationCommitIssue)
  EffectfulPublication(@publication.EffectfulPublicationCommitIssue)
  PublicationCommitIssuance(@publication.PublicationCommitIssuanceIssue)
  PublicationCommitConflict
  MalformedClock
  ClockRegression
  DeliveryLimit
  DeliveryIncomplete
  CleanupPending
  ReaderBusy
  ExistingDeliveryAttempt
  SelectedResultMissing
  DeliveryAttemptUnresolved
  OperationRouting(NativePublicationStoreIssue?, @sqlite.NativeSqliteIssue)
  OperationCleanup(NativePublicationStoreIssue?, NativePublicationStoreIssue)
}

///|
/// One Native receiver whose calls finish before its Host Read is returned.
pub(all) struct NativeSavedResultMaterialLease {
  read : (Int64, Int32) -> Result[
    @run_host.ClientSavedResultChunk?,
    NativePublicationStoreIssue,
  ]
  release : () -> Result[Unit, NativePublicationStoreIssue]
}

///|
/// Refusal before physical acquisition is distinct from an acquired or
/// unconfirmed original cleanup responsibility. Neither case grants resend.
pub(all) enum NativePublicationStoreOpenError {
  RefusedBeforeAcquisition(NativePublicationStoreIssue)
  CleanupRequired(NativePublicationStoreOpenFailure)
}

///|
pub(all) struct NativePublicationPayloadInfo {
  material_generation_cid : String
  publication_attempt_cid : String
  result_definition_cid : String
  logical_relation_cid : String
  result_schema_cid : String
  ordering_evidence_cid : String
  durable_codec_cid : String
  row_count : Int64
  physical_digest : String
  object_name : String
  generation : @filesystem.NativeFileGeneration
}

///|
pub(all) struct NativePublicationRecovery {
  retained : Int32
  reclaimed : Int32
}

///|
pub(all) struct NativePublicationDeliveryChunk {
  bytes : Bytes
  eof : Bool
}

///|
pub(all) struct NativePublicationDeliverySummary {
  bytes : Int64
  rows : Int64
  delivery_digest : String
}

///|
pub(all) struct NativeResultDeliverySuccess {
  delivery_attempt_cid : String
  delivery_record_cid : String
  result_delivery_receipt_cid : String
  confirmed_bytes : Int64
  delivered_sha256 : String
  // The receipt was confirmed on a fenced connection. Consumers that need
  // more Store reads retain the original COMMIT failure.
  recovered_commit : @sqlite.NativeSqliteJournalCommitFailure?
}

///|
pub(all) struct NativeResultDeliveryFailure {
  delivery_attempt_cid : String
  delivery_record_cid : String
  confirmed_bytes : Int64
  state : String
}

///|
pub(all) struct NativeResultDeliveryStatus {
  delivery_attempt_cid : String
  delivery_record_cid : String
  state : String
  confirmed_bytes : Int64
  delivered_sha256 : String?
  result_delivery_receipt_cid : String?
}

///|
/// Retained immutable attempt plus optional latest facts. No record means
/// unresolved delivery, not permission to reopen or resend. The Store does
/// not grant disclosure authority; the Result access service supplies it.
pub(all) struct NativeResultDeliveryLookup {
  attempt : @publication.PublicationContract
  record : @publication.PublicationContract?
  host_release_receipt : @publication.PublicationContract?
}

///|
/// Store-owned inputs to a File publication. The ordered generations are
/// selected before the first payload writer may seal a Result.
pub(all) struct NativePreparedFilePublication {
  request : @publication.PublicationContract
  attempt : @publication.PublicationContract
  receipt : @publication.PublicationContract
  committed_at : String
  material_generations : Array[String]
}

///|
pub(all) struct NativePublicationCommit {
  public_index_entry_cid : String
  committed : Bool
  idempotent : Bool
}

///|
pub type NativeCommittedResult = @publication.StoredCommittedResult

///|
/// Local publication borrows the already selected Run Journal. Only a
/// standalone Store acquires its own legacy SQLite connection.
pub(all) enum NativePublicationStoreJournal {
  StandaloneJournal(@sqlite.Library)
  CombinedJournal(
    (
      @sqlite.Database,
      @filesystem.Root,
      @filesystem.NativeFileOwnership,
      @run_host.ClientPublicationClockConfirmation,
    ),
  )
}

///|
/// An already funded capture body and its address in the signed continuation.
pub struct NativeModelWaitingSourceCapture {
  cid : String
  body : Bytes
  aad : Bytes
  extent : Int32
}

///|
pub fn prepare_native_model_waiting_source_capture(
  body : Bytes,
) -> Result[NativeModelWaitingSourceCapture, NativePublicationStoreIssue] {
  guard @publication.private_evidence_record_bytes(
      body.length(),
      extent=@publication.SourceCapture,
    )
    is Some(extent) else {
    return Err(InvalidConfiguration)
  }
  let cid = "sha256:" + @sha.hex(body)
  guard @publication.source_capture_evidence_aad(cid) is Some(aad) else {
    return Err(InvalidConfiguration)
  }
  Ok({ cid, body, aad, extent, })
}
