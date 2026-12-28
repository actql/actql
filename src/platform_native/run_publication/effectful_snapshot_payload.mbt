///|
/// Only the physical-output facts consumed by restored snapshot persistence.
/// Computation, policy and input relations remain in the original admitted
/// artifact/derivation; this caller cannot fabricate unused issuer fields.
pub(all) struct NativeEffectfulSnapshotOutputContext {
  run_definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  retention : @publication.PublicationContract
  publication_attempt : @publication.PublicationContract
  store_authority_cid : String
  material_generation_cid : String
  max_payload_bytes : Int64
}

///|
/// Physical binding only: original Result definitions/artifacts are retained,
/// never reissued from Preview or a new computation.
pub(all) struct NativePublishedEffectfulResult {
  binding : @publication.PublicationContract
  binding_schema_wire : String
  payload : @store.NativePublicationPayloadInfo
}

///|
/// The adopted publication ceiling applies to the checked payload's exact
/// encoded size. Equality is allowed in both admission and persistence.
pub fn effectful_result_payload_exceeds_limit(
  payload_bytes : Int32,
  max_payload_bytes : Int64,
) -> Bool {
  payload_bytes.to_int64() > max_payload_bytes
}

///|
/// Persist the transferred SAME fully validated snapshot through the existing
/// Store payload owner. The caller's original Read funds the full serializer
/// extent before entry and retains failed child custody until real cleanup.
pub fn persist_effectful_result_snapshot_native(
  store : @store.Store,
  snapshot : @publication.CapturedResultSnapshot,
  context : NativeEffectfulSnapshotOutputContext,
  ordering : @publication.PublicationContract,
  result_schema_wire : String,
  codec_contract_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  schema_original~ : @publication.CapturedEffectDependencyBody? = None,
  save_service~ : NativeRunPublicationService? = None,
) -> Result[NativePublishedEffectfulResult, NativePublicationOutputIssue] {
  let (definition, logical, schema, rows, bytes) = @publication.captured_result_snapshot_payload_identity(
    snapshot,
  )
  if bytes < 1 ||
    effectful_result_payload_exceeds_limit(bytes, context.max_payload_bytes) ||
    max_wire_bytes < 1 ||
    max_nodes < 1 ||
    max_depth < 1 {
    return Err(InvalidOutputConfiguration)
  }
  let request = match
    @payload.prepare_publication_payload_request(
      context.store_authority_cid,
      @publication.publication_contract_identity(context.publication_attempt),
      context.material_generation_cid,
      definition,
      logical,
      schema,
      @publication.publication_contract_identity(ordering),
      codec_contract_cid,
      bytes.to_int64(),
      rows.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Payload(issue))
  }
  if save_service is Some(service) && !physical_equal(service.store, store) {
    return Err(InvalidOutputConfiguration)
  }
  let cancellation : NativeSaveCancellation = {
    observe: save_service.bind(service => service.save_cancellation),
    cadence: @publication_host.client_save_cancellation_cadence(),
  }
  if cancellation.observe_now() is Err(issue) {
    return Err(issue)
  }
  let writer = match
    store.begin_run_payload(
      request,
      context.publication_attempt,
      context.run_definition,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  let stream = match
    @publication.start_captured_result_snapshot_payload(
      snapshot,
      Int32::min(65536, bytes),
    ) {
    Ok(value) => value
    Err(issue) =>
      return match writer.cancel() {
        Ok(_) => Err(Snapshot(issue))
        Err(cleanup) => Err(SnapshotCleanup(issue, cleanup))
      }
  }
  let appended = append_cancellable_result_stream(
    writer,
    cancellation,
    () => {
      stream
      .next()
      .map_err(issue => NativePublicationOutputIssue::Snapshot(issue))
      .bind(chunk => cancellation.check(0, 1).map(_ => chunk))
    },
    () => cancellation.observe_now().map(_ => ""),
    issue => issue,
  )
  match appended {
    Ok(Ok(_)) => ()
    Ok(Err(Snapshot(issue))) => {
      stream.cancel()
      return match writer.cancel() {
        Ok(_) => Err(Snapshot(issue))
        Err(cleanup) => Err(SnapshotCleanup(issue, cleanup))
      }
    }
    Ok(Err(issue)) => {
      stream.cancel()
      return Err(cancel_writer_after_save_cancellation(writer, issue))
    }
    Err(issue) => {
      stream.cancel()
      return Err(cancel_writer_after_store_failure(writer, issue))
    }
  }
  if cancellation.observe_now() is Err(issue) {
    return Err(cancel_writer_after_save_cancellation(writer, issue))
  }
  let payload = match writer.seal() {
    Ok(value) => value
    Err(issue) => return Err(cancel_writer_after_store_failure(writer, issue))
  }
  let binding = match
    bind_sealed_effectful_result_snapshot_native(
      snapshot,
      context,
      ordering,
      result_schema_wire,
      codec_contract_cid,
      payload,
      max_wire_bytes,
      max_nodes,
      max_depth,
      schema_original~,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        reclaim_after_binding_failure(
          store,
          context.material_generation_cid,
          issue,
        ),
      )
  }
  Ok({ binding, binding_schema_wire: result_schema_wire, payload, })
}

///|
/// Bind the same sealed output from either the writer's return or a retained
/// Store observation. This never opens a writer or serializes the snapshot.
pub fn bind_sealed_effectful_result_snapshot_native(
  snapshot : @publication.CapturedResultSnapshot,
  context : NativeEffectfulSnapshotOutputContext,
  ordering : @publication.PublicationContract,
  result_schema_wire : String,
  codec_contract_cid : String,
  payload : @store.NativePublicationPayloadInfo,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  schema_original~ : @publication.CapturedEffectDependencyBody? = None,
) -> Result[
  @publication.PublicationContract,
  @publication.DurableResultBindingIssue,
] {
  let (definition, logical, schema, rows, bytes) = @publication.captured_result_snapshot_payload_identity(
    snapshot,
  )
  guard @publication.captured_result_snapshot_reference(snapshot)
    is Some(reference) else {
    return Err(@publication.DurableBindingInvalidPhysicalIdentity)
  }
  if payload.material_generation_cid != context.material_generation_cid ||
    payload.publication_attempt_cid !=
    @publication.publication_contract_identity(context.publication_attempt) ||
    payload.result_definition_cid != definition ||
    payload.logical_relation_cid != logical ||
    payload.result_schema_cid != schema ||
    payload.ordering_evidence_cid !=
    @publication.publication_contract_identity(ordering) ||
    payload.durable_codec_cid != codec_contract_cid ||
    payload.row_count != rows.to_int64() ||
    payload.generation.size != bytes.to_int64() ||
    payload.physical_digest != "sha256:" + reference.physical_sha256 {
    return Err(@publication.DurableBindingInvalidPhysicalIdentity)
  }
  @publication.issue_durable_result_binding_from_snapshot(
    snapshot,
    context.run_definition,
    context.invocation,
    ordering,
    context.retention,
    codec_contract_cid,
    result_schema_wire,
    payload.material_generation_cid,
    context.store_authority_cid,
    bytes,
    payload.physical_digest[7:].to_owned(),
    max_wire_bytes,
    max_nodes,
    max_depth,
    schema_original~,
  )
}
