///|
/// Transport aggregation of the existing framing, serialization and sink
/// Owners. It makes no authorization, Run, recovery or durable Store decision.
struct LocalSDKPayloadEncoding {
  frames : @publication.DurableResultRowFrames
  serializer : @publication.ResultDeliverySerializer
  sink : @publication.DeliverySinkProgress
  source_hash : @sha.Hasher
  materials : @publication.ObservedResultReadMaterials
  first : LocalSDKReadDeliveryPreparation
  max_bytes : Int32
  mut saved_read : LocalSDKSavedRead?
  mut prefix : Bytes?
  mut chunk_pending : Bool
  mut issue : LocalSDKPayloadEncodingIssue?
  mut terminal : LocalSDKDeliveryTerminal?
}

///|
/// Active readers for the exact Saved Run and its separate Publication Store.
pub(all) struct LocalSDKSavedRead {
  journal : (Int64, @host.ClientJournalOriginalDataStamp, Int64)
  publication : (Int64, @host.ClientJournalOriginalDataStamp, Int64)
}

///|
fn LocalSDKSavedRead::is_current(self : LocalSDKSavedRead) -> Bool {
  let (journal, journal_stamp, journal_returned) = self.journal
  let (publication, publication_stamp, publication_returned) = self.publication
  !journal_stamp.same_physical_database(publication_stamp) &&
  journal_stamp.matches_read_return(journal, journal_returned) &&
  publication_stamp.matches_read_return(publication, publication_returned)
}

///|
#derive(Eq, Debug)
pub(all) enum LocalSDKPayloadEncodingIssue {
  Frames(@publication.DurableResultRowFrameIssue)
  Serialization(@publication.DeliverySerializationIssue)
  Sink(@publication.DeliverySinkProgressIssue)
  ContentMismatch
  CapacityExceeded
  HashFailure
  Receipt(@publication.DeliveryIssuanceIssue)
}

///|
/// The caller keeps the genuine first preparation/current/physical loans and
/// has already reserved codec workspace. Construction is not byte permission.
fn prepare_local_sdk_payload_encoding(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  first : LocalSDKReadDeliveryPreparation,
  codecs : (
    @publication.DurableResultRowFrames,
    @publication.ResultDeliverySerializer,
  ),
  result_name : String,
  max_results : Int32,
  max_bytes : Int32,
) -> Result[LocalSDKPayloadEncoding, LocalSDKPayloadEncodingIssue] {
  if max_bytes < 1 ||
    !@publication.result_read_grant_allows_bytes(first.grant, max_bytes) {
    return Err(CapacityExceeded)
  }
  let materials = match
    owner.observed_result_read_materials(view, result_name, max_results) {
    Ok(value) => value
    Err(_) => return Err(ContentMismatch)
  }
  let prefix = match @publication.begin_result_delivery_bytes(codecs.1) {
    Ok(value) => value
    Err(issue) => return Err(Serialization(issue))
  }
  let sink = match
    @publication.prepare_delivery_sink_progress(max_bytes.to_int64()) {
    Ok(value) => value
    Err(issue) => return Err(Sink(issue))
  }
  Ok({
    frames: codecs.0,
    serializer: codecs.1,
    sink,
    source_hash: @sha.hasher(),
    materials,
    first,
    max_bytes,
    saved_read: None,
    prefix: Some(prefix),
    chunk_pending: false,
    issue: None,
    terminal: None,
  })
}

///|
pub(all) enum LocalSDKPayloadPreparationIssue[E] {
  FirstDeliveryUnconfirmed
  Codecs(LocalSDKReadPayloadCodecIssue[E])
  Encoding(LocalSDKPayloadEncodingIssue)
}

///|
/// Only the original validated selection/schema can create this encoder. A
/// caller cannot pair an arbitrary serializer with a retained attempt and
/// thereby issue a receipt for a different serialization contract.
pub fn[E] prepare_local_sdk_payload_encoding_for_source(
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
  saved_read~ : LocalSDKSavedRead? = None,
) -> Result[LocalSDKPayloadEncoding, LocalSDKPayloadPreparationIssue[E]] {
  guard first.first_phase is CommittedFirstDelivery else {
    return Err(FirstDeliveryUnconfirmed)
  }
  let codecs = match
    prepare_local_sdk_read_payload_codecs_for_source(
      source, account, finite, selection, host_adoption_cid, owner, view, first,
      result_name, format, attempt_id, observed_at, max_results, max_row_bytes, input_chunk_bytes,
      read, current,
    ) {
    Ok(codecs) => codecs
    Err(issue) => return Err(Codecs(issue))
  }
  let (_, _, _, _, _, max_bytes, _) = @publication.local_sdk_result_read_selection_parameters(
    selection,
  )
  prepare_local_sdk_payload_encoding(
    owner, view, first, codecs, result_name, max_results, max_bytes,
  )
  .map(encoding => {
    if source.origin is Saved(_) &&
      saved_read is Some(read) &&
      read.is_current() {
      encoding.saved_read = saved_read
    }
    encoding
  })
  .map_err(issue => Encoding(issue))
}

///|
fn[E] check_sdk_payload_binding(
  source : LocalSDKReadSource,
  account : @authorization.AdmittedAccountConfiguration,
  finite : @host.ClientLocalRunPolicyOriginal,
  selection : @publication.LocalSDKResultReadSelection,
  host_adoption_cid : String,
  view : @publication.PublicationCommitReadView,
  first : LocalSDKReadDeliveryPreparation,
  result_name : String,
  format : String,
  attempt_id : String,
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  match
    validate_sdk_read_original_binding(
      source, account, finite, selection, host_adoption_cid, result_name, format,
      attempt_id,
    ) {
    Err(issue) => return Err(Original(Store(Preparation(issue))))
    Ok(_) => ()
  }
  if !physical_equal(first.view, view) ||
    first.account_cid != account.configuration_cid() ||
    first.request_scope != @host.client_request_scope_cid(source.request()) ||
    first.result_name != result_name ||
    first.format != format ||
    first.attempt_key != @sha.hex(@utf8.encode(attempt_id)) ||
    first.usage_key != @publication.publication_contract_identity(first.grant) {
    return Err(ChangedOriginal)
  }
  Ok(())
}

///|
/// Advance the retained first delivery against fresh mutable observations.
/// The original grant, attempt, and Result were admitted when preparing the
/// first write. Cold history lookup cannot supply this preparation.
pub fn[E] validate_local_sdk_payload_encoding_source_current(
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
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  saved_read~ : (LocalSDKPayloadEncoding, LocalSDKSavedRead)? = None,
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  match current() {
    Err(issue) => return Err(Original(Observation(issue)))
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
  let eligible_read = if saved_read is Some((encoding, read)) &&
    source.origin is Saved(_) &&
    physical_equal(encoding.first, first) &&
    read.is_current() {
    Some((encoding, read))
  } else {
    None
  }
  let reuses = eligible_read is Some((encoding, read)) &&
    encoding.matches_saved_read(read)
  if !reuses {
    match observe_sdk_delivery_rows(first, read) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  match current() {
    Err(issue) => return Err(Original(Store(Observation(issue))))
    Ok(_) => ()
  }
  match source.validate_current(account, result_name) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(_) => ()
  }
  match source.validate_view(owner, view) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(_) => ()
  }
  let actual = match
    owner.observed_result_read_materials(view, result_name, max_results) {
    Err(issue) => return Err(Store(Preparation(StoredChain(issue))))
    Ok(materials) => materials
  }
  if @publication.publication_contract_identity(actual.index) !=
    @publication.publication_contract_identity(first.materials.index) {
    return Err(ChangedOriginal)
  }
  let expires_at = @host.client_local_run_policy_original_read_expires_at(
    finite,
  )
  match
    sdk_read_original_available(
      first.materials,
      result_name,
      expires_at,
      observed_at,
    ) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(_) => ()
  }
  if !@publication.result_read_grant_valid_at(first.grant, observed_at) {
    return Err(Store(Preparation(Expired)))
  }
  if eligible_read is Some((encoding, read)) {
    // An exact reobservation can establish facts under the new marks.
    // Successive callers must prove the actual return of both active Reads.
    if reuses && !encoding.matches_saved_read(read) {
      return Err(ChangedOriginal)
    }
    if read.is_current() {
      encoding.saved_read = Some(read)
    }
  }
  Ok(())
}

///|
/// Require both original Reads. Each changes independently, and must attest
/// the completed previous Read before handing over its retained facts.
pub fn LocalSDKPayloadEncoding::matches_saved_read(
  self : LocalSDKPayloadEncoding,
  read : LocalSDKSavedRead,
) -> Bool {
  self.saved_read is Some(original) &&
  read.is_current() &&
  same_saved_store_read(original.journal, read.journal) &&
  same_saved_store_read(original.publication, read.publication)
}

///|
fn same_saved_store_read(
  original : (Int64, @host.ClientJournalOriginalDataStamp, Int64),
  current : (Int64, @host.ClientJournalOriginalDataStamp, Int64),
) -> Bool {
  let (origin, observed, _) = original
  let (reader, stamp, returned) = current
  (origin == reader || (origin == returned && returned < reader)) &&
  observed.same_original_data(stamp)
}

///|
fn[E] observe_sdk_delivery_rows(
  first : LocalSDKReadDeliveryPreparation,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  let attempt = @publication.publication_contract_identity(first.attempt)
  let evidence = first.evidence
  // Compare the original attempt mapping and current egress evidence, then
  // observe usage and the streaming head in this physical read phase.
  for
    (table, key, revision, body) in [
      (
        @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
        first.attempt_key,
        0L,
        @publication.publication_store_contract_pointer(first.attempt),
      ),
      (
        @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
        evidence.key,
        evidence.revision,
        evidence.body,
      ),
    ] {
    match read(table, key) {
      Err(issue) => return Err(Original(Observation(issue)))
      Ok(None) if table ==
        @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE =>
        return Err(Original(MissingAttempt))
      Ok(None) => return Err(Store(MissingEvidence))
      Ok(Some(row)) if row.key == key &&
        row.revision == revision &&
        row.body == body => ()
      Ok(Some(_)) => return Err(ChangedOriginal)
    }
  }
  let usage = match
    read(@publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE, first.usage_key) {
    Err(issue) => return Err(Original(Observation(issue)))
    Ok(Some(row)) if row.key == first.usage_key &&
      row.revision >= 0L &&
      row.body.length() <= 65536 => row
    Ok(None) => return Err(Original(MissingOriginal))
    Ok(Some(_)) => return Err(ChangedOriginal)
  }
  let usage_wire = @utf8.decode(usage.body) catch {
    @utf8.Malformed(_) => return Err(ChangedOriginal)
  }
  let claimed = match
    @publication.prepare_delivery_grant_usage_claim(
      first.grant,
      Some(usage_wire),
      first.attempt,
      65536,
      8192,
      64,
    ) {
    Err(issue) => return Err(Original(Usage(issue)))
    Ok(value) => value
  }
  if @publication.delivery_grant_usage_claim_is_new(claimed) {
    return Err(Original(MissingOriginal))
  }
  match read(@publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE, attempt) {
    Err(issue) => return Err(Original(Observation(issue)))
    Ok(Some(row)) if row.key == attempt &&
      row.revision == 0L &&
      row.body ==
      @utf8.encode(@publication.publication_contract_json(first.streaming)) =>
      ()
    Ok(_) => return Err(ChangedOriginal)
  }
  Ok(())
}

///|
fn local_sdk_payload_frame(
  value : LocalSDKPayloadEncoding,
  chunk : Bytes,
) -> Result[Array[String], LocalSDKPayloadEncodingIssue] {
  match value.prepare_input() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let rows = match
    @publication.feed_durable_result_row_frames(value.frames, chunk) {
    Ok(rows) => rows
    Err(issue) => return Err(Frames(issue))
  }
  @sha.update(value.source_hash, chunk) catch {
    @sha.ClosedHasher | @sha.MessageTooLong | @sha.InvalidAsciiRange =>
      return Err(HashFailure)
  }
  Ok(rows)
}

///|
fn local_sdk_payload_encode(
  value : LocalSDKPayloadEncoding,
  rows : Array[String],
  eof : Bool,
) -> Result[Bytes, LocalSDKPayloadEncodingIssue] {
  let parts : Array[Bytes] = []
  let mut bytes = 0
  if value.prefix is Some(prefix) {
    bytes = prefix.length()
    if bytes > value.max_bytes {
      return Err(CapacityExceeded)
    }
    if bytes != 0 {
      parts.push(prefix)
    }
    value.prefix = None
  }
  for row in rows {
    let encoded = match
      @publication.next_result_delivery_row_bytes(value.serializer, row) {
      Ok(value) => value
      Err(issue) => return Err(Serialization(issue))
    }
    let count = encoded.length()
    if count > value.max_bytes - bytes {
      return Err(CapacityExceeded)
    }
    bytes += count
    parts.push(encoded)
  }
  if eof {
    let summary = match
      @publication.finish_durable_result_row_frames(value.frames) {
      Ok(value) => value
      Err(issue) => return Err(Frames(issue))
    }
    let digest = @sha.finish_hex(value.source_hash) catch {
      @sha.ClosedHasher | @sha.MessageTooLong | @sha.InvalidAsciiRange =>
        return Err(HashFailure)
    }
    if summary.bytes.to_int64() != value.materials.read.byte_count ||
      summary.rows.to_int64() != value.materials.read.row_count ||
      digest != value.materials.read.physical_sha256 {
      return Err(ContentMismatch)
    }
    let suffix = match
      @publication.finish_result_delivery_bytes(value.serializer) {
      Ok(value) => value
      Err(issue) => return Err(Serialization(issue))
    }
    if suffix.length() > value.max_bytes - bytes {
      return Err(CapacityExceeded)
    }
    bytes += suffix.length()
    if !suffix.is_empty() {
      parts.push(suffix)
    }
  }
  let encoded = match parts {
    [] => b""
    [one] => one
    _ => {
      let frame = FixedArray::make(bytes, (0 : Byte))
      let mut offset = 0
      for part in parts {
        frame.blit_from_bytes(offset, part, 0, part.length())
        offset += part.length()
      }
      frame.unsafe_reinterpret_as_bytes()
    }
  }
  match value.sink.offer(encoded, eof) {
    Ok(_) => Ok(encoded)
    Err(issue) => Err(Sink(issue))
  }
}

///|
/// The installed READ Owner must empty its previous output and reserve the
/// simultaneous row backing before this call can grow the original frame.
pub fn LocalSDKPayloadEncoding::grow_input(
  self : LocalSDKPayloadEncoding,
  chunk_bytes : Int32,
  fund : (Int32) -> Bool,
) -> Result[Unit, LocalSDKPayloadEncodingIssue] {
  match self.prepare_input() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let desired = match
    @publication.durable_result_row_frame_growth(self.frames, chunk_bytes) {
    Ok(value) => value
    Err(issue) => return Err(Frames(issue))
  }
  if !fund(desired) {
    return Err(CapacityExceeded)
  }
  @publication.grow_durable_result_row_frame_buffer(self.frames, desired).map_err(issue => {
      Frames(issue)
    },
  )
}

///|
/// Supply bounded physical bytes, never parse or serialize them in Python.
/// The source digest/row count remain distinct from confirmed egress bytes.
pub fn LocalSDKPayloadEncoding::feed(
  self : LocalSDKPayloadEncoding,
  chunk : Bytes,
  eof : Bool,
) -> Result[Bytes, LocalSDKPayloadEncodingIssue] {
  if self.issue is Some(issue) {
    return Err(issue)
  }
  let result = local_sdk_payload_frame(self, chunk).bind(rows => {
    local_sdk_payload_encode(self, rows, eof)
  })
  self.mark_local_sdk_payload_failure(result)
}

///|
struct LocalSDKPayloadChunk {
  encoding : LocalSDKPayloadEncoding
  rows : Array[String]
  eof : Bool
  mut used : Bool
}

///|
/// Retain the same framed rows while the bounded READ preflights their actual
/// geometry. Only that original chunk may then reach the serializer.
pub fn LocalSDKPayloadEncoding::stage_chunk(
  self : LocalSDKPayloadEncoding,
  chunk : Bytes,
  eof : Bool,
) -> Result[LocalSDKPayloadChunk, LocalSDKPayloadEncodingIssue] {
  self
  .mark_local_sdk_payload_failure(local_sdk_payload_frame(self, chunk))
  .map(rows => {
    self.chunk_pending = true
    { encoding: self, rows, eof, used: false, }
  })
}

///|
pub fn LocalSDKPayloadChunk::rows(self : LocalSDKPayloadChunk) -> Array[String] {
  self.rows
}

///|
pub fn LocalSDKPayloadChunk::encode(
  self : LocalSDKPayloadChunk,
) -> Result[Bytes, LocalSDKPayloadEncodingIssue] {
  if self.used || !self.encoding.chunk_pending {
    return Err(Sink(DeliverySinkChunkOutstanding))
  }
  self.used = true
  self.encoding.chunk_pending = false
  if self.encoding.issue is Some(issue) {
    return Err(issue)
  }
  self.encoding.mark_local_sdk_payload_failure(
    local_sdk_payload_encode(self.encoding, self.rows, self.eof),
  )
}

///|
fn[A] LocalSDKPayloadEncoding::mark_local_sdk_payload_failure(
  self : LocalSDKPayloadEncoding,
  result : Result[A, LocalSDKPayloadEncodingIssue],
) -> Result[A, LocalSDKPayloadEncodingIssue] {
  match result {
    // These refusals precede all framing/hash advancement. Keep the existing
    // outstanding chunk confirmable; never turn a protocol refusal into lost
    // progress or re-read the supplied physical bytes.
    Err(Sink(DeliverySinkChunkOutstanding)) | Err(Sink(DeliverySinkClosed)) =>
      ()
    Err(issue) => self.issue = Some(issue)
    Ok(_) => ()
  }
  result
}

///|
/// Reject outstanding sink custody before a physical supplier advances its
/// descriptor. This is backpressure, not an enduring read permission.
pub fn LocalSDKPayloadEncoding::prepare_input(
  self : LocalSDKPayloadEncoding,
) -> Result[Unit, LocalSDKPayloadEncodingIssue] {
  if self.issue is Some(issue) {
    return Err(issue)
  }
  if self.chunk_pending {
    return Err(Sink(DeliverySinkChunkOutstanding))
  }
  self.sink.prepare_next().map_err(issue => Sink(issue))
}

///|
/// Only the physical sink confirms this original outstanding output. Merely
/// producing/copying bytes, EOF or a serializer finish cannot call this for it.
pub fn LocalSDKPayloadEncoding::confirm_chunk(
  self : LocalSDKPayloadEncoding,
) -> Result[Int64, LocalSDKPayloadEncodingIssue] {
  if self.issue is Some(issue) {
    return Err(issue)
  }
  self.sink.confirm_chunk().map_err(issue => Sink(issue))
}

///|
/// The ABI caller has proven the same produced output has zero bytes. Observe
/// existing cumulative progress without fabricating a physical sink ACK.
pub fn LocalSDKPayloadEncoding::observe_empty_output(
  self : LocalSDKPayloadEncoding,
) -> Result[Int64, LocalSDKPayloadEncodingIssue] {
  if self.issue is Some(issue) {
    return Err(issue)
  }
  self.sink.observe_empty_output().map_err(issue => Sink(issue))
}

///|
/// Explicit sink completion issues the existing receipt from actual confirmed
/// bytes. The receipt is not durable until the original Store accepts it; no
/// Run state, index, generation or candidate is issued/changed here.
fn LocalSDKPayloadEncoding::confirm_sink(
  self : LocalSDKPayloadEncoding,
) -> Result[@publication.DeliverySinkSummary, LocalSDKPayloadEncodingIssue] {
  if self.issue is Some(issue) {
    return Err(issue)
  }
  let summary = match self.sink.confirm_finished() {
    Ok(value) => value
    Err(issue) => return Err(Sink(issue))
  }
  if summary.confirmed_bytes > self.max_bytes.to_int64() {
    return Err(CapacityExceeded)
  }
  Ok(summary)
}

///|
pub fn LocalSDKPayloadEncoding::confirm_finished(
  self : LocalSDKPayloadEncoding,
) -> Result[@publication.PublicationContract, LocalSDKPayloadEncodingIssue] {
  let summary = match self.confirm_sink() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication.issue_result_delivery_receipt(
    self.materials.index,
    self.materials.manifest,
    self.first.grant,
    self.first.attempt,
    summary.confirmed_bytes.to_int(),
    summary.delivered_sha256[7:].to_owned(),
    65536,
    8192,
    64,
  ).map_err(issue => Receipt(issue))
}

///|
/// Stop this row codec only. Physical reader stop, sink failure/exposure and
/// Store cleanup remain their original Owners, never inferred from cancellation.
pub fn LocalSDKPayloadEncoding::cancel_frames(
  self : LocalSDKPayloadEncoding,
) -> Unit {
  @publication.cancel_durable_result_row_frames(self.frames)
  self.issue = Some(Frames(DurableRowFrameClosed))
}

///|
/// Existing live-run entry preserves its original preflight/current checks.
pub fn[E] prepare_local_sdk_payload_encoding_from_store(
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
) -> Result[LocalSDKPayloadEncoding, LocalSDKPayloadPreparationIssue[E]] {
  prepare_local_sdk_payload_encoding_for_source(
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

///|
/// Existing live-run entry preserves its original preflight/current checks.
pub fn[E] validate_local_sdk_payload_encoding_current(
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
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  validate_local_sdk_payload_encoding_source_current(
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
    read,
    current,
  )
}
