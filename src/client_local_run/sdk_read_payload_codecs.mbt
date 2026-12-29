///|
pub(all) enum LocalSDKReadPayloadCodecIssue[E] {
  Original(LocalSDKReadDeliveryObservationIssue[E])
  Store(LocalSDKReadStoreIssue[E])
  Observation(E)
  ChangedOriginal
  InvalidLimits
  Schema(@publication.DeliveryIssuanceIssue)
  Serialization(@publication.DeliverySerializationIssue)
  Frames(@publication.DurableResultRowFrameIssue)
}

///|
/// Select the existing row-framing and serialization Owners for the original
/// first delivery. This does not open a payload, confirm a sink, renew a grant,
/// acknowledge a Store write or permit replay. The caller must retain the
/// original first-installation custody and reserve its codec workspace before
/// construction; current physical generation and byte disclosure remain separate.
pub fn[E] prepare_local_sdk_read_payload_codecs_for_source(
  source : LocalSDKReadSource,
  account : @authorization.AdmittedAccountConfiguration,
  finite : @host.ClientLocalRunPolicyOriginal,
  selection : @publication.LocalSDKResultReadSelection,
  host_adoption_cid : String,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  first : LocalSDKReadDeliveryPreparation,
  result_name : String,
  format : String,
  attempt_id : String,
  observed_at : String,
  max_results : Int32,
  max_row_bytes : Int32,
  input_chunk_bytes : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[
  (@publication.DurableResultRowFrames, @publication.ResultDeliverySerializer),
  LocalSDKReadPayloadCodecIssue[E],
] {
  let (_, _, _, _, _, max_bytes, _) = @publication.local_sdk_result_read_selection_parameters(
    selection,
  )
  if max_row_bytes < 1 ||
    max_row_bytes.to_int64() > max_bytes ||
    input_chunk_bytes < 1 ||
    input_chunk_bytes.to_int64() > max_bytes {
    return Err(InvalidLimits)
  }
  match current() {
    Err(issue) => return Err(Store(Observation(issue)))
    Ok(_) => ()
  }
  match
    check_sdk_payload_binding(
      source, account, finite, selection, host_adoption_cid, view, first, result_name,
      format, attempt_id,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match source.validate_view(owner, view) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(_) => ()
  }
  prepare_sdk_payload_codecs_with_current(
    first.materials.read,
    format,
    max_row_bytes,
    input_chunk_bytes,
    read,
    check_current=Some(() => {
      validate_local_sdk_payload_encoding_source_current(
        source, account, finite, selection, host_adoption_cid, owner, view, first,
        result_name, format, attempt_id, observed_at, max_results, read, current,
      )
    }),
  )
}

///|
/// Read and validate the original schema before constructing either codec.
/// The Wasm SDK also checks its separate original Read at this boundary.
fn[E] prepare_sdk_payload_codecs_with_current(
  original : @publication.CommittedResultRead,
  format : String,
  max_row_bytes : Int32,
  input_chunk_bytes : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  check_current~ : (() -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]])? = None,
  reserve~ : ((Int64, Int64, String, Array[String]) -> Int32?)? = None,
  retain_serializer~ : ((@publication.ResultDeliverySerializer) -> Bool)? = None,
) -> Result[
  (@publication.DurableResultRowFrames, @publication.ResultDeliverySerializer),
  LocalSDKReadPayloadCodecIssue[E],
] {
  if original.byte_count < 0L || original.row_count < 0L {
    return Err(InvalidLimits)
  }
  let schema_limits : @publication.CommittedPublicationLimits = {
    wire_bytes: @host.CLIENT_RESULT_METADATA_BYTES,
    nodes: 8192,
    depth: 64,
  }
  let schema = match
    @host.read_client_publication_store_wire(
      target => {
        read(target.key.namespace_name, target.key.key).map_err(issue => {
          LocalSDKReadPayloadCodecIssue::Observation(issue)
        })
      },
      @host.ReadPublicationSchema(
        original.result_schema_cid,
        schema_limits.wire_bytes.to_int64(),
        Some(0L),
      ),
      LocalSDKReadPayloadCodecIssue::ChangedOriginal,
    ) {
    Err(issue) => return Err(issue)
    Ok(Some(wire)) => wire
    Ok(None) => return Err(ChangedOriginal)
  }
  match
    @publication.validate_result_schema_wire(
      original.result_schema_cid,
      schema,
      schema_limits.wire_bytes,
      schema_limits.nodes,
      schema_limits.depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Schema(issue))
  }
  if check_current is Some(check) {
    match check() {
      Ok(_) => ()
      Err(Original(Observation(issue))) => return Err(Store(Observation(issue)))
      Err(issue) => return Err(issue)
    }
  }
  let window = match reserve {
    Some(fund) =>
      match
        fund(
          original.byte_count,
          original.row_count,
          schema,
          original.result_fields,
        ) {
        Some(window) if window > 0 && window <= input_chunk_bytes => window
        _ => return Err(InvalidLimits)
      }
    None => input_chunk_bytes
  }
  let serializer = match
    @publication.prepare_result_delivery_serializer(
      format,
      schema,
      original.result_fields,
      schema_limits,
      {
        wire_bytes: max_row_bytes,
        // The canonical READ reserves the observed row nodes before encoding.
        nodes: if reserve is Some(_) {
          max_row_bytes
        } else {
          schema_limits.nodes
        },
        depth: schema_limits.depth,
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Serialization(issue))
  }
  if retain_serializer is Some(retain) && !retain(serializer) {
    return Err(InvalidLimits)
  }
  let build = if reserve is Some(_) {
    @publication.prepare_growing_durable_result_row_frames
  } else {
    @publication.prepare_durable_result_row_frames
  }
  let frames = match
    build(
      original.byte_count,
      original.row_count,
      max_row_bytes,
      schema_limits.depth,
      window,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Frames(issue))
  }
  Ok((frames, serializer))
}

///|
/// Existing live-run entry preserves its original preflight/current checks.
pub fn[E] prepare_local_sdk_read_payload_codecs(
  preflight : LocalPublicationPreflight,
  account : @authorization.AdmittedAccountConfiguration,
  finite : @host.ClientLocalRunPolicyOriginal,
  selection : @publication.LocalSDKResultReadSelection,
  host_adoption_cid : String,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  first : LocalSDKReadDeliveryPreparation,
  result_name : String,
  format : String,
  attempt_id : String,
  observed_at : String,
  max_results : Int32,
  max_row_bytes : Int32,
  input_chunk_bytes : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[
  (@publication.DurableResultRowFrames, @publication.ResultDeliverySerializer),
  LocalSDKReadPayloadCodecIssue[E],
] {
  prepare_local_sdk_read_payload_codecs_for_source(
    live_sdk_read_source(preflight, selection~),
    account,
    finite,
    selection,
    host_adoption_cid,
    owner,
    view,
    first,
    result_name,
    format,
    attempt_id,
    observed_at,
    max_results,
    max_row_bytes,
    input_chunk_bytes,
    read,
    current,
  )
}
