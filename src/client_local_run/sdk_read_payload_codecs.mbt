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
    max_row_bytes > max_bytes ||
    input_chunk_bytes < 1 ||
    input_chunk_bytes > max_bytes {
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
    () => {
      validate_local_sdk_payload_encoding_source_current(
        source, account, finite, selection, host_adoption_cid, owner, view, first,
        result_name, format, attempt_id, observed_at, max_results, read, current,
      )
    },
  )
}

///|
/// Read and validate the original schema, then check the selected delivery
/// again before constructing either conversion owner.
fn[E] prepare_sdk_payload_codecs_with_current(
  original : @publication.CommittedResultRead,
  format : String,
  max_row_bytes : Int32,
  input_chunk_bytes : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  check_current : () -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]],
  reserve~ : ((Int32, Int32, String, Array[String]) -> Int32?)? = None,
  retain_serializer~ : ((@publication.ResultDeliverySerializer) -> Bool)? = None,
) -> Result[
  (@publication.DurableResultRowFrames, @publication.ResultDeliverySerializer),
  LocalSDKReadPayloadCodecIssue[E],
] {
  if original.byte_count < 0L ||
    original.byte_count > 2147483647L ||
    original.row_count < 0L ||
    original.row_count > 2147483647L {
    return Err(InvalidLimits)
  }
  let schema = match
    read(
      @publication.PUBLICATION_STORE_SCHEMA_NAMESPACE,
      original.result_schema_cid,
    ) {
    Err(issue) => return Err(Observation(issue))
    Ok(None) => return Err(ChangedOriginal)
    Ok(Some(row)) => {
      if row.key != original.result_schema_cid ||
        row.revision != 0L ||
        row.body.length() > 65536 {
        return Err(ChangedOriginal)
      }
      @utf8.decode(row.body) catch {
        _ => return Err(ChangedOriginal)
      }
    }
  }
  match
    @publication.validate_result_schema_wire(
      original.result_schema_cid,
      schema,
      65536,
      8192,
      64,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Schema(issue))
  }
  // Schema observation can change current authority or the streaming head.
  // Recheck the live phase once before allocating the connected codecs.
  match check_current() {
    Ok(_) => ()
    Err(Original(Observation(issue))) => return Err(Store(Observation(issue)))
    Err(issue) => return Err(issue)
  }
  let window = match reserve {
    Some(fund) =>
      match
        fund(
          original.byte_count.to_int(),
          original.row_count.to_int(),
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
      max_row_bytes,
      // The canonical READ reserves the same row's observed node count before
      // encoding. The schema above still uses its separate 8192-node limit.
      if reserve is Some(_) {
        max_row_bytes
      } else {
        8192
      },
      64,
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
      original.byte_count.to_int(),
      original.row_count.to_int(),
      max_row_bytes,
      64,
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
