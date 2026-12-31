///|
/// Failures reported by the standard native publication entry point. The
/// portable publication package owns every contract and chain decision; the
/// native Store owns only durable physical operations.
pub(all) enum NativeRunPublicationIssue {
  InvalidConfiguration
  AccessDenied
  CommitConflict
  SaveCancelled
  // The physical fence did not confirm completion. This is not resend evidence.
  CommitFenceUnavailable
  Store(@store.NativePublicationStoreIssue)
  Issuance(@publication.PublicationCommitIssuanceIssue)
  Preparation(@local.ClientProgramValidationIssue)
  Commit(@publication.PublicationCommitIssue)
  Projection(@publication.DeliveryIssuanceIssue)
  // The original fence confirmed that no publication could survive.
  SaveAccessDenied
}

///|
pub fn NativeRunPublicationIssue::confirmed_storage_capacity_refusal(
  self : Self,
) -> Bool {
  self is Store(PublicationStorageCapacityRefused)
}

///|
/// Failures from binding one completed Result to durable native storage. A
/// cleanup variant preserves both the primary failure and the unresolved
/// physical cleanup observation.
pub(all) enum NativePublicationOutputIssue {
  InvalidOutputConfiguration
  ResultByteLimit(@encode.OutputByteRefusal)
  Snapshot(@publication.CapturedRunIssuanceIssue)
  SnapshotCleanup(
    @publication.CapturedRunIssuanceIssue,
    @store.NativePublicationStoreIssue,
  )
  Preparation(@local.ClientClosedValuesPreparationIssue)
  Output(@publication_host.PublicationOutputExportIssue)
  Payload(@payload.PublicationPayloadIssue)
  Store(@store.NativePublicationStoreIssue)
  Binding(@publication.DurableResultBindingIssue)
  OutputCleanup(
    @publication_host.PublicationOutputExportIssue,
    @store.NativePublicationStoreIssue,
  )
  StoreCleanup(
    @store.NativePublicationStoreIssue,
    @store.NativePublicationStoreIssue,
  )
  BindingCleanup(
    @publication.DurableResultBindingIssue,
    @store.NativePublicationStoreIssue,
  )
  SaveCancelled
  SaveCancellationObservation(@store.NativePublicationStoreIssue)
  SaveCancellationCleanup(
    @store.NativePublicationStoreIssue?,
    @store.NativePublicationStoreIssue,
  )
  TerminalWorkLimit
  TerminalWorkCleanup(@store.NativePublicationStoreIssue)
}

///|
/// Exact publication facts that exist before a completed Result is persisted.
/// The attempt must be the admitted occurrence issued by the standard
/// publication service; a raw attempt CID is deliberately not accepted.
pub(all) struct NativePublicationOutputContext {
  run_definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  retention : @publication.PublicationContract
  publication_attempt : @publication.PublicationContract
  computation_contract_cid : String
  input_relation_cids : Array[String]
  scope_cid : String
  effective_data_policy_cid : String
  authority_scope_cid : String
  store_authority_cid : String
  material_generation_cid : String
  max_payload_bytes : Int64
}

///|
/// One Result whose semantic evidence and durable representation were derived
/// from the same immutable completed-output traversal.
pub(all) struct NativePublishedOutput {
  definition : @publication.PublicationContract
  artifact : @publication.PublicationContract
  derivation : @publication.PublicationContract
  ordering : @publication.PublicationContract
  retention : @publication.PublicationContract
  binding : @publication.PublicationContract
  binding_schema_wire : String
  snapshot : @publication.CapturedResultSnapshot
  payload : @store.NativePublicationPayloadInfo
}

///|
pub(all) enum NativeRunPublicationAssemblyIssue {
  InvalidAssembly
  Preparation(@local.ClientClosedValuesPreparationIssue)
  Manifest(@publication.ResultManifestIssuanceIssue)
  Receipt(@publication.RunReceiptIssuanceIssue)
  Capture(@publication.CapturedRunIssuanceIssue)
}

///|
/// Admitted non-Result evidence retained by the standard Host for one exact
/// Effect-free Run. Result contracts and snapshots are accepted only from
/// successful `NativePublishedOutput` values.
pub(all) struct NativeEffectFreeRunContext {
  admission : @publication.RunPublicationAdmission
  run_definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  observation : @publication.RunEvidenceValue
  normalization_journal : @publication.RunEvidenceValue
  binding_names : Array[String]
  binding_digests : Array[String]
  source_evidence : Array[@publication.RunEvidenceValue]
  model_evidence : Array[@publication.RunEvidenceValue]
  barrier_attempt_receipt_cids : Array[String]
  source_advances : Array[@publication.PendingSourceStateAdvance]
  authoring : @publication.RunEvidenceValue
}

///|
/// Complete Effect-free Run evidence produced by the checked execution path.
/// Publication request, attempt, and public-index contracts are deliberately
/// absent: the standard entry point issues them from the admitted intent.
pub(all) struct NativeEffectFreePublicationEvidence {
  run_definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  bindings : Array[@publication.PublicationContract]
  binding_schema_wires : Array[String]
  manifest : @publication.PublicationContract
  receipt : @publication.PublicationContract
  captured_run : @publication.PublicationContract
}

///|
/// Immutable publication intent. A retry must reuse these values so it
/// resolves to the same canonical publication request.
pub(all) struct NativeRunPublicationIntent {
  namespace_id : String
  authority_scope_cid : String
  publication_policy_cid : String
  publication_target_cid : String
  requested_at : String
}

///|
/// One physical publication occurrence. If an equivalent intent is already
/// committed, the committed occurrence wins and no new attempt is installed.
pub(all) struct NativeRunPublicationOccurrence {
  attempt_id : String
  fence_cid : String
  external_idempotency_key : String?
  started_at : String
  committed_at : String
}

///|
/// Durable result of the standard publication entry point.
pub(all) struct NativeRunPublicationResult {
  public_index_entry_cid : String
  publication_request_cid : String
  publication_attempt_cid : String
  committed : Bool
  idempotent : Bool
}

///|
/// Admitted request and occurrence identity established before output bytes
/// are persisted. The contracts remain opaque and can only be consumed by the
/// matching standard publication service commit.
struct NativeRunPublicationPreparation {
  request : @publication.PublicationContract
  attempt : @publication.PublicationContract
}

///|
/// Exact facts presented to the Host publication authority. The first check
/// precedes Store lookup, so denial cannot reveal whether a scoped Run is
/// already published. The commit check binds the candidate index.
pub(all) struct NativeRunPublicationAuthorization {
  stage : String
  namespace_id : String
  authority_scope_cid : String
  run_definition_cid : String
  publication_request_cid : String
  public_index_entry_cid : String?
}

///|
struct NativeRunPublicationAuthority {
  authorize : (NativeRunPublicationAuthorization) -> Bool
  request_authorize : ((
    @publication.PublicationRequestContext,
    NativeRunPublicationAuthorization,
  ) -> Bool)?
  observe_committed : ((
    @publication.PublicationRequestContext,
    NativeRunPublicationAuthorization,
  ) -> Bool)?
}

///|
/// Physical commit chosen by the owner of the publication fence.
struct NativeRunPublicationCommitAccess {
  apply : (
    @publication.PublicationContract,
    @publication.PublicationContract,
    (@store.NativePublicationWrite) -> Result[
      @store.NativePublicationCommit,
      @store.NativePublicationStoreIssue,
    ],
  ) -> @publication.PublicationPublisherPhysicalCommit[
    NativeRunPublicationResult,
    NativeRunPublicationIssue,
  ]
}

///|
/// Standard native publication service. It contains only common limits and
/// the physical Store authority; callers cannot replace the portable contract
/// implementation with environment-specific callbacks.
struct NativeRunPublicationService {
  store : @store.Store
  authority : NativeRunPublicationAuthority
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  client_request : @publication_host.ClientRequestIdentity?
  save_cancellation : (() -> Result[Bool, @store.NativePublicationStoreIssue])?
  save_binding : String?
  store_current : () -> Result[Unit, @store.NativePublicationStoreIssue]
  commit_guard : (
    (NativeRunPublicationCommitAccess) -> Result[
      NativeRunPublicationResult,
      NativeRunPublicationIssue,
    ],
  ) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue]
}

///|
pub(all) struct NativePublicationRecordFunding {
  manifest : ((Int32) -> Bool, (Int32, Int32, Int32) -> Bool)
  receipt : ((Int64) -> Bool, (Int32, Int32, Int32) -> Bool)
  capacity_refusal : Ref[@local.ClientClosedValuesPreparationIssue?]
}

///|
pub fn NativeRunPublicationService::original_record_limits(
  self : NativeRunPublicationService,
) -> @publication.CommittedPublicationLimits? {
  self.store
  .publication_record_byte_limit()
  .map(wire_bytes => {
    wire_bytes,
    nodes: self.max_nodes,
    depth: self.max_depth,
  })
}

///|
pub fn NativeRunPublicationService::uses_sealed_result_replay(
  self : NativeRunPublicationService,
) -> Bool {
  self.store.supports_capture_wire_replay()
}

///|
pub fn install_native_run_publication_authority(
  authorize : (NativeRunPublicationAuthorization) -> Bool,
) -> NativeRunPublicationAuthority {
  { authorize, request_authorize: None, observe_committed: None, }
}

///|
/// The existing request Owner supplies this context from its opaque contract.
/// It is not public caller metadata and does not introduce another wire shape.
pub fn install_native_run_publication_context_authority(
  authorize : (NativeRunPublicationAuthorization) -> Bool,
  request_authorize : (
    @publication.PublicationRequestContext,
    NativeRunPublicationAuthorization,
  ) -> Bool,
  observe_committed~ : ((
    @publication.PublicationRequestContext,
    NativeRunPublicationAuthorization,
  ) -> Bool)? = None,
) -> NativeRunPublicationAuthority {
  { authorize, request_authorize: Some(request_authorize), observe_committed, }
}

///|
pub fn install_native_run_publication_service(
  store : @store.Store,
  authority : NativeRunPublicationAuthority,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  client_request~ : @publication_host.ClientRequestIdentity? = None,
  save_cancellation~ : (() -> Result[Bool, @store.NativePublicationStoreIssue])? = None,
  save_binding~ : String? = None,
  store_current~ : (() -> Result[Unit, @store.NativePublicationStoreIssue])? = None,
  commit_guard? : (
    (NativeRunPublicationCommitAccess) -> Result[
      NativeRunPublicationResult,
      NativeRunPublicationIssue,
    ],
  ) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue],
) -> Result[NativeRunPublicationService, NativeRunPublicationIssue] {
  if max_wire_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    Err(InvalidConfiguration)
  } else {
    Ok({
      store,
      authority,
      max_wire_bytes,
      max_nodes,
      max_depth,
      client_request,
      save_cancellation,
      save_binding,
      store_current: store_current.unwrap_or(() => store.retained_data_current()),
      commit_guard: commit_guard.unwrap_or(work => {
        work(native_run_publication_store_commit_access(store))
      }),
    })
  }
}

///|
fn NativeRunPublicationService::retain_save_entry(
  self : Self,
  run : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
) -> Result[Unit, NativeRunPublicationIssue] {
  match self.save_binding {
    None => Ok(())
    Some(binding) =>
      store_result(
        self.store.retain_cancellable_save_entry(run, attempt, binding),
      )
  }
}

///|
fn cancel_writer_after_output_failure(
  writer : @store.PayloadWriter,
  issue : @publication_host.PublicationOutputExportIssue,
) -> NativePublicationOutputIssue {
  match writer.cancel() {
    Ok(_) => Output(issue)
    Err(cleanup) => OutputCleanup(issue, cleanup)
  }
}

///|
fn cancel_writer_after_store_failure(
  writer : @store.PayloadWriter,
  issue : @store.NativePublicationStoreIssue,
) -> NativePublicationOutputIssue {
  match writer.cancel() {
    Ok(_) => Store(issue)
    Err(cleanup) => StoreCleanup(issue, cleanup)
  }
}

///|
fn reclaim_after_binding_failure(
  store : @store.Store,
  material_generation_cid : String,
  issue : @publication.DurableResultBindingIssue,
) -> NativePublicationOutputIssue {
  match store.reclaim_payload(material_generation_cid) {
    Ok(_) => Binding(issue)
    Err(cleanup) => BindingCleanup(issue, cleanup)
  }
}

///|
fn reclaim_after_store_failure(
  store : @store.Store,
  material_generation_cid : String,
  issue : @store.NativePublicationStoreIssue,
) -> NativePublicationOutputIssue {
  match store.reclaim_payload(material_generation_cid) {
    Ok(_) => Store(issue)
    Err(cleanup) => StoreCleanup(issue, cleanup)
  }
}

///|
priv enum NativeResultCursorIssue {
  NativeResultCursorFailure(@publication_host.PublicationOutputExportIssue)
  NativeResultCursorWorkLimit
  NativeResultCursorCancellation(NativePublicationOutputIssue)
}

///|
/// The same allowance pays both the original identity pass and the verified
/// Store replay. An exhausted cursor may only close its already-complete rows.
fn native_result_next(
  remaining : Ref[Int32]?,
  complete : () -> Result[Bool, @publication_host.PublicationOutputExportIssue],
  cancellation : NativeSaveCancellation,
  advance : (Int32, Int32) -> (
    @execution.CompletedOutputExportAdvance?,
    Int32,
    Int32,
    @publication_host.PublicationOutputExportIssue?,
  ),
  encoded_bytes~ : (() -> Int32)? = None,
) -> Result[String?, NativeResultCursorIssue] {
  let mut prior_bytes = if encoded_bytes is Some(read) { read() } else { 0 }
  while true {
    let quantum = match remaining {
      Some(work) => Int32::min(32, work.val)
      None => 32
    }
    if quantum <= 0 {
      break
    }
    let rows_until_observation = if cancellation.observe is Some(_) {
      cancellation.cadence.remaining_advances()
    } else {
      2147483647
    }
    let (progress, used, rows, issue) = advance(quantum, rows_until_observation)
    if used < 0 || used > quantum {
      return Err(NativeResultCursorWorkLimit)
    }
    if remaining is Some(work) {
      work.val -= used
    }
    if issue is Some(cause) {
      return Err(NativeResultCursorFailure(cause))
    }
    // Both phases count completed rows; only the identity pass counts
    // canonical bytes here. The replay counts successful writes separately.
    let bytes = if encoded_bytes is Some(read) {
      let total = read()
      let progress = total - prior_bytes
      prior_bytes = total
      progress
    } else {
      0
    }
    if cancellation.check(bytes, rows, incomplete_work=used) is Err(issue) {
      return Err(NativeResultCursorCancellation(issue))
    }
    guard progress is Some(progress) else {
      return Err(NativeResultCursorWorkLimit)
    }
    if progress.batch is Some(chunk) {
      return Ok(Some(chunk))
    }
    if progress.complete {
      return Ok(None)
    }
    if used == 0 {
      return Err(NativeResultCursorWorkLimit)
    }
  }
  match complete() {
    Ok(true) => Ok(None)
    Ok(false) => Err(NativeResultCursorWorkLimit)
    Err(issue) => Err(NativeResultCursorFailure(issue))
  }
}

///|
fn native_result_output_issue(
  output : @publication_host.PublicationOutputExport,
  issue : @publication_host.PublicationOutputExportIssue,
) -> NativePublicationOutputIssue {
  if issue is Output(Wire(Encoding(@encode.OutputLimit))) &&
    output.byte_refusal() is Some(refusal) {
    ResultByteLimit(refusal)
  } else {
    Output(issue)
  }
}

///|
/// Persist one exact checked Result without routing its cells through an
/// environment-owned semantic implementation. A combined Store owns the
/// private file before the canonical traversal and verifies the sealed bytes.
pub fn persist_publication_output_native(
  store : @store.Store,
  output : @publication_host.PublicationOutputExport,
  context : NativePublicationOutputContext,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  publication~ : @local.ClientProgramPublication? = None,
  work_remaining~ : Ref[Int32]? = None,
  save_cancellation~ : (() -> Result[Bool, @store.NativePublicationStoreIssue])? = None,
) -> Result[NativePublishedOutput, NativePublicationOutputIssue] {
  if max_wire_bytes < 1 ||
    max_nodes < 1 ||
    max_depth < 1 ||
    context.max_payload_bytes < 1L ||
    @publication.publication_contract_name(context.run_definition) !=
    "run_definition" ||
    @publication.publication_contract_name(context.invocation) !=
    "run_invocation" ||
    @publication.publication_contract_name(context.retention) !=
    "result_retention_policy" ||
    @publication.publication_contract_name(context.publication_attempt) !=
    "publication_attempt" {
    output.cancel()
    return Err(InvalidOutputConfiguration)
  }
  let cancellation : NativeSaveCancellation = {
    observe: save_cancellation,
    cadence: @publication_host.client_save_cancellation_cadence(
      advance_limit=1024,
    ),
  }
  if cancellation.observe_now() is Err(issue) {
    output.cancel()
    return Err(issue)
  }
  let staging = if store.uses_combined_publication() {
    let run = context.run_definition
    let original = @publication.publication_contract_identity(run)
    guard @publication.publication_contract_run_definition_scope(run)
      is Some(namespace_id) &&
      @publication.publication_index_scope_storage_key(
        namespace_id,
        context.authority_scope_cid,
        original,
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
      is Ok(index_key) else {
      output.cancel()
      return Err(InvalidOutputConfiguration)
    }
    match
      store.begin_result_staging(
        run,
        context.publication_attempt,
        context.material_generation_cid,
        index_key,
        context.max_payload_bytes,
        output,
      ) {
      Ok(value) => Some(value)
      Err(issue) => {
        output.cancel()
        return Err(Store(issue))
      }
    }
  } else {
    None
  }
  let saved = persist_native_result_rows(
    store, output, context, max_wire_bytes, max_nodes, max_depth, publication, work_remaining,
    cancellation, staging,
  )
  match (saved, staging) {
    (Err(primary), Some(staged)) =>
      match staged.cancel() {
        Ok(_) => Err(primary)
        Err(cleanup) =>
          Err(
            match primary {
              Output(issue) => OutputCleanup(issue, cleanup)
              Store(issue) => StoreCleanup(issue, cleanup)
              Binding(issue) => BindingCleanup(issue, cleanup)
              TerminalWorkLimit => TerminalWorkCleanup(cleanup)
              SaveCancelled => SaveCancellationCleanup(None, cleanup)
              SaveCancellationObservation(issue) =>
                SaveCancellationCleanup(Some(issue), cleanup)
              _ => Store(OperationCleanup(None, cleanup))
            },
          )
      }
    _ => saved
  }
}

///|
fn persist_native_result_rows(
  store : @store.Store,
  output : @publication_host.PublicationOutputExport,
  context : NativePublicationOutputContext,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  publication : @local.ClientProgramPublication?,
  work_remaining : Ref[Int32]?,
  cancellation : NativeSaveCancellation,
  staging : @store.NativeStagedResult?,
) -> Result[NativePublishedOutput, NativePublicationOutputIssue] {
  let encoding = if staging is Some(_) {
    output.start_logical_mirror()
  } else {
    output.start_identity()
  }
  if encoding is Err(issue) {
    output.cancel()
    return Err(Output(issue))
  }
  let reference_failure : Ref[@local.ClientClosedValuesPreparationIssue?] = Ref(
    None,
  )
  let fund_references = publication.map(original => {
    (retained, scratch) => {
      match original.reserve_result_reference_growth(retained, scratch) {
        Ok(_) => true
        Err(issue) => {
          reference_failure.val = Some(issue)
          false
        }
      }
    }
  })
  let mut identified = false
  while !identified {
    let next = native_result_next(
      work_remaining,
      () => output.rows_complete(),
      cancellation,
      (quantum, rows) => {
        output.advance_whole_rows(quantum, rows, fund_references~)
      },
      encoded_bytes=if staging is None {
        Some(() => output.emitted_bytes())
      } else {
        None
      },
    )
    match next {
      Ok(Some(_)) =>
        if staging is Some(staged) &&
          append_mirrored_result_batch(staged, cancellation) is Err(issue) {
          output.cancel()
          return Err(issue)
        }
      Ok(None) => identified = true
      Err(NativeResultCursorFailure(issue)) => {
        let failure = match reference_failure.val {
          Some(refusal) if issue is Output(Admission(CaptureLimit)) =>
            NativePublicationOutputIssue::Preparation(refusal)
          _ => native_result_output_issue(output, issue)
        }
        output.cancel()
        return Err(failure)
      }
      Err(NativeResultCursorCancellation(issue)) => {
        output.cancel()
        return Err(issue)
      }
      Err(NativeResultCursorWorkLimit) => {
        output.cancel()
        return Err(TerminalWorkLimit)
      }
    }
  }
  if cancellation.observe_now() is Err(issue) {
    output.cancel()
    return Err(issue)
  }
  match output.finish() {
    Ok(_) =>
      if staging is Some(staged) &&
        append_mirrored_result_batch(staged, cancellation) is Err(issue) {
        output.cancel()
        return Err(issue)
      }
    Err(issue) => {
      let failure = native_result_output_issue(output, issue)
      output.cancel()
      return Err(failure)
    }
  }
  match
    output.issue_result_evidence(
      context.computation_contract_cid,
      context.input_relation_cids,
      context.scope_cid,
      context.effective_data_policy_cid,
      context.authority_scope_cid,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => {
      output.cancel()
      return Err(Output(issue))
    }
  }
  let artifact = match
    output.issue_artifact(
      context.invocation,
      context.retention,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => {
      output.cancel()
      return Err(Output(issue))
    }
  }
  let definition = output.definition().unwrap()
  let derivation = output.derivation().unwrap()
  let ordering = output.ordering().unwrap()
  let binding_schema_wire = output.result_schema_wire().unwrap()
  let fields = output.result_fields().unwrap()
  let row_count = output.row_count().unwrap()
  let content_bytes = output.content_bytes().unwrap().to_int64()
  if content_bytes < 1L || content_bytes > context.max_payload_bytes {
    output.cancel()
    return Err(InvalidOutputConfiguration)
  }
  let snapshot_result = match publication {
    None =>
      output
      .admit_captured_snapshot(max_wire_bytes, max_nodes, max_depth)
      .map_err(issue => NativePublicationOutputIssue::Output(issue))
    Some(original) => {
      guard content_bytes <= 2147483647L &&
        @local.sealed_capture_row_bound(output, fields, content_bytes)
        is Some(row_bytes) else {
        output.cancel()
        return Err(InvalidOutputConfiguration)
      }
      let stream_wire = store.supports_capture_wire_replay()
      @local.register_program_replayed_snapshot(
        original,
        output,
        artifact,
        row_bytes,
        stream_wire~,
      ).map_err(issue => NativePublicationOutputIssue::Preparation(issue))
    }
  }
  let snapshot = match snapshot_result {
    Ok(value) => value
    Err(issue) => {
      output.cancel()
      return Err(issue)
    }
  }
  let payload_request = match
    @payload.prepare_publication_payload_request(
      context.store_authority_cid,
      @publication.publication_contract_identity(context.publication_attempt),
      context.material_generation_cid,
      @publication.publication_contract_identity(definition),
      output.logical_relation_cid().unwrap(),
      output.result_schema_cid().unwrap(),
      @publication.publication_contract_identity(ordering),
      output.codec_contract_cid().unwrap(),
      content_bytes,
      row_count.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => {
      output.cancel()
      return Err(Payload(issue))
    }
  }
  if cancellation.observe_now() is Err(issue) {
    output.cancel()
    return Err(issue)
  }
  let payload = if staging is Some(staged) {
    match
      seal_staged_result_cancellable(
        staged,
        payload_request,
        Int32::min(max_depth, 64),
        cancellation,
      ) {
      Ok(value) => value
      Err(issue) => {
        output.cancel()
        return Err(issue)
      }
    }
  } else {
    let writer = match
      store.begin_run_payload(
        payload_request,
        context.publication_attempt,
        context.run_definition,
      ) {
      Ok(value) => value
      Err(issue) => {
        output.cancel()
        return Err(Store(issue))
      }
    }
    let replay = match output.replay() {
      Ok(value) => value
      Err(issue) => {
        output.cancel()
        return Err(cancel_writer_after_output_failure(writer, issue))
      }
    }
    let replay_chunk = () => {
      native_result_next(
        work_remaining,
        () => replay.rows_complete(),
        cancellation,
        (quantum, rows) => replay.advance_whole_rows(quantum, rows),
      )
    }
    let tail = () => {
      cancellation
      .observe_now()
      .map_err(issue => NativeResultCursorCancellation(issue))
      .bind(_ => {
        replay.finish().map_err(issue => NativeResultCursorFailure(issue))
      })
    }
    let appended = append_cancellable_result_stream(
      writer,
      cancellation,
      replay_chunk,
      tail,
      issue => NativeResultCursorCancellation(issue),
    )
    match appended {
      Ok(Ok(_)) => ()
      Ok(Err(NativeResultCursorFailure(issue))) => {
        replay.cancel()
        output.cancel()
        return Err(cancel_writer_after_output_failure(writer, issue))
      }
      Ok(Err(NativeResultCursorCancellation(issue))) => {
        replay.cancel()
        output.cancel()
        return Err(cancel_writer_after_save_cancellation(writer, issue))
      }
      Ok(Err(NativeResultCursorWorkLimit)) => {
        replay.cancel()
        output.cancel()
        return match writer.cancel() {
          Ok(_) => Err(TerminalWorkLimit)
          Err(issue) => Err(TerminalWorkCleanup(issue))
        }
      }
      Err(issue) => {
        replay.cancel()
        output.cancel()
        return Err(cancel_writer_after_store_failure(writer, issue))
      }
    }
    if cancellation.observe_now() is Err(issue) {
      output.cancel()
      return Err(cancel_writer_after_save_cancellation(writer, issue))
    }
    match writer.seal() {
      Ok(value) => value
      Err(issue) => {
        output.cancel()
        return Err(cancel_writer_after_store_failure(writer, issue))
      }
    }
  }
  let physical_matches = match output.content_cid() {
    Ok(expected) => expected == payload.physical_digest
    Err(_) => false
  }
  if staging is Some(_) && cancellation.observe_now() is Err(issue) {
    output.cancel()
    return Err(issue)
  }
  if payload.generation.size != content_bytes || !physical_matches {
    output.cancel()
    return Err(
      reclaim_after_store_failure(
        store,
        context.material_generation_cid,
        @store.DigestMismatch,
      ),
    )
  }
  let binding = match
    @publication.issue_durable_result_binding(
      context.run_definition,
      definition,
      context.invocation,
      artifact,
      ordering,
      context.retention,
      output.codec_contract_cid().unwrap(),
      fields,
      binding_schema_wire,
      payload.material_generation_cid,
      context.store_authority_cid,
      row_count.to_int64(),
      payload.generation.size,
      payload.physical_digest[7:].to_owned(),
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => {
      output.cancel()
      return Err(
        reclaim_after_binding_failure(
          store,
          context.material_generation_cid,
          issue,
        ),
      )
    }
  }
  output.cancel()
  Ok({
    definition,
    artifact,
    derivation,
    ordering,
    retention: context.retention,
    binding,
    binding_schema_wire,
    snapshot,
    payload,
  })
}

///|
/// Assemble the complete Run-bound chain from admitted Run evidence and the
/// exact Results already persisted by the standard native output path.
pub fn assemble_native_effect_free_publication(
  context : NativeEffectFreeRunContext,
  outputs : Array[NativePublishedOutput],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  publication~ : @local.ClientProgramPublication? = None,
) -> Result[
  NativeEffectFreePublicationEvidence,
  NativeRunPublicationAssemblyIssue,
] {
  assemble_native_effect_free_publication_owned(
    context,
    outputs,
    max_wire_bytes,
    max_nodes,
    max_depth,
    publication~,
  ).map(value => value.0)
}

///|
fn issue_native_effect_free_publication_records(
  context : NativeEffectFreeRunContext,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  content : Array[@publication.BoundContentGeneration],
  funding : NativePublicationRecordFunding?,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract),
  NativeRunPublicationAssemblyIssue,
] {
  if funding is Some(original) {
    original.capacity_refusal.val = None
  }
  let record_failure = (original : NativeRunPublicationAssemblyIssue) => {
    match funding.bind(original => original.capacity_refusal.val) {
      Some(PublicationCapacityExceeded(_) as refusal) =>
        NativeRunPublicationAssemblyIssue::Preparation(refusal)
      _ => original
    }
  }
  let manifest = match
    @publication.issue_result_manifest(
      context.run_definition,
      context.invocation,
      definitions,
      artifacts,
      wire_bytes,
      max_nodes,
      max_depth,
      funding=funding.map(original => original.manifest),
    ) {
    Ok(value) => value
    Err(issue) => return Err(record_failure(Manifest(issue)))
  }
  let receipt = match
    @publication.issue_effect_free_run_receipt(
      context.admission,
      context.run_definition,
      context.invocation,
      context.observation,
      definitions,
      artifacts,
      manifest,
      context.normalization_journal,
      context.binding_names,
      context.binding_digests,
      context.source_evidence,
      context.model_evidence,
      context.barrier_attempt_receipt_cids,
      wire_bytes,
      max_nodes,
      max_depth,
      content_generations=content,
      funding=funding.map(original => original.receipt),
    ) {
    Ok(value) => value
    Err(issue) => return Err(record_failure(Receipt(issue)))
  }
  Ok((manifest, receipt))
}

///|
fn assemble_native_effect_free_publication_owned(
  context : NativeEffectFreeRunContext,
  outputs : Array[NativePublishedOutput],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  publication~ : @local.ClientProgramPublication? = None,
  content~ : Array[@publication.BoundContentGeneration] = [],
  records~ : (
    @publication.CommittedPublicationLimits,
    NativePublicationRecordFunding,
  )? = None,
) -> Result[
  (NativeEffectFreePublicationEvidence, @local.ClientProgramCapture?),
  NativeRunPublicationAssemblyIssue,
] {
  if outputs.is_empty() || max_wire_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(InvalidAssembly)
  }
  let definitions = outputs.map(output => output.definition)
  let artifacts = outputs.map(output => output.artifact)
  let derivations = outputs.map(output => output.derivation)
  let orderings = outputs.map(output => output.ordering)
  // Results keep their individual Artifact and Binding. The commit takes a
  // set of retention contracts, which multiple Results may share by CID.
  let retentions : Array[@publication.PublicationContract] = Array(
    capacity=outputs.length(),
  )
  for output in outputs {
    if !@publication.append_unique_result_retention_evidence(
        retentions,
        output.retention,
      ) {
      return Err(InvalidAssembly)
    }
  }
  let bindings = outputs.map(output => output.binding)
  let binding_schema_wires = outputs.map(output => output.binding_schema_wire)
  let snapshots = outputs.map(output => output.snapshot)
  let wire_bytes = records
    .map(record => record.0.wire_bytes)
    .unwrap_or(max_wire_bytes)
  let (manifest, receipt) = match
    issue_native_effect_free_publication_records(
      context,
      definitions,
      artifacts,
      wire_bytes,
      max_nodes,
      max_depth,
      content,
      records.map(record => record.1),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut original_capture : @local.ClientProgramCapture? = None
  let captured_result = match publication {
    Some(original) => {
      if !context.source_advances.is_empty() {
        return Err(InvalidAssembly)
      }
      let capture = match
        @local.prepare_program_capture(
          original,
          context.run_definition,
          context.invocation,
          definitions,
          artifacts,
          manifest,
          receipt,
          snapshots,
          context.authoring,
          context.model_evidence,
          content~,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Preparation(issue))
      }
      original_capture = Some(capture)
      match @local.start_program_capture(capture) {
        Ok(_) => ()
        Err(issue) => {
          @local.cancel_program_capture(capture)
          return Err(Preparation(issue))
        }
      }
      let mut done = false
      while !done {
        match
          @local.advance_program_capture(
            capture,
            @publication.PUBLICATION_WORK_QUANTUM,
          ) {
          Ok((ready, _)) => done = ready
          Err(issue) => {
            @local.cancel_program_capture(capture)
            return Err(Preparation(issue))
          }
        }
      }
      @local.finish_program_capture(capture).map_err(issue => {
        @local.cancel_program_capture(capture)
        NativeRunPublicationAssemblyIssue::Preparation(issue)
      })
    }
    None =>
      @publication.issue_effect_free_captured_run(
        context.run_definition,
        context.invocation,
        definitions,
        artifacts,
        manifest,
        receipt,
        snapshots,
        context.source_advances,
        context.authoring,
        context.model_evidence,
        max_wire_bytes,
        max_nodes,
        max_depth,
        content_generations=content,
      ).map_err(issue => Capture(issue))
  }
  let captured_run = match captured_result {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(
    (
      {
        run_definition: context.run_definition,
        invocation: context.invocation,
        definitions,
        artifacts,
        derivations,
        orderings,
        retentions,
        bindings,
        binding_schema_wires,
        manifest,
        receipt,
        captured_run,
      },
      original_capture,
    ),
  )
}

///|
fn authorize(
  service : NativeRunPublicationService,
  intent : NativeRunPublicationIntent,
  run_definition : @publication.PublicationContract,
  request : @publication.PublicationContract,
  stage : String,
  index : @publication.PublicationContract?,
  observing_committed~ : Bool = false,
) -> Result[Unit, NativeRunPublicationIssue] {
  authorize_native_publication_request(
    service.authority,
    intent,
    run_definition,
    request,
    stage,
    index,
    observing_committed~,
  )
}

///|
fn authorize_native_publication_request(
  authority : NativeRunPublicationAuthority,
  intent : NativeRunPublicationIntent,
  run_definition : @publication.PublicationContract,
  request : @publication.PublicationContract,
  stage : String,
  index : @publication.PublicationContract?,
  observing_committed~ : Bool = false,
) -> Result[Unit, NativeRunPublicationIssue] {
  let context = match
    native_publication_request_context(intent, run_definition, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let index_cid = match (stage, index, observing_committed) {
    ("request", None, _) => None
    ("commit", Some(value), false) | ("return_committed", Some(value), _) => {
      let projected = match
        @publication.project_publication_index_audit(value) {
        Ok(value) => value
        Err(issue) => return Err(Projection(issue))
      }
      if projected.namespace_id != context.namespace_id ||
        projected.authority_scope_cid != context.authority_scope_cid ||
        projected.run_definition_cid != context.run_definition_cid ||
        projected.publication_request_cid != context.publication_request_cid {
        return Err(AccessDenied)
      }
      Some(@publication.publication_contract_identity(value))
    }
    _ => return Err(InvalidConfiguration)
  }
  let facts : NativeRunPublicationAuthorization = {
    stage,
    namespace_id: context.namespace_id,
    authority_scope_cid: context.authority_scope_cid,
    run_definition_cid: context.run_definition_cid,
    publication_request_cid: context.publication_request_cid,
    public_index_entry_cid: index_cid,
  }
  let allowed = if observing_committed &&
    authority.observe_committed is Some(observe) {
    observe(context, facts)
  } else {
    authorize_native_publication_facts(authority, context, facts)
  }
  if allowed {
    Ok(())
  } else {
    Err(AccessDenied)
  }
}

///|
fn native_publication_request_context(
  intent : NativeRunPublicationIntent,
  run_definition : @publication.PublicationContract,
  request : @publication.PublicationContract,
) -> Result[@publication.PublicationRequestContext, NativeRunPublicationIssue] {
  let context = match
    @publication.project_publication_request_context(request) {
    Ok(value) => value
    Err(_) => return Err(InvalidConfiguration)
  }
  if context.namespace_id != intent.namespace_id ||
    context.authority_scope_cid != intent.authority_scope_cid ||
    context.run_definition_cid !=
    @publication.publication_contract_identity(run_definition) ||
    context.publication_policy_cid != intent.publication_policy_cid ||
    context.publication_target_cid != intent.publication_target_cid {
    return Err(AccessDenied)
  }
  Ok(context)
}

///|
fn authorize_native_publication_facts(
  authority : NativeRunPublicationAuthority,
  context : @publication.PublicationRequestContext,
  facts : NativeRunPublicationAuthorization,
) -> Bool {
  if !(authority.authorize)(facts) {
    return false
  }
  match authority.request_authorize {
    Some(callback) => callback(context, facts)
    None => true
  }
}

///|
fn[T] store_result(
  result : Result[T, @store.NativePublicationStoreIssue],
) -> Result[T, NativeRunPublicationIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(Store(issue))
  }
}

///|
fn[T] issuance_result(
  result : Result[T, @publication.PublicationCommitIssuanceIssue],
) -> Result[T, NativeRunPublicationIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(Issuance(issue))
  }
}

///|
fn[T] projection_result(
  result : Result[T, @publication.DeliveryIssuanceIssue],
) -> Result[T, NativeRunPublicationIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(Projection(issue))
  }
}

///|
fn commit_result(
  result : Result[Unit, @publication.PublicationCommitIssue],
) -> Result[Unit, NativeRunPublicationIssue] {
  match result {
    Ok(_) => Ok(())
    Err(issue) => Err(Commit(issue))
  }
}

///|
/// Form the identity of this publication request before producing output.
/// Authorization and Store admission remain with the publication service.
pub fn NativeRunPublicationIntent::issue_request(
  self : Self,
  run_definition : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.PublicationContract, NativeRunPublicationIssue] {
  issuance_result(
    @publication.issue_publication_request(
      run_definition,
      definitions,
      self.namespace_id,
      self.authority_scope_cid,
      self.publication_policy_cid,
      self.publication_target_cid,
      self.requested_at,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ),
  )
}

///|
fn issue_request(
  service : NativeRunPublicationService,
  run_definition : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  intent : NativeRunPublicationIntent,
) -> Result[@publication.PublicationContract, NativeRunPublicationIssue] {
  intent.issue_request(
    run_definition,
    definitions,
    service.max_wire_bytes,
    service.max_nodes,
    service.max_depth,
  )
}

///|
/// Form the attempt for the same occurrence the existing publisher will save.
pub fn NativeRunPublicationOccurrence::issue_attempt(
  self : Self,
  request : @publication.PublicationContract,
  run_definition : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.PublicationContract, NativeRunPublicationIssue] {
  issuance_result(
    @publication.issue_publication_attempt(
      request,
      run_definition,
      self.attempt_id,
      self.fence_cid,
      self.external_idempotency_key,
      self.started_at,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ),
  )
}

///|
fn verify_original_publication_request(
  service : NativeRunPublicationService,
  run_definition : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
) -> Result[Unit, NativeRunPublicationIssue] {
  issue_request(service, run_definition, definitions, intent).bind(expected => {
    if @publication.publication_contract_identity(expected) ==
      @publication.publication_contract_identity(request) {
      Ok(())
    } else {
      Err(CommitConflict)
    }
  })
}

///|
fn verify_original_publication_attempt(
  service : NativeRunPublicationService,
  occurrence : NativeRunPublicationOccurrence,
  run_definition : @publication.PublicationContract,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
) -> Result[@publication.PublicationContract, NativeRunPublicationIssue] {
  occurrence
  .issue_attempt(
    request,
    run_definition,
    service.max_wire_bytes,
    service.max_nodes,
    service.max_depth,
  )
  .bind(expected => {
    if @publication.publication_contract_identity(expected) ==
      @publication.publication_contract_identity(attempt) {
      Ok(attempt)
    } else {
      Err(CommitConflict)
    }
  })
}

///|
pub fn NativeRunPublicationPreparation::publication_attempt(
  self : NativeRunPublicationPreparation,
) -> @publication.PublicationContract {
  self.attempt
}

///|
/// Admit the exact publication occurrence before output persistence. This
/// establishes the real attempt identity used by every payload request; it
/// does not claim that payloads, evidence, or a public index already exist.
pub fn prepare_effect_free_run_publication_native(
  service : NativeRunPublicationService,
  run_definition : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  intent : NativeRunPublicationIntent,
  occurrence : NativeRunPublicationOccurrence,
) -> Result[NativeRunPublicationPreparation, NativeRunPublicationIssue] {
  let request = match
    issue_request(service, run_definition, definitions, intent) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match authorize(service, intent, run_definition, request, "request", None) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let attempt = match
    occurrence.issue_attempt(
      request,
      run_definition,
      service.max_wire_bytes,
      service.max_nodes,
      service.max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  service
  .retain_save_entry(run_definition, attempt)
  .map(_ => { request, attempt, })
}

///|
fn validate_existing_commit(
  service : NativeRunPublicationService,
  evidence : NativeEffectFreePublicationEvidence,
  request : @publication.PublicationContract,
  index : @publication.PublicationContract,
  capture~ : @local.ClientProgramCapture? = None,
) -> Result[
  (@publication.PublicationContract, NativeRunPublicationResult),
  NativeRunPublicationIssue,
] {
  let projected = match
    projection_result(@publication.project_public_index_read(index)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let stored_request = match
    store_result(
      service.store.read_publication_contract(
        "publication_request",
        projected.publication_request_cid,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @publication.publication_contract_identity(stored_request) !=
    @publication.publication_contract_identity(request) {
    return Err(CommitConflict)
  }
  let stored_attempt = match
    store_result(
      service.store.read_publication_contract(
        "publication_attempt",
        projected.publication_attempt_cid,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let checked = match capture {
    Some(original) =>
      @local.check_program_commit_validation(
        original,
        evidence.run_definition,
        evidence.invocation,
        evidence.definitions,
        evidence.artifacts,
        evidence.derivations,
        evidence.orderings,
        evidence.retentions,
        evidence.bindings,
        evidence.manifest,
        evidence.receipt,
        evidence.captured_run,
        stored_request,
        stored_attempt,
        index,
      ).map_err(issue => NativeRunPublicationIssue::Preparation(issue))
    None =>
      commit_result(
        @publication.validate_effect_free_publication_commit_with_result_evidence(
          evidence.run_definition,
          evidence.invocation,
          evidence.definitions,
          evidence.artifacts,
          evidence.derivations,
          evidence.orderings,
          evidence.retentions,
          evidence.bindings,
          evidence.manifest,
          evidence.receipt,
          evidence.captured_run,
          stored_request,
          stored_attempt,
          index,
          service.max_wire_bytes,
          service.max_nodes,
          service.max_depth,
        ),
      )
  }
  match checked {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let result : NativeRunPublicationResult = {
    public_index_entry_cid: @publication.publication_contract_identity(index),
    publication_request_cid: projected.publication_request_cid,
    publication_attempt_cid: projected.publication_attempt_cid,
    committed: false,
    idempotent: true,
  }
  Ok((stored_attempt, result))
}

///|
fn inspect_existing_commit(
  service : NativeRunPublicationService,
  evidence : NativeEffectFreePublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
  capture~ : @local.ClientProgramCapture? = None,
) -> Result[
  (
    @publication.PublicationContract,
    @publication.PublicationContract,
    NativeRunPublicationResult,
  )?,
  NativeRunPublicationIssue,
] {
  let existing = match
    store_result(
      service.store.with_publication_read(fn(read) {
        read.inspect_committed_publication(
          intent.namespace_id,
          intent.authority_scope_cid,
          @publication.publication_contract_identity(evidence.run_definition),
          service.max_wire_bytes,
          service.max_nodes,
          service.max_depth,
        )
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match existing {
    None => Ok(None)
    Some(index) =>
      // This is a stored validator-admitted index, including a legitimate
      // earlier attempt of this original request. Do not expose unvalidated
      // retained references to the Host publication callback.
      validate_existing_commit(service, evidence, request, index, capture~).map(validated => {
          Some((validated.0, index, validated.1))
        },
      )
  }
}

///|
priv struct NativePublicationPublisherScope {
  store_authority : String
  current : () -> Bool
  authorize : (@publication.PublicationPublisherAuthorization) -> Bool
  denied : (@publication.PublicationPublisherIssue) -> NativeRunPublicationIssue
}

///|
fn native_publication_publisher_scope(
  service : NativeRunPublicationService,
  intent : NativeRunPublicationIntent,
  definition : @publication.PublicationContract,
  request : @publication.PublicationContract,
) -> Result[NativePublicationPublisherScope, NativeRunPublicationIssue] {
  let context = match
    native_publication_request_context(intent, definition, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (store_authority, _, _) = match
    store_result(service.store.custody_location()) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Map Common's current refusal back to the actual Store issue observed
  // during that same check. Do not re-enter the Store to describe a refusal.
  let current_issue : Ref[@store.NativePublicationStoreIssue?] = { val: None, }
  let denied = (issue : @publication.PublicationPublisherIssue) => {
    match issue {
      NotCurrent =>
        match current_issue.val {
          Some(issue) => NativeRunPublicationIssue::Store(issue)
          None => CommitFenceUnavailable
        }
      AccessDenied => NativeRunPublicationIssue::AccessDenied
      WrongContract | InvalidStore => InvalidConfiguration
      ReferenceMismatch | ForeignRequest => CommitConflict
    }
  }
  Ok({
    store_authority,
    current: () => {
      match (service.store_current)() {
        Ok(_) => true
        Err(issue) => {
          current_issue.val = Some(issue)
          false
        }
      }
    },
    authorize: fact => {
      authorize_native_publication_facts(service.authority, context, {
        stage: fact.stage,
        namespace_id: fact.namespace_id,
        authority_scope_cid: fact.authority_scope_cid,
        run_definition_cid: fact.run_definition_cid,
        publication_request_cid: fact.publication_request_cid,
        public_index_entry_cid: fact.public_index_entry_cid,
      })
    },
    denied,
  })
}

///|
fn NativePublicationPublisherScope::bind_attempt(
  self : NativePublicationPublisherScope,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
) -> Result[@publication.PublicationPublisherPort, NativeRunPublicationIssue] {
  @publication.install_publication_publisher_port(
    request,
    attempt,
    self.store_authority,
    self.current,
    self.authorize,
  ).map_err(self.denied)
}

///|
fn drive_native_publication_request(
  service : NativeRunPublicationService,
  evidence : NativeEffectFreePublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
  issue_attempt : () -> Result[
    @publication.PublicationContract,
    NativeRunPublicationIssue,
  ],
  committed_at : String,
  capture~ : @local.ClientProgramCapture? = None,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  let scope = match
    native_publication_publisher_scope(
      service,
      intent,
      evidence.run_definition,
      request,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication.drive_publication_publisher_request(
    request,
    scope.store_authority,
    scope.current,
    scope.authorize,
    scope.denied,
    () => inspect_existing_commit(service, evidence, intent, request, capture~),
    issue_attempt,
    (port, attempt) => {
      commit_new_effect_free_run_native(
        service,
        evidence,
        intent,
        request,
        attempt,
        committed_at,
        port,
        scope.store_authority,
        scope.denied,
        capture~,
      )
    },
  )
}

///|
fn commit_new_effect_free_run_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectFreePublicationEvidence,
  intent : NativeRunPublicationIntent,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  committed_at : String,
  port : @publication.PublicationPublisherPort,
  store_authority : String,
  denied : (@publication.PublicationPublisherIssue) -> NativeRunPublicationIssue,
  capture~ : @local.ClientProgramCapture? = None,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  let issued = match capture {
    None =>
      @publication.issue_public_index_entry(
        evidence.run_definition,
        evidence.invocation,
        evidence.manifest,
        evidence.receipt,
        evidence.captured_run,
        evidence.bindings,
        request,
        attempt,
        committed_at,
        service.max_wire_bytes,
        service.max_nodes,
        service.max_depth,
      )
    Some(_) =>
      match
        service.store.issue_public_index_entry_in_original_read(
          evidence.run_definition,
          evidence.invocation,
          evidence.manifest,
          evidence.receipt,
          evidence.captured_run,
          evidence.bindings,
          request,
          attempt,
          committed_at,
          service.max_wire_bytes,
          service.max_nodes,
          service.max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Store(issue))
      }
  }
  let index = match issuance_result(issued) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  (service.commit_guard)(write_access => {
    port.drive_commit(
      request,
      attempt,
      store_authority,
      index,
      denied,
      () => {
        (write_access.apply)(request, attempt, write => {
          write.commit_publication(
            evidence.run_definition,
            evidence.invocation,
            evidence.definitions,
            evidence.artifacts,
            evidence.derivations,
            evidence.orderings,
            evidence.retentions,
            evidence.bindings,
            evidence.binding_schema_wires,
            evidence.manifest,
            evidence.receipt,
            evidence.captured_run,
            request,
            attempt,
            index,
            service.max_wire_bytes,
            service.max_nodes,
            service.max_depth,
            capture~,
          )
        })
      },
      () => {
        inspect_existing_commit(service, evidence, intent, request, capture~)
      },
    )
  })
}

///|
pub fn native_run_publication_store_commit_access(
  store : @store.Store,
) -> NativeRunPublicationCommitAccess {
  {
    apply: (request, attempt, write) => {
      native_publication_physical_commit(
        store.with_publication_write(write),
        request,
        attempt,
      )
    },
  }
}

///|
/// A refused commit still reaches the publisher's normal reducer and fence.
pub fn native_run_publication_refused_commit_access(
  issue : NativeRunPublicationIssue,
) -> NativeRunPublicationCommitAccess {
  { apply: (_, _, _) => Refused(issue), }
}

///|
pub fn native_run_publication_journal_commit_access(
  store : @store.Store,
  journal : @sqlite.NativeStoreWrite,
  context : (@publication.PublicationContract) -> Result[
    @publication_host.CommittedReadContext,
    NativeRunPublicationIssue,
  ],
  retain_confirmation~ : ((@publication.CommittedPublicationConfirmation) -> Unit)? = None,
) -> NativeRunPublicationCommitAccess {
  {
    apply: (request, attempt, write) => {
      match context(request) {
        Ok(context) =>
          native_publication_physical_commit(
            store.with_journal_publication_write(
              journal,
              write,
              committed_context=Some(context),
              retain_confirmation~,
            ),
            request,
            attempt,
            journal_write=true,
          )
        Err(issue) => Refused(issue)
      }
    },
  }
}

///|
// Only a visible conflict after the Store's original return can request an
// observation. Routing, cleanup and Database errors retain their full cause;
// a conflict nested in a cleanup error is not a confirmed Store response.
fn native_publication_physical_commit(
  committed : Result[
    @store.NativePublicationCommit,
    @store.NativePublicationStoreIssue,
  ],
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  journal_write~ : Bool = false,
) -> @publication.PublicationPublisherPhysicalCommit[
  NativeRunPublicationResult,
  NativeRunPublicationIssue,
] {
  match committed {
    Ok(value) =>
      Committed({
        public_index_entry_cid: value.public_index_entry_cid,
        publication_request_cid: @publication.publication_contract_identity(
          request,
        ),
        publication_attempt_cid: @publication.publication_contract_identity(
          attempt,
        ),
        committed: value.committed,
        idempotent: value.idempotent,
      })
    Err(@store.PublicationCommitConflict) if journal_write =>
      Refused(CommitConflict)
    Err(@store.PublicationCommitConflict) =>
      DefiniteIndexConflict(CommitConflict)
    Err(
      @store.OperationRouting(_, _)
      | @store.OperationCleanup(_, _)
      | @store.Database(_) as issue,
    ) => Unknown(Store(issue))
    Err(issue) => Refused(Store(issue))
  }
}

///|
/// Commit a prepared occurrence after every Result payload and Run-bound
/// evidence contract exists. The preparation is re-derived and compared, so
/// a foreign request or attempt cannot be substituted between the two phases.
pub fn commit_prepared_effect_free_run_publication_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectFreePublicationEvidence,
  intent : NativeRunPublicationIntent,
  occurrence : NativeRunPublicationOccurrence,
  preparation : NativeRunPublicationPreparation,
  capture~ : @local.ClientProgramCapture? = None,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  if evidence.bindings.length() != evidence.binding_schema_wires.length() {
    return Err(InvalidConfiguration)
  }
  match
    verify_original_publication_request(
      service,
      evidence.run_definition,
      evidence.definitions,
      intent,
      preparation.request,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  drive_native_publication_request(
    service,
    evidence,
    intent,
    preparation.request,
    () => {
      verify_original_publication_attempt(
        service,
        occurrence,
        evidence.run_definition,
        preparation.request,
        preparation.attempt,
      )
    },
    occurrence.committed_at,
    capture~,
  )
}

///|
/// Publish one complete Effect-free Run. The method reconciles an existing
/// scoped commit before issuing a new occurrence. A concurrent winner is
/// re-read and validated instead of being replaced or silently retried.
pub fn publish_effect_free_run_native(
  service : NativeRunPublicationService,
  evidence : NativeEffectFreePublicationEvidence,
  intent : NativeRunPublicationIntent,
  occurrence : NativeRunPublicationOccurrence,
) -> Result[NativeRunPublicationResult, NativeRunPublicationIssue] {
  if evidence.bindings.length() != evidence.binding_schema_wires.length() {
    return Err(InvalidConfiguration)
  }
  let request = match
    issue_request(
      service,
      evidence.run_definition,
      evidence.definitions,
      intent,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  drive_native_publication_request(
    service,
    evidence,
    intent,
    request,
    () => {
      occurrence.issue_attempt(
        request,
        evidence.run_definition,
        service.max_wire_bytes,
        service.max_nodes,
        service.max_depth,
      )
    },
    occurrence.committed_at,
  )
}
