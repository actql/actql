///|
// No failure value is acquired on unsupported targets. Keep the exported
// nominal type opaque without fabricating Native Root/Lock/Database custody.
type NativePublicationStoreOpenFailure

///|
pub fn NativePublicationStoreOpenFailure::issue(
  _self : NativePublicationStoreOpenFailure,
) -> NativePublicationStoreIssue {
  UnsupportedTarget
}

///|
pub fn NativePublicationStoreOpenFailure::retry_cleanup(
  _self : NativePublicationStoreOpenFailure,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
type Store

///|
pub fn Store::owns_exclusive_advisory_writer(_self : Store) -> Bool {
  false
}

///|
pub fn Store::supports_capture_wire_replay(_self : Store) -> Bool {
  false
}

///|
pub fn Store::capture_wire_replay_in_write(_self : Store) -> Bool {
  false
}

///|
pub fn Store::select_committed_publication_store(
  _self : Store,
  _installation : @run_host.ClientLocalJournalInstallationOriginal,
  _installation_root : (UInt64, UInt64),
  _namespace_id : String,
) -> Result[
  @run_host.ClientLocalPublicationStoreOriginal,
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::uses_combined_publication(_self : Store) -> Bool {
  false
}

///|
pub fn[Run, T] Store::read_saved_result_original(
  _self : Store,
  _store_read : @sqlite.NativeStoreRead,
  _namespace_id : String,
  _authority_scope_cid : String,
  _run_definition_cid : String,
  _result_name : String,
  _original_store : @run_host.ClientLocalPublicationStoreOriginal,
  _policy : @run_host.ClientLocalRunPolicyOriginal,
  _observed_at : String,
  _limits : @publication.CommittedPublicationLimits,
  _prepare_run : () -> Result[Run, NativePublicationStoreIssue],
  _bind_original : (Run, @publication.PublicationContract) -> Result[
    @run_host.CommittedReadContext,
    NativePublicationStoreIssue,
  ],
  _select_policy : (Run, String) -> Result[
    @publication.CapturedEffectDependencyBody,
    NativePublicationStoreIssue,
  ],
  _admit : (
    @sqlite.NativeStoreRead,
    Run,
    @run_host.ClientCommittedResultRead,
    (@run_host.ClientJournalPhysicalBodyTarget) -> Result[
      @run_host.ClientJournalPhysicalRow?,
      NativePublicationStoreIssue,
    ],
  ) -> Result[T, NativePublicationStoreIssue],
  confirm_unpublished~ : (() -> Result[Bool, NativePublicationStoreIssue])? = None,
) -> Result[T, NativePublicationStoreIssue] {
  ignore(confirm_unpublished)
  Err(UnsupportedTarget)
}

///|
pub fn Store::read_saved_result_attempt_in_original(
  _self : Store,
  _store_read : @sqlite.NativeStoreRead,
  _scope : @publication.DeliveryAttemptLookupScope,
) -> Result[@run_host.ClientSavedResultAttemptRead, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
type PayloadWriter

///|
type PayloadCleanupOwner

///|
type PayloadReader

///|
type PayloadDelivery

///|
type ConfirmedPayloadDelivery

///|
type ResultDelivery

///|
pub fn Store::reconcile_original_return(
  _self : Store,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::retry_pending_result_delivery_cleanup(
  _self : Store,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn open_store(
  _library : @sqlite.Library,
  _root_path : String,
  _authority_cid : String,
  _capacity_bytes : Int64,
  _max_objects : Int64,
  _max_record_bytes : Int64,
) -> Result[Store, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn open_store_with_custody(
  _library : @sqlite.Library,
  _root_path : String,
  _authority_cid : String,
  _capacity_bytes : Int64,
  _max_objects : Int64,
  _max_record_bytes : Int64,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Store, NativePublicationStoreOpenError] {
  if diagnostic_ceiling is Some(value) && value <= 0 {
    return Err(RefusedBeforeAcquisition(Filesystem(@filesystem.InvalidLimit)))
  }
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn Store::begin_payload(
  _self : Store,
  _request : @payload.PublicationPayloadRequest,
) -> Result[PayloadWriter, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::begin_run_payload(
  _self : Store,
  _request : @payload.PublicationPayloadRequest,
  _attempt : @publication.PublicationContract,
  _run : @publication.PublicationContract,
) -> Result[PayloadWriter, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::acquire_payload_cleanup(
  _self : Store,
  _request : @payload.PublicationPayloadRequest,
) -> Result[PayloadCleanupOwner, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadCleanupOwner::pending(_self : PayloadCleanupOwner) -> Bool {
  false
}

///|
pub fn PayloadCleanupOwner::retry(
  _self : PayloadCleanupOwner,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadWriter::append(
  _self : PayloadWriter,
  _chunk : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn[E] PayloadWriter::append_stream(
  _self : PayloadWriter,
  _next : () -> Result[Bytes?, E],
  _finish : () -> Result[Bytes, E],
) -> Result[Result[Unit, E], NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn[T] PayloadWriter::with_original_payload_append(
  _self : PayloadWriter,
  _stream : ((Bytes) -> Result[Unit, NativePublicationStoreIssue]) -> Result[
    T,
    NativePublicationStoreIssue,
  ],
) -> Result[T, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadWriter::seal(
  _self : PayloadWriter,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadWriter::cancel(
  _self : PayloadWriter,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::inspect_payload(
  _self : Store,
  _material_generation_cid : String,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::reconcile_payload(
  _self : Store,
  _request : @payload.PublicationPayloadRequest,
) -> Result[NativePublicationPayloadInfo?, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::confirm_remote_output_payload_in_original_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _request : @payload.PublicationPayloadRequest,
  _digest : String,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::open_payload_reader(
  _self : Store,
  _material_generation_cid : String,
  expected_seal? : NativePublicationPayloadInfo,
) -> Result[PayloadReader, NativePublicationStoreIssue] {
  ignore(expected_seal)
  Err(UnsupportedTarget)
}

///|
pub fn PayloadReader::next(
  _self : PayloadReader,
  _max_bytes : Int32,
) -> Result[@filesystem.NativeFileChunk, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadReader::finish(
  _self : PayloadReader,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadReader::close(
  _self : PayloadReader,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::open_payload_delivery(
  _self : Store,
  _material_generation_cid : String,
  _format : String,
  _schema_wire : String,
  _fields : Array[String],
  _input_chunk_bytes : Int32,
  _max_row_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
  _max_delivery_bytes : Int64,
) -> Result[PayloadDelivery, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::open_saved_result_material(
  _self : Store,
  _selected : @publication.CommittedResultRead,
  _format : String,
  _schema_wire : String,
  _chunk_bytes : Int32,
  _row : @publication.CommittedPublicationLimits,
  _limits : @publication.CommittedPublicationLimits,
  _max_delivery_bytes : Int64,
) -> Result[NativeSavedResultMaterialLease, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::open_confirmed_payload_delivery(
  _self : Store,
  _material_generation_cid : String,
  _format : String,
  _schema_wire : String,
  _fields : Array[String],
  _input_chunk_bytes : Int32,
  _max_row_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
  _max_delivery_bytes : Int64,
) -> Result[ConfirmedPayloadDelivery, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadDelivery::next(
  _self : PayloadDelivery,
  _max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadDelivery::finish(
  _self : PayloadDelivery,
) -> Result[NativePublicationDeliverySummary, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn PayloadDelivery::close(
  _self : PayloadDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn ConfirmedPayloadDelivery::next(
  _self : ConfirmedPayloadDelivery,
  _max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn ConfirmedPayloadDelivery::confirm_chunk(
  _self : ConfirmedPayloadDelivery,
) -> Result[Int64, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn ConfirmedPayloadDelivery::confirm_sink_finished(
  _self : ConfirmedPayloadDelivery,
) -> Result[NativePublicationDeliverySummary, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn ConfirmedPayloadDelivery::close(
  _self : ConfirmedPayloadDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
/// The original Journal owns entry and return; the Store borrows its Write.
pub fn Store::require_borrowed_journal_write(
  _self : Self,
  _write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationWrite::commit_publication(
  _self : NativePublicationWrite,
  _run_definition : @publication.PublicationContract,
  _invocation : @publication.PublicationContract,
  _definitions : Array[@publication.PublicationContract],
  _artifacts : Array[@publication.PublicationContract],
  _derivations : Array[@publication.PublicationContract],
  _orderings : Array[@publication.PublicationContract],
  _retentions : Array[@publication.PublicationContract],
  _bindings : Array[@publication.PublicationContract],
  _binding_schema_wires : Array[String],
  _manifest : @publication.PublicationContract,
  _receipt : @publication.PublicationContract,
  _captured_run : @publication.PublicationContract,
  _request : @publication.PublicationContract,
  _attempt : @publication.PublicationContract,
  _index : @publication.PublicationContract,
  _max_wire_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
  capture~ : @local.ClientProgramCapture? = None,
  effectful~ : @publication.EffectfulFinalRunEvidence? = None,
  recover_prepared~ : (() -> Bool)? = None,
) -> Result[NativePublicationCommit, NativePublicationStoreIssue] {
  ignore(capture)
  ignore(effectful)
  ignore(recover_prepared)
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::inspect_committed_publication(
  _scope : NativePublicationRead,
  _namespace_id : String,
  _authority_scope_cid : String,
  _run_definition_cid : String,
  _max_wire_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
) -> Result[@publication.PublicationContract?, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::inspect_committed_run_receipt(
  _self : Store,
  _namespace_id : String,
  _authority_scope_cid : String,
  _run_definition_cid : String,
  _limits : @publication.CommittedPublicationLimits,
  borrowed_journal~ : @sqlite.NativeStoreWrite,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract)?,
  NativePublicationStoreIssue,
] {
  ignore(borrowed_journal)
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::inspect_committed_result_manifest(
  _self : NativePublicationRead,
  _namespace_id : String,
  _authority_scope_cid : String,
  _run_definition_cid : String,
  _limits : @publication.CommittedPublicationLimits,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract)?,
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::inspect_committed_result_manifest_in_original_read(
  _self : Store,
  _store_read : @sqlite.NativeStoreRead,
  _namespace_id : String,
  _authority_scope_cid : String,
  _run_definition_cid : String,
  _limits : @publication.CommittedPublicationLimits,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract)?,
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::retain_prepared_file_publication(
  _self : Store,
  _prepared : NativePreparedFilePublication,
  _max_wire_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::inspect_prepared_effectful_publication(
  _self : Store,
  _namespace_id : String,
  _authority_scope_cid : String,
  _run_definition_cid : String,
  _max_wire_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
) -> Result[NativePreparedFilePublication?, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::read_publication_contract(
  _self : Store,
  _name : String,
  _identity : String,
) -> Result[@publication.PublicationContract, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::read_result_schema(
  _self : Store,
  _result_schema_cid : String,
) -> Result[String, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::publication_clocks(
  _self : Store,
) -> @run_host.ClientPublicationClockConfirmation {
  @run_host.ClientPublicationClockConfirmation::new()
}

///|
pub fn Store::observe_trusted_clock(
  _self : Store,
  _clock_contract_cid : String,
  _observed_at : String,
) -> Result[String, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::resolve_committed_result(
  _scope : NativePublicationRead,
  _namespace_id : String,
  _authority_scope_cid : String,
  _run_definition_cid : String,
  _result_name : String,
  _max_wire_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
) -> Result[NativeCommittedResult?, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::read_evidence_capacity(
  _self : Store,
) -> @run_host.ClientJournalPhysicalCapacity {
  { reserved_objects: 0L, reserved_bytes: 0L, }
}

///|
type NativePublicationFirstDeliveryEvidence

///|
pub fn Store::require_first_delivery_evidence_reservation(
  _self : Store,
  _store_read : @sqlite.NativeStoreRead,
  _request : @run_host.ClientRequestIdentity,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::prepare_first_delivery_evidence(
  _self : Store,
  _request : @run_host.ClientRequestIdentity,
  _public_index_cid : String,
  _attempt_id : String,
  _authorization : String,
  _ceiling : String,
  _egress : String,
) -> Result[NativePublicationFirstDeliveryEvidence, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::begin_result_delivery(
  _self : Store,
  _index : @publication.PublicationContract,
  _manifest : @publication.PublicationContract,
  _grant : @publication.PublicationContract,
  _retention : @publication.PublicationContract,
  _binding : @publication.PublicationContract,
  _material_generation_cid : String,
  _result_name : String,
  _format : String,
  _attempt_id : String,
  _requested_at : String,
  _schema_wire : String,
  _fields : Array[String],
  _input_chunk_bytes : Int32,
  _max_row_bytes : Int32,
  _max_wire_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
  _max_delivery_bytes : Int64,
  selected~ : @publication.CommittedResultRead? = None,
  evidence~ : NativePublicationFirstDeliveryEvidence? = None,
) -> Result[ResultDelivery, NativePublicationStoreIssue] {
  ignore(selected)
  ignore(evidence)
  Err(UnsupportedTarget)
}

///|
pub fn ResultDelivery::observed_jsonl_row_nodes(_self : Self) -> Int32? {
  None
}

///|
pub fn ResultDelivery::attempt_cid(_self : ResultDelivery) -> String {
  ""
}

///|
pub fn ResultDelivery::next(
  _self : ResultDelivery,
  _max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn ResultDelivery::confirm_chunk(
  _self : ResultDelivery,
) -> Result[Int64, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn ResultDelivery::confirm_sink_finished(
  _self : ResultDelivery,
  _observed_at : String,
) -> Result[NativeResultDeliverySuccess, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn ResultDelivery::terminate(
  _self : ResultDelivery,
  _confirmed_prefix_bytes : Int32?,
  _cancellation_observed : Bool,
  _exposure : String,
  _possible_unconfirmed_max_bytes : Int32?,
  _failure_cid : String?,
  _observed_at : String,
) -> Result[NativeResultDeliveryFailure, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn ResultDelivery::close(
  _self : ResultDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::inspect_result_delivery(
  _self : Store,
  _attempt_id : String,
) -> Result[NativeResultDeliveryStatus, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::observe_saved_result_commit(
  _self : Store,
  _database : @sqlite.Database,
  _mutations : FixedArray[@run_host.ClientJournalPhysicalMutation],
  _confirm : (FixedArray[@run_host.ClientJournalPhysicalRow?]) -> Bool,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::observe_journal_plan_commit(
  _self : Store,
  _database : @sqlite.Database,
  _plan : @run_host.ClientJournalPhysicalWritePlan,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::lookup_result_delivery(
  _scope : NativePublicationRead,
  _scope : @publication.DeliveryAttemptLookupScope,
) -> Result[NativeResultDeliveryLookup?, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::reclaim_private_payload_request(
  _self : Self,
  _request : @payload.PublicationPayloadRequest,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::reclaim_payload(
  _self : Store,
  _material_generation_cid : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::recover(
  _self : Store,
) -> Result[NativePublicationRecovery, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::capacity_usage(
  _self : Store,
) -> Result[@sqlite.NativeCapacityUsage, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::observe_allocation(
  _self : Store,
  _observer : (String) -> Unit,
) -> Unit {
  ()
}

///|
pub fn Store::close(
  _self : Store,
  recover_private_results~ : Bool = true,
  return_writer_to~ : NativePublicationStoreEntrance? = None,
) -> Result[Bool, NativePublicationStoreIssue] {
  ignore(return_writer_to)
  let _ = recover_private_results
  Err(UnsupportedTarget)
}

///|
#warnings("-unused_value")
fn retain_native_imports() -> Unit {
  ignore(@sha.hasher())
  ignore(@utf8.encode(""))
}

///|
pub fn Store::custody_location(
  _self : Store,
) -> Result[(String, UInt64, UInt64), NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::matches_original_operation(
  _self : Store,
  _original : @sqlite.NativeStoreOperationOriginal,
) -> Bool {
  false
}

///|
pub fn open_original_local_store_with_custody(
  _journal : NativePublicationStoreJournal,
  _original : @sqlite.NativeStoreOperationOriginal?,
  _root_path : String,
  _authority_cid : String,
  _capacity_bytes : Int64,
  _max_objects : Int64,
  _max_record_bytes : Int64,
  existing~ : Bool = false,
  preserve_abandoned_results~ : Bool = false,
  diagnostic_ceiling~ : Int32? = None,
  root_ownership~ : @filesystem.NativeFileOwnership? = None,
  entrance~ : NativePublicationStoreEntrance? = None,
  writer_lender? : Store,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Result[Store, NativePublicationStoreOpenError] {
  ignore(root_primitives)
  ignore(existing)
  ignore(preserve_abandoned_results)
  ignore(diagnostic_ceiling)
  ignore(root_ownership)
  ignore(entrance)
  ignore(writer_lender)
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn Store::retained_data_current(
  _self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::journal_publication_current(
  self : Store,
  database : @sqlite.Database,
) -> Result[Unit, NativePublicationStoreIssue] {
  ignore(self)
  ignore(database)
  Err(UnsupportedTarget)
}

///|
pub fn Store::prepare_run_observation_construction(
  _self : Store,
  _expected : @sqlite.NativeStoreOperationOriginal,
  _retained : Int64,
  _execution : Int64,
  _contiguous : Int64,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::prepare_run_observation_constructor_scaffold(
  _self : Store,
  _expected : @sqlite.NativeStoreOperationOriginal,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::issue_public_index_entry_in_original_read(
  _self : Store,
  _run_definition : @publication.PublicationContract,
  _invocation : @publication.PublicationContract,
  _manifest : @publication.PublicationContract,
  _receipt : @publication.PublicationContract,
  _captured_run : @publication.PublicationContract,
  _bindings : Array[@publication.PublicationContract],
  _request : @publication.PublicationContract,
  _attempt : @publication.PublicationContract,
  _committed_at : String,
  _max_bytes : Int32,
  _max_nodes : Int32,
  _max_depth : Int32,
) -> Result[
  Result[
    @publication.PublicationContract,
    @publication.PublicationCommitIssuanceIssue,
  ],
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
type NativePublicationRead

///|
pub fn NativePublicationRead::retained_data_current(
  _self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn[T] Store::with_publication_read(
  _self : Store,
  _run : (NativePublicationRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn[T] Store::with_journal_publication_read(
  _self : Store,
  _rows : @sqlite.NativeStoreRead,
  _run : (NativePublicationRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
type NativePublicationWrite

///|
pub fn[T] Store::with_publication_write(
  _self : Store,
  _run : (NativePublicationWrite) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn[T] Store::with_journal_publication_write(
  _self : Self,
  _journal : @sqlite.NativeStoreWrite,
  _run : (NativePublicationWrite) -> Result[T, NativePublicationStoreIssue],
  committed_context~ : @run_host.CommittedReadContext? = None,
  retain_confirmation~ : ((@publication.CommittedPublicationConfirmation) -> Unit)? = None,
) -> Result[T, NativePublicationStoreIssue] {
  ignore(committed_context)
  ignore(retain_confirmation)
  Err(UnsupportedTarget)
}

///|
pub fn Store::confirm_journal_publication(
  _self : Self,
  _write : @sqlite.NativeStoreWrite,
  _expected : @publication.CommittedPublicationConfirmation,
  terminal_row~ : @run_host.ClientJournalPhysicalExactRow? = None,
) -> Result[Unit, NativePublicationStoreIssue] {
  ignore(terminal_row)
  Err(UnsupportedTarget)
}

///|
pub fn require_combined_publication_layout(
  _root : @filesystem.Root,
  _root_path : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::reclaim_cancelled_save(
  _self : Store,
  _namespace_id : String,
  _scope_cid : String,
  _original_run_id : String,
  _definition_cid : String,
  _limits : @publication.CommittedPublicationLimits,
) -> Result[Int32, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
type NativePublicationStoreEntrance

///|
pub fn reserve_native_publication_store_entrance(
  _parent : @filesystem.Root,
  _expected_parent : @filesystem.NativeFileOwnership,
  _name : String,
  _path : String,
  _expected_root : @filesystem.NativeFileOwnership,
) -> Result[NativePublicationStoreEntrance, NativePublicationStoreOpenError] {
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn NativePublicationStoreEntrance::close(
  _self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::retain_cancellable_save_entry(
  _self : Store,
  _run : @publication.PublicationContract,
  _attempt : @publication.PublicationContract,
  _binding : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::confirm_cancelled_save_before_allocation(
  _self : Store,
  _run_cid : String,
  _binding : String,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_model_captured_input(
  _self : Self,
  _receipt : @run_host.ClientModelCapturedInputReceipt,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_invocation_waiting_holdings(
  _self : NativePublicationRead,
  _artifact : @checkpoint.SealedCheckpoint,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[(Bytes, Bytes), NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::recover_model_evidence_before_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::retire_expired_model_review_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _artifact : @checkpoint.SealedCheckpoint,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
  _confirm : (Bytes, Bytes) -> @run_host.ClientModelSavedReviewReference?,
  repeatable_sources~ : Bool = false,
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  ignore(repeatable_sources)
  Err(UnsupportedTarget)
}

///|
pub fn Store::stage_effect_checkpoint_review_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _artifact : @checkpoint.SealedCheckpoint,
  _review : @run_host.ClientEffectWaitingReview,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::retire_answered_model_review_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _artifact : @checkpoint.SealedCheckpoint,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn model_waiting_source_holdings_present(
  _rows : @sqlite.NativeStoreRead,
  _checkpoint_cid : String,
) -> Result[Bool, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::retire_completed_model_sources_in_journal_write(
  _self : Self,
  _write : @sqlite.NativeStoreWrite,
  _original : @run_host.ClientCompletedModelSourceRetirement,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
  _fund_continuation : (Int32, Int32, Int32) -> Bool,
  _current : () -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::stage_stopped_model_leaf_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _address : String,
  _leaf : @publication.RunEvidenceValue,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::stage_model_captured_input_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _receipt : @run_host.ClientModelCapturedInputReceipt,
  _body : Bytes,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::stage_invocation_waiting_holdings_in_journal_write(
  _self : Store,
  _write : @sqlite.NativeStoreWrite,
  _artifact : @checkpoint.SealedCheckpoint,
  _review : @publication.RunEvidenceValue,
  _continuation : Bytes,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
  sources~ : ArrayView[NativeModelWaitingSourceCapture] = [],
) -> Result[
  Array[@run_host.ClientJournalPhysicalMutation],
  NativePublicationStoreIssue,
] {
  ignore(sources)
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_model_waiting_source_capture(
  _self : Self,
  _original : @run_host.ClientModelSavedReviewReference,
  _occurrence : Int32,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_checkpoint_review_holding(
  _self : Self,
  _checkpoint_cid : String,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Bytes?, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_invocation_checkpoint_continuation(
  _self : Self,
  _artifact : @checkpoint.SealedCheckpoint,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Store::stage_captured_model_sources_in_journal_write(
  _self : Self,
  _write : @sqlite.NativeStoreWrite,
  _definition : @publication.PublicationContract,
  _sources : ArrayView[NativeModelWaitingSourceCapture],
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativePublicationRead::read_captured_model_source(
  _self : Self,
  _definition : @publication.PublicationContract,
  _occurrence : Int32,
  _crypto : @signature.Library,
  _key : Bytes,
  _fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  Err(UnsupportedTarget)
}

///|
/// The admitted physical record boundary of this selected Store.
pub fn Store::publication_record_byte_limit(_self : Store) -> Int32? {
  None
}
