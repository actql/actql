///|
pub(all) enum NativePublicationStoreIssue {
  UnsupportedTarget
  CheckpointEvidence(@checkpoint.CheckpointIssue)
  PreviewAdmission(@publication.EffectPreviewIdentityIssue)
  PrivateEvidence(@signature.NativePrivateEvidenceIssue)
  PrivateCaptureRollback(NativePublicationStoreIssue, @sqlite.NativeSqliteIssue)
  Closed
  InvalidConfiguration
  LegacyStoreFormat(String)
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
  ClockRegression
  DeliveryLimit
  DeliveryIncomplete
  CleanupPending
  ReaderBusy
  ExistingDeliveryAttempt
  DeliveryAttemptUnresolved
  OperationRouting(NativePublicationStoreIssue?, @sqlite.NativeSqliteIssue)
  OperationCleanup(NativePublicationStoreIssue?, NativePublicationStoreIssue)
}

///|
/// Separate, originally funded Publication DB/WAL capture and live SHM limits.
pub struct NativePublicationSharedStorage {
  database_name : String
  snapshot_bytes : Int64
  shared_wal_bytes : Int64
}

///|
/// Select format data for the supplied extents. The installed Host retains
/// the actual reservation and adopted root.
pub fn select_native_publication_shared_storage(
  snapshot_bytes : Int64,
  shared_wal_bytes : Int64,
) -> Result[NativePublicationSharedStorage, NativePublicationStoreIssue] {
  if snapshot_bytes <= 0L ||
    shared_wal_bytes <= 0L ||
    shared_wal_bytes > 2147483647L {
    return Err(InvalidConfiguration)
  }
  Ok({
    database_name: @run_host.client_local_publication_database_filename(),
    snapshot_bytes,
    shared_wal_bytes,
  })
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
pub(all) struct NativeCommittedResult {
  public_index_entry : @publication.PublicationContract
  result_manifest : @publication.PublicationContract
  retention : @publication.PublicationContract
  binding : @publication.PublicationContract
  read : @publication.CommittedResultRead
}
