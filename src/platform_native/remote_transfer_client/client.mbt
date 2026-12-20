///|
pub(all) enum NativeRemoteTransferClientIssue {
  InvalidRequest
  SourceMismatch
  Rejected(Int32)
  Physical(@http.NativeHttpIssue)
  Durable(@journal.NativeRemoteTransferJournalIssue)
  Destination(@filesystem.NativeFilesystemIssue)
  Protocol(@transfer.RemoteTransferIssue)
  ReconciliationRequired
  Consumer(String)
}

///|
/// Bound a native control-channel retry after a transient disconnect. This
/// changes no dispatch, holding, or cleanup state.
pub fn wait_for_remote_control_retry() -> Unit {
  physical_reconciliation_wait()
}

///|
/// One exact bounded source for a Transfer occurrence. The common client
/// verifies every chunk against the admitted request before physical upload.
/// Environment callbacks perform only physical access and stop confirmation.
struct NativeRemoteTransferChunkSource {
  material_generation : String
  physical_manifest_cid : String
  next : (Int32) -> Result[Bytes, String]
  finish : () -> Result[Unit, String]
  close : () -> Result[Unit, String]
  mut index : Int32
  mut stopped : Bool
}

///|
/// A failed streaming send retains its primary issue independently from an
/// unconfirmed source stop. The caller may retry only the cleanup owner; it
/// must not turn cleanup retry into another Transfer attempt.
struct NativeRemoteTransferSendFailure {
  issue : NativeRemoteTransferClientIssue
  mut source : NativeRemoteTransferChunkSource?
  mut cleanup : (() -> Bool)?
}

///|
/// Registers physical access already bound to one immutable material and
/// manifest. This operation reads no bytes and grants no Transfer authority.
pub fn prepare_transfer_chunk_source(
  material_generation : String,
  physical_manifest_cid : String,
  next : (Int32) -> Result[Bytes, String],
  finish : () -> Result[Unit, String],
  close : () -> Result[Unit, String],
) -> Result[NativeRemoteTransferChunkSource, NativeRemoteTransferClientIssue] {
  if material_generation.is_empty() || physical_manifest_cid.is_empty() {
    return Err(InvalidRequest)
  }
  Ok({
    material_generation,
    physical_manifest_cid,
    next,
    finish,
    close,
    index: 0,
    stopped: false,
  })
}

///|
pub fn transfer_send_failure_issue(
  failure : NativeRemoteTransferSendFailure,
) -> NativeRemoteTransferClientIssue {
  failure.issue
}

///|
pub fn transfer_send_failure_cleanup_pending(
  failure : NativeRemoteTransferSendFailure,
) -> Bool {
  failure.source is Some(_) || failure.cleanup is Some(_)
}

///|
/// Retries physical source stop before any dependent durable cleanup. A
/// successful source close is remembered, so a later journal failure never
/// repeats physical close or data transfer.
pub fn retry_transfer_send_failure_cleanup(
  failure : NativeRemoteTransferSendFailure,
) -> Bool {
  let mut pending = false
  match failure.source {
    None => ()
    Some(source) => {
      pending = true
      match source.close_source() {
        Ok(_) => failure.source = None
        Err(_) => return false
      }
    }
  }
  match failure.cleanup {
    None => pending
    Some(cleanup) => {
      pending = true
      if cleanup() {
        failure.cleanup = None
        true
      } else {
        false
      }
    }
  }
}

///|
fn NativeRemoteTransferChunkSource::close_source(
  self : NativeRemoteTransferChunkSource,
) -> Result[Bool, String] {
  if self.stopped {
    return Ok(false)
  }
  match (self.close)() {
    Ok(_) => {
      self.stopped = true
      Ok(true)
    }
    Err(issue) => Err(issue)
  }
}

///|
fn failed_stream_send(
  issue : NativeRemoteTransferClientIssue,
  source : NativeRemoteTransferChunkSource,
) -> NativeRemoteTransferSendFailure {
  match source.close_source() {
    Ok(_) => { issue, source: None, cleanup: None, }
    Err(_) => { issue, source: Some(source), cleanup: None, }
  }
}

///|
/// A durable direct failure must not release its journal responsibility until
/// both the local source and the receiver-side temporary generation have
/// stopped. The returned owner retries only those two cleanup facts.
fn failed_durable_direct_stream_send(
  issue : NativeRemoteTransferClientIssue,
  source : NativeRemoteTransferChunkSource,
  cleanup : () -> Bool,
) -> NativeRemoteTransferSendFailure {
  let failure = failed_stream_send(issue, source)
  failure.cleanup = Some(cleanup)
  if failure.source is None && cleanup() {
    failure.cleanup = None
  }
  failure
}

///|
fn admit_chunk_source(
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  route : String,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  let projection = @transfer.request_projection(request)
  if source.stopped ||
    source.index != 0 ||
    projection[1] != route ||
    projection[6] != source.material_generation ||
    projection[7] != source.physical_manifest_cid {
    return Err(SourceMismatch)
  }
  Ok(())
}

///|
fn NativeRemoteTransferChunkSource::read_chunk(
  self : NativeRemoteTransferChunkSource,
  request : @transfer.RemoteTransferRequest,
) -> Result[Bytes, NativeRemoteTransferClientIssue] {
  if self.stopped {
    return Err(SourceMismatch)
  }
  let cids = @transfer.request_chunk_cids(request)
  let lengths = @transfer.request_chunk_byte_lengths(request)
  if self.index < 0 ||
    self.index >= cids.length() ||
    cids.length() != lengths.length() {
    return Err(SourceMismatch)
  }
  let index = self.index
  let bytes = match (self.next)(index) {
    Ok(value) => value
    Err(issue) => return Err(Consumer(issue))
  }
  if bytes.length().to_int64() != lengths[index] ||
    "sha256:" + @sha.hex(bytes) != cids[index] {
    return Err(SourceMismatch)
  }
  self.index += 1
  Ok(bytes)
}

///|
fn NativeRemoteTransferChunkSource::finish_source(
  self : NativeRemoteTransferChunkSource,
  request : @transfer.RemoteTransferRequest,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  if self.stopped ||
    self.index != @transfer.request_chunk_cids(request).length() {
    return Err(SourceMismatch)
  }
  match (self.finish)() {
    Ok(_) => {
      self.stopped = true
      Ok(())
    }
    Err(issue) => Err(Consumer(issue))
  }
}

///|
priv enum NativeDestinationReaderCleanup {
  DestinationReaderOpen(@filesystem.NativeReaderOpenFailure)
  DestinationReader(@filesystem.Reader)
}

///|
priv enum NativeDestinationReaderPin {
  ReaderPinPrepared
  ReaderPinUnconfirmed
  ReaderPinned
  ReaderPinReturned
}

///|
/// One committed destination pinned for a consumer occurrence. Releasing
/// this reader does not return the Transfer's physical holding.
struct NativeRemoteDestinationMaterialUse {
  journal : @journal.Journal
  root : @filesystem.Root
  request : @transfer.RemoteTransferRequest
  receipt : @transfer.RemoteTransferDestinationReceipt
  use_id : String
  reader_id : String
  mut allocations : Array[@journal.NativeRemoteDestinationAllocation]
  mut generations : Array[@filesystem.NativeFileGeneration]
  mut reading : Bool
  mut reader_cleanup : NativeDestinationReaderCleanup?
  mut validated : Bool
  mut pin : NativeDestinationReaderPin
}

///|
pub fn destination_material_use_generation(
  material : NativeRemoteDestinationMaterialUse,
) -> String {
  @transfer.destination_receipt_projection(material.receipt)[4]
}

///|
pub fn destination_material_use_receipt_cid(
  material : NativeRemoteDestinationMaterialUse,
) -> String {
  @transfer.destination_receipt_cid(material.receipt)
}

///|
/// A reader conveys only the Transfer and destination Journal that pinned it.
pub fn destination_material_use_matches_transfer(
  material : NativeRemoteDestinationMaterialUse,
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
) -> Bool {
  physical_equal(material.journal, journal) &&
  @transfer.request_cid(material.request) == @transfer.request_cid(request)
}

///|
/// Exact durable destination-use occurrence; equal receipts do not authorize
/// a reader belonging to another use of the same transferred material.
pub fn destination_material_use_id(
  material : NativeRemoteDestinationMaterialUse,
) -> String {
  material.use_id
}

///|
/// The durable reader occurrence, separate from the destination holding use.
pub fn destination_material_use_reader_id(
  material : NativeRemoteDestinationMaterialUse,
) -> String {
  material.reader_id
}

///|
fn admit_source(
  request : @transfer.RemoteTransferRequest,
  chunks : Array[Bytes],
  route : String,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  let projection = @transfer.request_projection(request)
  if projection[1] != route {
    return Err(InvalidRequest)
  }
  let expected_cids = @transfer.request_chunk_cids(request)
  let expected_lengths = @transfer.request_chunk_byte_lengths(request)
  if chunks.length() != expected_cids.length() ||
    chunks.length() != expected_lengths.length() {
    return Err(SourceMismatch)
  }
  for index, chunk in chunks {
    if chunk.length().to_int64() != expected_lengths[index] ||
      "sha256:" + @sha.hex(chunk) != expected_cids[index] {
      return Err(SourceMismatch)
    }
  }
  Ok(())
}

///|
pub fn admit_direct_source(
  request : @transfer.RemoteTransferRequest,
  chunks : Array[Bytes],
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  admit_source(request, chunks, "direct")
}

///|
pub fn admit_store_source(
  request : @transfer.RemoteTransferRequest,
  chunks : Array[Bytes],
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  admit_source(request, chunks, "store")
}

///|
fn array_chunk_source(
  request : @transfer.RemoteTransferRequest,
  chunks : Array[Bytes],
) -> NativeRemoteTransferChunkSource {
  let projection = @transfer.request_projection(request)
  prepare_transfer_chunk_source(
    projection[6],
    projection[7],
    index => {
      if index >= 0 && index < chunks.length() {
        Ok(chunks[index])
      } else {
        Err("array-source-range")
      }
    },
    () => Ok(()),
    () => Ok(()),
  ).unwrap()
}

///|
fn transfer_unreserved(byte : Byte) -> Bool {
  let value = byte.to_int()
  (value >= 65 && value <= 90) ||
  (value >= 97 && value <= 122) ||
  (value >= 48 && value <= 57) ||
  value == 45 ||
  value == 46 ||
  value == 95 ||
  value == 126
}

///|
fn transfer_path_component(value : String) -> String? {
  if value.is_empty() {
    return None
  }
  let source = @utf8.encode(value)
  let digits = b"0123456789ABCDEF"
  let output : Array[Byte] = []
  for byte in source {
    if transfer_unreserved(byte) {
      output.push(byte)
    } else {
      output.push((37 : Byte))
      output.push(digits[byte.to_int() >> 4])
      output.push(digits[byte.to_int() & 15])
    }
  }
  Some(@utf8.decode(Bytes::from_array(output)) catch { _ => return None })
}

///|
fn transfer_response(
  response : @http.NativeHttpResponse,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if response.status != 200 && response.status != 201 {
    return Err(Rejected(response.status))
  }
  let body = @utf8.decode(response.body) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  match @transfer.admit_remote_transfer_reply_json(body, request) {
    Ok(record) => Ok(record)
    Err(issue) => Err(Protocol(issue))
  }
}

///|
fn transfer_exchange(
  client : @http.Client,
  verb : @http.NativeHttpMethod,
  url : String,
  headers : Array[@http.NativeHttpHeader],
  body : Bytes,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let response = match client.request(verb, url, headers, body) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  transfer_response(response, request)
}

///|
fn direct_cancel(
  client : @http.Client,
  url : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  transfer_exchange(
    client,
    @http.Post,
    url + "/cancel",
    [{ name: "content-length", value: "0", }],
    b"",
    request,
  )
}

///|
fn direct_location(
  origin : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[(String, String), NativeRemoteTransferClientIssue] {
  if !origin.has_prefix("https://") || origin.has_suffix("/") {
    return Err(InvalidRequest)
  }
  direct_destination_paths(request).map(pair => {
    (origin + pair.0, origin + pair.1)
  })
}

///|
/// Return the existing canonical Direct envelope and occurrence paths.
pub fn direct_destination_paths(
  request : @transfer.RemoteTransferRequest,
) -> Result[(String, String), NativeRemoteTransferClientIssue] {
  let projection = @transfer.request_projection(request)
  if projection[1] != "direct" {
    return Err(InvalidRequest)
  }
  guard transfer_path_component(projection[4]) is Some(destination_site) else {
    return Err(InvalidRequest)
  }
  guard transfer_path_component(@transfer.request_cid(request))
    is Some(request_identity) else {
    return Err(InvalidRequest)
  }
  let base = "/v1/sites/" +
    destination_site +
    "/generations/" +
    projection[5] +
    "/transfers"
  Ok((base, base + "/" + request_identity))
}

///|
fn store_upload_location(
  origin : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[(String, String), NativeRemoteTransferClientIssue] {
  if !origin.has_prefix("https://") ||
    origin.has_suffix("/") ||
    @transfer.request_projection(request)[1] != "store" {
    return Err(InvalidRequest)
  }
  guard transfer_path_component(@transfer.request_cid(request))
    is Some(request_identity) else {
    return Err(InvalidRequest)
  }
  let base = origin + "/v1/transfer-store/uploads"
  Ok((base, base + "/" + request_identity))
}

///|
fn store_upload_response(
  response : @http.NativeHttpResponse,
  request : @transfer.RemoteTransferRequest,
  kind : @transfer.RemoteTransferStoreUploadReplyKind,
) -> Result[Array[String], NativeRemoteTransferClientIssue] {
  if response.status != 200 && response.status != 201 {
    return Err(Rejected(response.status))
  }
  let body = @utf8.decode(response.body) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  match
    @transfer.admit_remote_transfer_store_upload_reply_json(body, request, kind) {
    Ok(reply) =>
      Ok(@transfer.remote_transfer_store_upload_reply_projection(reply))
    Err(issue) => Err(Protocol(issue))
  }
}

///|
fn store_upload_exchange(
  client : @http.Client,
  verb : @http.NativeHttpMethod,
  url : String,
  headers : Array[@http.NativeHttpHeader],
  body : Bytes,
  request : @transfer.RemoteTransferRequest,
  kind : @transfer.RemoteTransferStoreUploadReplyKind,
) -> Result[Array[String], NativeRemoteTransferClientIssue] {
  let response = match client.request(verb, url, headers, body) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  store_upload_response(response, request, kind)
}

///|
fn admit_store_upload(
  client : @http.Client,
  base : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[Array[String], NativeRemoteTransferClientIssue] {
  let projection = @transfer.request_projection(request)
  let envelope = match @transfer.transfer_admission_envelope_json(request) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  store_upload_exchange(
    client,
    @http.Post,
    base,
    [
      { name: "content-type", value: "application/json", },
      { name: "content-length", value: envelope.length().to_string(), },
      { name: "actql-transfer-cid", value: @transfer.request_cid(request), },
      { name: "actql-manifest-cid", value: projection[7], },
    ],
    envelope,
    request,
    @transfer.StoreUploadAdmissionReply,
  )
}

///|
fn upload_store_transfer_from_source(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  match admit_chunk_source(request, source, "store") {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (base, upload_url) = match store_upload_location(origin, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let admitted = match admit_store_upload(client, base, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if admitted[2] == "1" {
    match source.close_source() {
      Ok(_) => ()
      Err(issue) => return Err(Consumer(issue))
    }
    return Ok(())
  }
  let next_chunk : Int32 = @string.from_str(admitted[1]) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  let chunk_count = @transfer.request_chunk_cids(request).length()
  if next_chunk < 0 || next_chunk > chunk_count {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  for index = 0; index < chunk_count; index = index + 1 {
    let chunk = match source.read_chunk(request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if index < next_chunk {
      continue
    }
    let uploaded = match
      store_upload_exchange(
        client,
        @http.Put,
        upload_url + "/chunks/" + index.to_string(),
        [
          { name: "content-type", value: "application/octet-stream", },
          { name: "content-length", value: chunk.length().to_string(), },
        ],
        chunk,
        request,
        @transfer.StoreUploadChunkReply,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if uploaded[1] != (index + 1).to_string() || uploaded[2] != "0" {
      return Err(Protocol(@transfer.InvalidTransfer))
    }
  }
  match source.finish_source(request) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let committed = match
    store_upload_exchange(
      client,
      @http.Post,
      upload_url + "/commit",
      [{ name: "content-length", value: "0", }],
      b"",
      request,
      @transfer.StoreUploadCommitReply,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if committed[2] == "1" {
    Ok(())
  } else {
    Err(Protocol(@transfer.InvalidTransfer))
  }
}

///|
fn await_store_destination_commit_once(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let (_, upload_url) = match store_upload_location(origin, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let projection = @transfer.request_projection(request)
  let envelope = match @transfer.transfer_admission_envelope_json(request) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  let committed = match
    transfer_exchange(
      client,
      @http.Post,
      upload_url + "/completion",
      [
        { name: "content-type", value: "application/json", },
        { name: "content-length", value: envelope.length().to_string(), },
        { name: "actql-transfer-cid", value: @transfer.request_cid(request), },
        { name: "actql-manifest-cid", value: projection[7], },
      ],
      envelope,
      request,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @transfer.record_is_destination_committed(committed) {
    Ok(committed)
  } else {
    Err(ReconciliationRequired)
  }
}

///|
/// Reconcile a sealed Store upload without repeating source transfer. A
/// transport failure leaves the exact request unknown, so bounded retries
/// query only the destination-completion endpoint.
fn await_store_destination_commit(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let mut retries = 40
  while true {
    match await_store_destination_commit_once(client, origin, request) {
      Err(Physical(_)) if retries > 0 => {
        retries -= 1
        physical_reconciliation_wait()
      }
      outcome => return outcome
    }
  }
  abort("unreachable")
}

///|
fn commit_store_destination_observation(
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
  record : @transfer.RemoteTransferRecord,
  observed : @transfer.RemoteTransferRecord,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if @transfer.record_request_identity(observed) !=
    @transfer.record_request_identity(record) ||
    !@transfer.record_is_destination_committed(observed) {
    return Err(ReconciliationRequired)
  }
  let committed = match @transfer.prepare_destination_commit(record) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match commit_durable_transition(journal, committed) {
    Ok(_) => require_durable_record(journal, request)
    Err(issue) => Err(issue)
  }
}

///|
fn store_use_response(
  response : @http.NativeHttpResponse,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  kind : @transfer.RemoteTransferStoreUseReplyKind,
) -> Result[Array[String], NativeRemoteTransferClientIssue] {
  if response.status != 200 && response.status != 201 {
    return Err(Rejected(response.status))
  }
  let body = @utf8.decode(response.body) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  match
    @transfer.admit_remote_transfer_store_use_reply_json(
      body, request, use_id, kind,
    ) {
    Ok(reply) => Ok(@transfer.remote_transfer_store_use_reply_projection(reply))
    Err(issue) => Err(Protocol(issue))
  }
}

///|
fn store_use_exchange(
  client : @http.Client,
  verb : @http.NativeHttpMethod,
  url : String,
  headers : Array[@http.NativeHttpHeader],
  body : Bytes,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  kind : @transfer.RemoteTransferStoreUseReplyKind,
) -> Result[Array[String], NativeRemoteTransferClientIssue] {
  let response = match client.request(verb, url, headers, body) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  store_use_response(response, request, use_id, kind)
}

///|
fn cancel_store_use(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  let request_component = match
    transfer_path_component(@transfer.request_cid(request)) {
    Some(value) => value
    None => return Err(InvalidRequest)
  }
  let use_component = match transfer_path_component(use_id) {
    Some(value) => value
    None => return Err(InvalidRequest)
  }
  let response = match
    client.request(
      @http.Post,
      origin +
      "/v1/transfer-store/downloads/" +
      request_component +
      "/" +
      use_component +
      "/cancel",
      [{ name: "content-length", value: "0", }],
      b"",
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  if response.status != 200 {
    return Err(Rejected(response.status))
  }
  let body = @utf8.decode(response.body) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  match
    @transfer.admit_remote_transfer_store_use_cancellation_reply_json(
      body, request, use_id,
    ) {
    Ok(_) => Ok(())
    Err(issue) => Err(Protocol(issue))
  }
}

///|
fn admit_store_use(
  client : @http.Client,
  base : String,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
) -> Result[Array[String], NativeRemoteTransferClientIssue] {
  let projection = @transfer.request_projection(request)
  let envelope = match @transfer.transfer_admission_envelope_json(request) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  store_use_exchange(
    client,
    @http.Post,
    base + "/downloads",
    [
      { name: "content-type", value: "application/json", },
      { name: "content-length", value: envelope.length().to_string(), },
      { name: "actql-transfer-cid", value: @transfer.request_cid(request), },
      { name: "actql-manifest-cid", value: projection[7], },
      { name: "actql-transfer-use-id", value: use_id, },
    ],
    envelope,
    request,
    use_id,
    @transfer.StoreUseAdmissionReply,
  )
}

///|
fn destination_object_name(
  request : @transfer.RemoteTransferRequest,
  index : Int32,
) -> Result[String, NativeRemoteTransferClientIssue] {
  match @sha.text_hex(@transfer.request_cid(request)) {
    Ok(value) => Ok("transfer-" + value + "-" + index.to_string())
    Err(_) => Err(Protocol(@transfer.InvalidTransfer))
  }
}

///|
fn destination_staging_name(
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  index : Int32,
) -> Result[String, NativeRemoteTransferClientIssue] {
  match @sha.text_hex(@transfer.request_cid(request) + "\n" + use_id) {
    Ok(value) => Ok("transfer-stage-" + value + "-" + index.to_string())
    Err(_) => Err(Protocol(@transfer.InvalidTransfer))
  }
}

///|
fn verify_destination_object(
  root : @filesystem.Root,
  name : String,
  generation : @filesystem.NativeFileGeneration,
  expected_cid : String,
  expected_bytes : Int64,
) -> Result[Bool, NativeRemoteTransferClientIssue] {
  if generation.size != expected_bytes {
    return Ok(false)
  }
  let reader = match root.open_reader(name, generation) {
    Ok(value) => value
    Err(issue) => return Err(Destination(issue))
  }
  let hash = @sha.hasher()
  let mut length = 0L
  while true {
    let chunk = match reader.next(1048576) {
      Ok(value) => value
      Err(issue) => {
        ignore(reader.close())
        return Err(Destination(issue))
      }
    }
    length = length + chunk.bytes.length().to_int64()
    @sha.update(hash, chunk.bytes) catch {
      _ => {
        ignore(reader.close())
        return Err(Protocol(@transfer.InvalidTransfer))
      }
    }
    if chunk.eof {
      break
    }
  }
  match reader.finish() {
    Ok(_) => ()
    Err(issue) => {
      ignore(reader.close())
      return Err(Destination(issue))
    }
  }
  match reader.close() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  let digest = @sha.finish_hex(hash) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  Ok(length == expected_bytes && "sha256:" + digest == expected_cid)
}

///|
fn prepare_destination_chunk_with_loader(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  index : Int32,
  expected_cid : String,
  expected_bytes : Int64,
  load : () -> Result[Bytes, NativeRemoteTransferClientIssue],
) -> Result[@filesystem.NativeFileGeneration, NativeRemoteTransferClientIssue] {
  let final_name = match destination_object_name(request, index) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let staging_name = match destination_staging_name(request, use_id, index) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut allocation = match
    journal.prepare_destination_allocation(
      request, use_id, index, staging_name, final_name,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  match @journal.destination_allocation_phase(allocation) {
    @journal.DestinationAllocationSealed(generation)
    | @journal.DestinationAllocationReused(generation) => {
      if !root.verify_generation(final_name, generation) {
        return Err(ReconciliationRequired)
      }
      return match
        verify_destination_object(
          root, final_name, generation, expected_cid, expected_bytes,
        ) {
        Ok(true) => Ok(generation)
        Ok(false) => Err(ReconciliationRequired)
        Err(issue) => Err(issue)
      }
    }
    @journal.DestinationAllocationStagingOwned(ownership) => {
      // A crash may move an owned staging inode to its final name before the
      // sealed generation is journaled. Only that exact ownership may resume.
      let final_generation = match root.inspect_generation(final_name) {
        Ok(value) => value
        Err(issue) => return Err(Destination(issue))
      }
      match final_generation {
        Some(generation) if generation.device == ownership.device &&
          generation.inode == ownership.inode => {
          allocation = match
            journal.record_destination_allocation_sealed(allocation, generation) {
            Ok(value) => value
            Err(issue) => return Err(Durable(issue))
          }
          return match
            verify_destination_object(
              root, final_name, generation, expected_cid, expected_bytes,
            ) {
            Ok(true) => Ok(generation)
            Ok(false) => Err(ReconciliationRequired)
            Err(issue) => Err(issue)
          }
        }
        Some(_) | None => return Err(ReconciliationRequired)
      }
    }
    @journal.DestinationAllocationReclaimingOwned(_)
    | @journal.DestinationAllocationReclaimingSealed(_)
    | @journal.DestinationAllocationReleased =>
      return Err(ReconciliationRequired)
    @journal.DestinationAllocationIntent => ()
  }
  let existing = match root.inspect_generation(final_name) {
    Ok(value) => value
    Err(issue) => return Err(Destination(issue))
  }
  match existing {
    Some(generation) =>
      match
        verify_destination_object(
          root, final_name, generation, expected_cid, expected_bytes,
        ) {
        Ok(true) =>
          match
            journal.record_destination_allocation_reused(allocation, generation) {
            Ok(_) => return Ok(generation)
            Err(issue) => return Err(Durable(issue))
          }
        Ok(false) => return Err(ReconciliationRequired)
        Err(issue) => return Err(issue)
      }
    None => ()
  }
  match root.inspect_generation(staging_name) {
    Ok(Some(_)) => return Err(ReconciliationRequired)
    Ok(None) => ()
    Err(issue) => return Err(Destination(issue))
  }
  let body = match load() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if body.length().to_int64() != expected_bytes ||
    "sha256:" + @sha.hex(body) != expected_cid {
    return Err(SourceMismatch)
  }
  let writer = match root.create_writer(staging_name, expected_bytes) {
    Ok(value) => value
    Err(issue) => return Err(Destination(issue))
  }
  allocation = match
    journal.record_destination_allocation_owned(allocation, writer.ownership()) {
    Ok(value) => value
    Err(issue) => {
      ignore(writer.cancel())
      return Err(Durable(issue))
    }
  }
  match writer.append(body) {
    Ok(_) => ()
    Err(issue) => {
      ignore(writer.cancel())
      return Err(Destination(issue))
    }
  }
  match writer.seal(final_name) {
    Ok(value) =>
      match journal.record_destination_allocation_sealed(allocation, value) {
        Ok(_) => Ok(value)
        Err(issue) => Err(Durable(issue))
      }
    Err(issue) => {
      ignore(writer.cancel())
      Err(Destination(issue))
    }
  }
}

///|
fn prepare_destination_chunk(
  journal : @journal.Journal,
  root : @filesystem.Root,
  client : @http.Client,
  base : String,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  index : Int32,
  expected_cid : String,
  expected_bytes : Int64,
) -> Result[@filesystem.NativeFileGeneration, NativeRemoteTransferClientIssue] {
  prepare_destination_chunk_with_loader(
    journal,
    root,
    request,
    use_id,
    index,
    expected_cid,
    expected_bytes,
    () => {
      let request_cid = match
        transfer_path_component(@transfer.request_cid(request)) {
        Some(value) => value
        None => return Err(InvalidRequest)
      }
      let encoded_use = match transfer_path_component(use_id) {
        Some(value) => value
        None => return Err(InvalidRequest)
      }
      match
        client.request(
          @http.Get,
          base +
          "/downloads/" +
          request_cid +
          "/" +
          encoded_use +
          "/chunks/" +
          index.to_string(),
          [],
          b"",
        ) {
        Ok(response) if response.status == 200 => Ok(response.body)
        Ok(response) => Err(Rejected(response.status))
        Err(issue) => Err(Physical(issue))
      }
    },
  )
}

///|
fn destination_material_generation(
  request : @transfer.RemoteTransferRequest,
  generations : Array[@filesystem.NativeFileGeneration],
) -> Result[String, NativeRemoteTransferClientIssue] {
  let hash = @sha.hasher()
  @sha.update(hash, @utf8.encode(@transfer.request_cid(request))) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  for index, generation in generations {
    let name = match destination_object_name(request, index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let fact = "\n" +
      name +
      "\n" +
      generation.device.to_string() +
      "\n" +
      generation.inode.to_string() +
      "\n" +
      generation.size.to_string()
    @sha.update(hash, @utf8.encode(fact)) catch {
      _ => return Err(Protocol(@transfer.InvalidTransfer))
    }
  }
  let digest = @sha.finish_hex(hash) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  Ok("sha256:" + digest)
}

///|
let native_store_object_use_id = "native-transfer-store-object"

///|
/// Durably admits one Store-route upload while keeping its physical holding
/// independent from every destination download use.
pub fn admit_durable_store_object(
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
  max_store_bytes : Int64,
  max_store_objects : Int64,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "store" {
    return Err(InvalidRequest)
  }
  match journal.accept(request) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  match
    journal.reserve_destination_holding(
      request, max_store_bytes, max_store_objects,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  let mut record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  match @transfer.store_upload_progress(record) {
    @transfer.StoreUploadStart => {
      let transition = match @transfer.prepare_start(record) {
        Ok(value) => value
        Err(issue) => return Err(Protocol(issue))
      }
      match journal.commit_transition(transition) {
        Ok(_) => ()
        Err(issue) => return Err(Durable(issue))
      }
      record = match journal.require(request) {
        Ok(value) => value
        Err(issue) => return Err(Durable(issue))
      }
    }
    @transfer.StoreUploadCopying
    | @transfer.StoreUploadSealed
    | @transfer.StoreUploadCommitted => ()
    @transfer.StoreUploadReconciliationRequired =>
      return Err(ReconciliationRequired)
  }
  Ok(record)
}

///|
/// Returns the first Store upload chunk whose exact generation is not sealed.
pub fn durable_store_object_next_chunk(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
) -> Result[Int32, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "store" {
    return Err(InvalidRequest)
  }
  let cids = @transfer.request_chunk_cids(request)
  let lengths = @transfer.request_chunk_byte_lengths(request)
  if cids.length() != lengths.length() {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  for index, expected_cid in cids {
    let allocation = match
      journal.inspect_destination_allocation_if_present(
        request, native_store_object_use_id, index,
      ) {
      Ok(Some(value)) => value
      Ok(None) => return Ok(index)
      Err(issue) => return Err(Durable(issue))
    }
    let generation = match @journal.destination_allocation_phase(allocation) {
      @journal.DestinationAllocationSealed(value)
      | @journal.DestinationAllocationReused(value) => value
      _ => return Ok(index)
    }
    match
      verify_destination_object(
        root,
        @journal.destination_allocation_final_name(allocation),
        generation,
        expected_cid,
        lengths[index],
      ) {
      Ok(true) => ()
      Ok(false) => return Err(ReconciliationRequired)
      Err(issue) => return Err(issue)
    }
  }
  Ok(cids.length())
}

///|
/// Stores one exact Store upload chunk without changing a destination use.
pub fn write_durable_store_object_chunk(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  index : Int32,
  body : Bytes,
) -> Result[@filesystem.NativeFileGeneration, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "store" || index < 0 {
    return Err(InvalidRequest)
  }
  let record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  if @transfer.store_upload_progress(record) != @transfer.StoreUploadCopying {
    return Err(ReconciliationRequired)
  }
  let cids = @transfer.request_chunk_cids(request)
  let lengths = @transfer.request_chunk_byte_lengths(request)
  if index >= cids.length() || cids.length() != lengths.length() {
    return Err(InvalidRequest)
  }
  prepare_destination_chunk_with_loader(
    journal,
    root,
    request,
    native_store_object_use_id,
    index,
    cids[index],
    lengths[index],
    () => Ok(body),
  )
}

///|
/// Seals the Store object after all exact chunks are durable. Destination
/// completion remains a separate later transition.
pub fn seal_durable_store_object(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "store" {
    return Err(InvalidRequest)
  }
  let next = match durable_store_object_next_chunk(journal, root, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if next != @transfer.request_chunk_cids(request).length() {
    return Err(ReconciliationRequired)
  }
  match root.sync_directory() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  let mut record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  if @transfer.store_upload_progress(record) == @transfer.StoreUploadCopying {
    let transition = match
      @transfer.prepare_source_settled(record, true, true) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match journal.commit_transition(transition) {
      Ok(_) => ()
      Err(issue) => return Err(Durable(issue))
    }
    record = match journal.require(request) {
      Ok(value) => value
      Err(issue) => return Err(Durable(issue))
    }
  }
  match @transfer.store_upload_progress(record) {
    @transfer.StoreUploadSealed | @transfer.StoreUploadCommitted => Ok(record)
    _ => Err(ReconciliationRequired)
  }
}

///|
/// Reads and revalidates one sealed Store object chunk as one bounded frame.
pub fn read_durable_store_object_chunk(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  index : Int32,
  max_bytes : Int32,
) -> Result[Bytes, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "store" ||
    index < 0 ||
    max_bytes < 1 ||
    max_bytes > 1048576 {
    return Err(InvalidRequest)
  }
  let record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  match @transfer.store_upload_progress(record) {
    @transfer.StoreUploadSealed | @transfer.StoreUploadCommitted => ()
    _ => return Err(ReconciliationRequired)
  }
  let cids = @transfer.request_chunk_cids(request)
  let lengths = @transfer.request_chunk_byte_lengths(request)
  if index >= cids.length() ||
    cids.length() != lengths.length() ||
    lengths[index] > max_bytes.to_int64() {
    return Err(InvalidRequest)
  }
  let allocation = match
    journal.inspect_destination_allocation(
      request, native_store_object_use_id, index,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  let generation = match @journal.destination_allocation_phase(allocation) {
    @journal.DestinationAllocationSealed(value)
    | @journal.DestinationAllocationReused(value) => value
    _ => return Err(ReconciliationRequired)
  }
  let name = @journal.destination_allocation_final_name(allocation)
  let reader = match root.open_reader(name, generation) {
    Ok(value) => value
    Err(issue) => return Err(Destination(issue))
  }
  let output : Array[Byte] = []
  while true {
    let frame = match reader.next(max_bytes) {
      Ok(value) => value
      Err(issue) => {
        ignore(reader.close())
        return Err(Destination(issue))
      }
    }
    for byte in frame.bytes {
      output.push(byte)
    }
    if frame.eof {
      break
    }
  }
  match reader.finish() {
    Ok(_) => ()
    Err(issue) => {
      ignore(reader.close())
      return Err(Destination(issue))
    }
  }
  match reader.close() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  let body = Bytes::from_array(output)
  if body.length().to_int64() != lengths[index] ||
    "sha256:" + @sha.hex(body) != cids[index] {
    Err(SourceMismatch)
  } else {
    Ok(body)
  }
}

///|
/// Durably admits one direct destination before accepting any chunk bytes.
/// The journal owns the destination reservation across process restarts.
pub fn admit_durable_direct_destination(
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
  max_destination_bytes : Int64,
  max_destination_objects : Int64,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "direct" {
    return Err(InvalidRequest)
  }
  match journal.accept(request) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  match
    journal.reserve_destination_holding(
      request, max_destination_bytes, max_destination_objects,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  let mut record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  match @transfer.direct_transfer_progress(record) {
    @transfer.DirectTransferStart => {
      let transition = match @transfer.prepare_start(record) {
        Ok(value) => value
        Err(issue) => return Err(Protocol(issue))
      }
      match journal.commit_transition(transition) {
        Ok(_) => ()
        Err(issue) => return Err(Durable(issue))
      }
      record = match journal.require(request) {
        Ok(value) => value
        Err(issue) => return Err(Durable(issue))
      }
    }
    @transfer.DirectTransferCopying
    | @transfer.DirectTransferSourceSettled
    | @transfer.DirectTransferCommitted => ()
    @transfer.DirectTransferReconciliationRequired =>
      return Err(ReconciliationRequired)
  }
  Ok(record)
}

///|
/// The existing Direct receiver owns one allocation use per Transfer.
pub fn direct_destination_use_id() -> String {
  "direct-destination"
}

///|
/// Stores one exact direct Transfer chunk in its destination-owned generation.
/// Replays return the already verified generation without rewriting bytes.
pub fn write_durable_direct_destination_chunk(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  index : Int32,
  body : Bytes,
) -> Result[@filesystem.NativeFileGeneration, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "direct" || index < 0 {
    return Err(InvalidRequest)
  }
  let record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  if @transfer.direct_transfer_progress(record) !=
    @transfer.DirectTransferCopying {
    return Err(ReconciliationRequired)
  }
  let cids = @transfer.request_chunk_cids(request)
  let lengths = @transfer.request_chunk_byte_lengths(request)
  if index >= cids.length() || cids.length() != lengths.length() {
    return Err(InvalidRequest)
  }
  prepare_destination_chunk_with_loader(
    journal,
    root,
    request,
    direct_destination_use_id(),
    index,
    cids[index],
    lengths[index],
    () => Ok(body),
  )
}

///|
/// Commits a direct destination only after every exact chunk generation is
/// durable and its destination receipt is stored.
pub fn commit_durable_direct_destination(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "direct" {
    return Err(InvalidRequest)
  }
  let cids = @transfer.request_chunk_cids(request)
  let lengths = @transfer.request_chunk_byte_lengths(request)
  if cids.length() != lengths.length() {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  let generations : Array[@filesystem.NativeFileGeneration] = []
  for index, expected_cid in cids {
    let generation = match
      prepare_destination_chunk_with_loader(
        journal,
        root,
        request,
        direct_destination_use_id(),
        index,
        expected_cid,
        lengths[index],
        () => Err(ReconciliationRequired),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    generations.push(generation)
  }
  match root.sync_directory() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  let material_generation = match
    destination_material_generation(request, generations) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let receipt = match
    @transfer.prepare_destination_receipt(request, material_generation) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match journal.commit_destination_receipt(receipt, request) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  let mut record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  match @transfer.direct_transfer_progress(record) {
    @transfer.DirectTransferCopying => {
      let transition = match
        @transfer.prepare_source_settled(record, true, false) {
        Ok(value) => value
        Err(issue) => return Err(Protocol(issue))
      }
      match journal.commit_transition(transition) {
        Ok(_) => ()
        Err(issue) => return Err(Durable(issue))
      }
      record = match journal.require(request) {
        Ok(value) => value
        Err(issue) => return Err(Durable(issue))
      }
    }
    @transfer.DirectTransferSourceSettled | @transfer.DirectTransferCommitted =>
      ()
    _ => return Err(ReconciliationRequired)
  }
  if @transfer.direct_transfer_progress(record) ==
    @transfer.DirectTransferSourceSettled {
    let transition = match @transfer.prepare_destination_commit(record) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match journal.commit_transition(transition) {
      Ok(_) => ()
      Err(issue) => return Err(Durable(issue))
    }
    record = match journal.require(request) {
      Ok(value) => value
      Err(issue) => return Err(Durable(issue))
    }
  }
  if @transfer.record_is_destination_committed(record) {
    Ok(record)
  } else {
    Err(ReconciliationRequired)
  }
}

///|
/// Return the receipt already saved by the destination's commit. This is
/// evidence of the exact transfer, not a reader or a grant to start work.
pub fn observe_committed_direct_destination_receipt(
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
) -> Result[
  @transfer.RemoteTransferDestinationReceipt,
  NativeRemoteTransferClientIssue,
] {
  if @transfer.request_route(request) != @transfer.DirectStream {
    return Err(InvalidRequest)
  }
  match journal.require(request) {
    Ok(record) if @transfer.record_is_destination_committed(record) => ()
    Ok(_) => return Err(ReconciliationRequired)
    Err(issue) => return Err(Durable(issue))
  }
  match journal.inspect_destination_receipt(request) {
    Ok(Some(receipt)) => Ok(receipt)
    Ok(None) => Err(ReconciliationRequired)
    Err(issue) => Err(Durable(issue))
  }
}

///|
/// Cancels an uncommitted direct destination and returns its holding only
/// after every owned generation is durably absent.
pub fn cancel_durable_direct_destination(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "direct" {
    return Err(InvalidRequest)
  }
  let mut record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  if @transfer.record_is_destination_committed(record) {
    return Ok(record)
  }
  if !@transfer.direct_transfer_cleanup_confirmed(record) {
    let state = @transfer.record_projection(record)
    if state[1] != 3 && state[1] != 4 {
      let failed = match @transfer.prepare_failure(record, true, true) {
        Ok(value) => value
        Err(issue) => return Err(Protocol(issue))
      }
      match journal.commit_transition(failed) {
        Ok(_) => ()
        Err(issue) => return Err(Durable(issue))
      }
      record = match journal.require(request) {
        Ok(value) => value
        Err(issue) => return Err(Durable(issue))
      }
    }
  }
  let chunk_count = @transfer.request_chunk_cids(request).length()
  for index = 0; index < chunk_count; index = index + 1 {
    let allocation = match
      journal.inspect_destination_allocation_if_present(
        request,
        direct_destination_use_id(),
        index,
      ) {
      Ok(Some(value)) => value
      Ok(None) => continue
      Err(issue) => return Err(Durable(issue))
    }
    let reclaiming = match @journal.destination_allocation_phase(allocation) {
      @journal.DestinationAllocationIntent =>
        match journal.release_destination_allocation_intent(allocation) {
          Ok(value) => value
          Err(issue) => return Err(Durable(issue))
        }
      @journal.DestinationAllocationStagingOwned(ownership) => {
        let generation = match
          root.inspect_generation(
            @journal.destination_allocation_staging_name(allocation),
          ) {
          Ok(Some(value)) if value.device == ownership.device &&
            value.inode == ownership.inode => value
          Ok(None) => return Err(ReconciliationRequired)
          Ok(Some(_)) => return Err(ReconciliationRequired)
          Err(issue) => return Err(Destination(issue))
        }
        let owned = match
          journal.begin_destination_allocation_reclaim(allocation) {
          Ok(value) => value
          Err(issue) => return Err(Durable(issue))
        }
        match
          root.reclaim_generation(
            @journal.destination_allocation_staging_name(owned),
            generation,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Destination(issue))
        }
        match root.sync_directory() {
          Ok(_) => ()
          Err(issue) => return Err(Destination(issue))
        }
        match journal.finish_destination_allocation_reclaim(owned) {
          Ok(value) => value
          Err(issue) => return Err(Durable(issue))
        }
      }
      @journal.DestinationAllocationSealed(_)
      | @journal.DestinationAllocationReused(_) =>
        match journal.begin_destination_allocation_reclaim(allocation) {
          Ok(value) => value
          Err(issue) => return Err(Durable(issue))
        }
      @journal.DestinationAllocationReclaimingOwned(_)
      | @journal.DestinationAllocationReclaimingSealed(_)
      | @journal.DestinationAllocationReleased => allocation
    }
    match @journal.destination_allocation_phase(reclaiming) {
      @journal.DestinationAllocationReclaimingSealed(generation) => {
        match
          root.reclaim_generation(
            @journal.destination_allocation_final_name(reclaiming),
            generation,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Destination(issue))
        }
        match root.sync_directory() {
          Ok(_) => ()
          Err(issue) => return Err(Destination(issue))
        }
        match journal.finish_destination_allocation_reclaim(reclaiming) {
          Ok(_) => ()
          Err(issue) => return Err(Durable(issue))
        }
      }
      @journal.DestinationAllocationReclaimingOwned(_) =>
        return Err(ReconciliationRequired)
      _ => ()
    }
  }
  match root.sync_directory() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  match journal.release_destination_holding(request) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  if !@transfer.direct_transfer_cleanup_confirmed(record) {
    let cleaned = match @transfer.prepare_cleanup(record, true, true, true) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match journal.commit_transition(cleaned) {
      Ok(_) => ()
      Err(issue) => return Err(Durable(issue))
    }
    record = match journal.require(request) {
      Ok(value) => value
      Err(issue) => return Err(Durable(issue))
    }
  }
  if @transfer.direct_transfer_cleanup_confirmed(record) {
    Ok(record)
  } else {
    Err(ReconciliationRequired)
  }
}

///|
/// Pins one exact committed Store-route destination for a consumer
/// occurrence. The returned owner remains responsible for the durable reader
/// pin until `release_destination_material_use` succeeds.
pub fn pin_durable_store_destination_material(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  reader_id : String,
  expected_receipt_cid : String,
) -> Result[NativeRemoteDestinationMaterialUse, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "store" {
    return Err(InvalidRequest)
  }
  pin_durable_destination_material(
    journal, root, request, use_id, reader_id, expected_receipt_cid,
  )
}

///|
/// Borrow an exact committed Direct destination. Its allocation use is fixed
/// by the existing Direct receiver; the reader is the consumer occurrence.
pub fn pin_durable_direct_destination_material(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  reader_id : String,
  expected_receipt_cid : String,
) -> Result[NativeRemoteDestinationMaterialUse, NativeRemoteTransferClientIssue] {
  if @transfer.request_route(request) != @transfer.DirectStream {
    return Err(InvalidRequest)
  }
  pin_durable_destination_material(
    journal,
    root,
    request,
    direct_destination_use_id(),
    reader_id,
    expected_receipt_cid,
  )
}

///|
/// Restore the existing Direct receiver cleanup duty, without reviving a
/// returned borrow. The journal checks the exact committed receipt and excludes
/// live readers before admitting or resuming reclaim. This grants no payload
/// access and works after a lost cleanup reply or process reconstruction.
pub fn recover_durable_direct_destination_cleanup(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  expected_receipt_cid : String,
) -> Result[NativeRemoteDestinationMaterialUse, NativeRemoteTransferClientIssue] {
  if @transfer.request_route(request) != @transfer.DirectStream {
    return Err(InvalidRequest)
  }
  let receipt = match journal.inspect_destination_receipt(request) {
    Ok(Some(value)) if @transfer.destination_receipt_cid(value) ==
      expected_receipt_cid => value
    Ok(_) => return Err(ReconciliationRequired)
    Err(issue) => return Err(Durable(issue))
  }
  match journal.begin_destination_material_reclaim(request, receipt) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  Ok({
    journal,
    root,
    request,
    receipt,
    use_id: direct_destination_use_id(),
    reader_id: "receiver-cleanup:" + @transfer.request_cid(request),
    allocations: [],
    generations: [],
    reading: false,
    reader_cleanup: None,
    validated: false,
    pin: ReaderPinReturned,
  })
}

///|
/// Prepare the exact Direct reader before entering its fallible Journal Write.
/// The caller retains this owner before asking it to pin.
pub fn prepare_committed_direct_destination_reader(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  reader_id : String,
) -> Result[NativeRemoteDestinationMaterialUse, NativeRemoteTransferClientIssue] {
  if reader_id.is_empty() {
    return Err(InvalidRequest)
  }
  observe_committed_direct_destination_receipt(journal, request).map(receipt => {
    prepare_destination_material_use(
      journal,
      root,
      request,
      receipt,
      direct_destination_use_id(),
      reader_id,
    )
  })
}

///|
fn pin_durable_destination_material(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  reader_id : String,
  expected_receipt_cid : String,
) -> Result[NativeRemoteDestinationMaterialUse, NativeRemoteTransferClientIssue] {
  if use_id.is_empty() ||
    reader_id.is_empty() ||
    expected_receipt_cid.is_empty() {
    return Err(InvalidRequest)
  }
  let receipt = match journal.inspect_destination_receipt(request) {
    Ok(Some(value)) => value
    Ok(None) => return Err(ReconciliationRequired)
    Err(issue) => return Err(Durable(issue))
  }
  if @transfer.destination_receipt_cid(receipt) != expected_receipt_cid {
    return Err(ReconciliationRequired)
  }
  let material = prepare_destination_material_use(
    journal, root, request, receipt, use_id, reader_id,
  )
  material.pin_reader().map(_ => material)
}

///|
fn prepare_destination_material_use(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  use_id : String,
  reader_id : String,
) -> NativeRemoteDestinationMaterialUse {
  {
    journal,
    root,
    request,
    receipt,
    use_id,
    reader_id,
    allocations: [],
    generations: [],
    reading: false,
    reader_cleanup: None,
    validated: false,
    pin: ReaderPinPrepared,
  }
}

///|
pub fn NativeRemoteDestinationMaterialUse::pin_reader(
  self : Self,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  match self.pin {
    ReaderPinReturned => return Err(ReconciliationRequired)
    ReaderPinned => return Ok(())
    ReaderPinPrepared | ReaderPinUnconfirmed => ()
  }
  self.pin = ReaderPinUnconfirmed
  self.journal
  .acquire_destination_reader(self.request, self.receipt, self.reader_id)
  .map_err(issue => Durable(issue))
  .map(_ => self.pin = ReaderPinned)
}

///|
/// Fixes the exact physical generations named by a committed destination
/// receipt without rereading their payload. Callers must still wait for a
/// successful `stream_destination_material_use` before committing a result
/// derived from the bytes.
pub fn validate_destination_material_use(
  material : NativeRemoteDestinationMaterialUse,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  if !(material.pin is ReaderPinned) ||
    material.reading ||
    material.reader_cleanup is Some(_) {
    return Err(ReconciliationRequired)
  }
  match
    material.journal.validate_destination_reader(
      material.request,
      material.receipt,
      material.reader_id,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  let cids = @transfer.request_chunk_cids(material.request)
  let lengths = @transfer.request_chunk_byte_lengths(material.request)
  if cids.length() != lengths.length() {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  let allocations : Array[@journal.NativeRemoteDestinationAllocation] = []
  let generations : Array[@filesystem.NativeFileGeneration] = []
  for index, length in lengths {
    let allocation = match
      material.journal.inspect_destination_allocation(
        material.request,
        material.use_id,
        index,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Durable(issue))
    }
    let generation = match @journal.destination_allocation_phase(allocation) {
      @journal.DestinationAllocationSealed(value)
      | @journal.DestinationAllocationReused(value) => value
      _ => return Err(ReconciliationRequired)
    }
    if generation.size != length ||
      @journal.destination_allocation_final_name(allocation) !=
      destination_object_name(material.request, index).unwrap_or("") ||
      !material.root.verify_generation(
        @journal.destination_allocation_final_name(allocation),
        generation,
      ) {
      return Err(ReconciliationRequired)
    }
    allocations.push(allocation)
    generations.push(generation)
  }
  let actual = match
    destination_material_generation(material.request, generations) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if actual != destination_material_use_generation(material) {
    return Err(ReconciliationRequired)
  }
  match
    material.journal.validate_destination_reader(
      material.request,
      material.receipt,
      material.reader_id,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  material.allocations = allocations
  material.generations = generations
  material.validated = true
  Ok(())
}

///|
/// Rechecks that an acquired reader still names the exact committed physical
/// generations. This grants no execution or logical identity authority.
pub fn destination_material_use_available(
  material : NativeRemoteDestinationMaterialUse,
) -> Bool {
  validate_destination_material_use(material) is Ok(_)
}

///|
fn NativeRemoteDestinationMaterialUse::return_reader(
  self : Self,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  let result = match self.reader_cleanup {
    None => return Ok(())
    Some(DestinationReaderOpen(failure)) => failure.retry_cleanup()
    Some(DestinationReader(reader)) => reader.close()
  }
  result
  .map_err(issue => Destination(issue))
  .map(_ => self.reader_cleanup = None)
}

///|
fn stream_destination_chunk(
  reader : @filesystem.Reader,
  max_read_bytes : Int32,
  expected_length : Int64,
  expected_cid : String,
  consume : (Bytes) -> Result[Unit, String],
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  let hash = @sha.hasher()
  let mut length = 0L
  while true {
    let chunk = match reader.next(max_read_bytes) {
      Ok(value) => value
      Err(issue) => return Err(Destination(issue))
    }
    length += chunk.bytes.length().to_int64()
    @sha.update(hash, chunk.bytes) catch {
      _ => return Err(Protocol(@transfer.InvalidTransfer))
    }
    if !chunk.bytes.is_empty() || (chunk.eof && length == 0L) {
      match consume(chunk.bytes) {
        Ok(_) => ()
        Err(message) => return Err(Consumer(message))
      }
    }
    if chunk.eof {
      break
    }
  }
  match reader.finish() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  let digest = @sha.finish_hex(hash) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  if length != expected_length || "sha256:" + digest != expected_cid {
    return Err(SourceMismatch)
  }
  Ok(())
}

///|
/// Streams each manifest chunk through a bounded buffer while verifying its
/// physical digest. A consumer must treat bytes as provisional until this
/// function returns successfully.
pub fn stream_destination_material_use(
  material : NativeRemoteDestinationMaterialUse,
  max_read_bytes : Int32,
  consume : (Int32, Bytes) -> Result[Unit, String],
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  if !(material.pin is ReaderPinned) ||
    material.reading ||
    material.reader_cleanup is Some(_) ||
    !material.validated ||
    !@transfer.valid_destination_read_window(max_read_bytes) {
    return Err(InvalidRequest)
  }
  let expected_cids = @transfer.request_chunk_cids(material.request)
  let expected_lengths = @transfer.request_chunk_byte_lengths(material.request)
  if material.generations.length() != expected_cids.length() ||
    expected_cids.length() != expected_lengths.length() {
    return Err(ReconciliationRequired)
  }
  material.reading = true
  defer {
    material.reading = false
  }
  for index, generation in material.generations {
    let name = @journal.destination_allocation_final_name(
      material.allocations[index],
    )
    let reader = match
      material.root.open_reader_with_custody(name, generation) {
      Ok(value) => value
      Err(failure) => {
        material.reader_cleanup = Some(DestinationReaderOpen(failure))
        ignore(material.return_reader())
        return Err(Destination(failure.issue()))
      }
    }
    material.reader_cleanup = Some(DestinationReader(reader))
    let copied = stream_destination_chunk(
      reader,
      max_read_bytes,
      expected_lengths[index],
      expected_cids[index],
      bytes => consume(index, bytes),
    )
    let returned = material.return_reader()
    match copied.bind(_ => returned) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// Releases only this consumer occurrence. Destination capacity remains held
/// until the material is explicitly reclaimed.
pub fn release_destination_material_use(
  material : NativeRemoteDestinationMaterialUse,
) -> Result[Bool, NativeRemoteTransferClientIssue] {
  if material.reading {
    return Err(ReconciliationRequired)
  }
  match material.pin {
    ReaderPinPrepared | ReaderPinReturned => {
      material.pin = ReaderPinReturned
      return Ok(false)
    }
    ReaderPinUnconfirmed | ReaderPinned => ()
  }
  match material.return_reader() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let released = match
    material.journal.release_destination_reader(
      material.request,
      material.receipt,
      material.reader_id,
    ) {
    Ok(value) => value
    // This exact row is absent after returning the original Write. A failed
    // pin can reserve its ordinal without admitting the Reader itself.
    Err(@journal.Physical(@sqlite.NotFound)) if material.pin
      is ReaderPinUnconfirmed => false
    Err(issue) => return Err(Durable(issue))
  }
  material.pin = ReaderPinReturned
  Ok(released)
}

///|
/// Reclaims a destination material after this use has stopped. The durable
/// material state prevents new readers before physical deletion begins, and
/// capacity is returned only after every owned generation is durably absent.
pub fn reclaim_durable_store_destination_material(
  material : NativeRemoteDestinationMaterialUse,
) -> Result[Bool, NativeRemoteTransferClientIssue] {
  reclaim_durable_destination_material(material)
}

///|
/// Direct and Store destinations share the same durable material cleanup Owner.
pub fn reclaim_durable_destination_material(
  material : NativeRemoteDestinationMaterialUse,
) -> Result[Bool, NativeRemoteTransferClientIssue] {
  if material.reading {
    return Err(ReconciliationRequired)
  }
  match release_destination_material_use(material) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    material.journal.begin_destination_material_reclaim(
      material.request,
      material.receipt,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  let lengths = @transfer.request_chunk_byte_lengths(material.request)
  for index, _ in lengths {
    let allocation = match
      material.journal.inspect_destination_allocation(
        material.request,
        material.use_id,
        index,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Durable(issue))
    }
    let reclaiming = match @journal.destination_allocation_phase(allocation) {
      @journal.DestinationAllocationSealed(_)
      | @journal.DestinationAllocationReused(_) =>
        match
          material.journal.begin_destination_allocation_reclaim(allocation) {
          Ok(value) => value
          Err(issue) => return Err(Durable(issue))
        }
      @journal.DestinationAllocationReclaimingOwned(_)
      | @journal.DestinationAllocationReclaimingSealed(_)
      | @journal.DestinationAllocationReleased => allocation
      _ => return Err(ReconciliationRequired)
    }
    match @journal.destination_allocation_phase(reclaiming) {
      @journal.DestinationAllocationReclaimingSealed(generation) =>
        match
          material.root.reclaim_generation(
            @journal.destination_allocation_final_name(reclaiming),
            generation,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Destination(issue))
        }
      @journal.DestinationAllocationReclaimingOwned(_) =>
        return Err(ReconciliationRequired)
      @journal.DestinationAllocationReleased => continue
      _ => return Err(ReconciliationRequired)
    }
    match material.root.sync_directory() {
      Ok(_) => ()
      Err(issue) => return Err(Destination(issue))
    }
    match material.journal.finish_destination_allocation_reclaim(reclaiming) {
      Ok(_) => ()
      Err(issue) => return Err(Durable(issue))
    }
  }
  match material.root.sync_directory() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  match
    material.journal.finish_destination_material_reclaim(
      material.request,
      material.receipt,
      true,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Durable(issue))
  }
}

///|
fn direct_destination_envelope_exchange(
  client : @http.Client,
  url : String,
  request : @transfer.RemoteTransferRequest,
  observe_material~ : Bool = false,
) -> Result[@http.NativeHttpResponse, NativeRemoteTransferClientIssue] {
  let projection = @transfer.request_projection(request)
  let envelope = match @transfer.transfer_admission_envelope_json(request) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  let headers : Array[@http.NativeHttpHeader] = [
    { name: "content-type", value: "application/json", },
    { name: "content-length", value: envelope.length().to_string(), },
    { name: "actql-transfer-cid", value: @transfer.request_cid(request), },
    { name: "actql-manifest-cid", value: projection[7], },
  ]
  if observe_material {
    headers.push({ name: "actql-transfer-observe-material", value: "1", })
  }
  client
  .request(@http.Post, url, headers, envelope)
  .map_err(issue => Physical(issue))
}

///|
fn admit_direct_destination(
  client : @http.Client,
  base : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  direct_destination_envelope_exchange(client, base, request).bind(response => {
    transfer_response(response, request)
  })
}

///|
/// Observe the authenticated receiver's original receipt after Direct HTTP
/// commit, including after either process has restarted.
pub fn read_direct_destination_receipt(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[
  @transfer.RemoteTransferDestinationReceipt,
  NativeRemoteTransferClientIssue,
] {
  observe_direct_destination_material(client, origin, request, false).map(pair => {
    pair.0
  })
}

///|
/// The same authenticated receipt request can also observe physical custody.
/// HTTP 410 includes the exact receipt only after the receiver durably
/// confirms material release. A missing or reclaiming receiver proves neither.
pub fn observe_direct_destination_material(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  observe_material : Bool,
) -> Result[
  (@transfer.RemoteTransferDestinationReceipt, Bool),
  NativeRemoteTransferClientIssue,
] {
  let (base, _) = match direct_location(origin, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let response = match
    direct_destination_envelope_exchange(
      client,
      base + "/receipt",
      request,
      observe_material~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if response.status != 200 && !(observe_material && response.status == 410) {
    return Err(Rejected(response.status))
  }
  if response.body.length() > 4096 {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  let body = @utf8.decode(response.body) catch {
    _ => return Err(Protocol(@transfer.InvalidTransfer))
  }
  @transfer.admit_destination_receipt_json(
    body,
    request,
    "sha256:" + @sha.hex(response.body),
  )
  .map_err(issue => Protocol(issue))
  .map(receipt => (receipt, response.status == 410))
}

///|
/// Complete a sender's known-stopped occurrence by reading its exact committed
/// destination receipt. A missing receipt leaves the existing state intact.
pub fn reconcile_settled_direct_destination_receipt(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  record : @transfer.RemoteTransferRecord,
) -> Result[
  (@transfer.RemoteTransferRecord, @transfer.RemoteTransferDestinationReceipt),
  NativeRemoteTransferClientIssue,
] {
  let request = @transfer.record_request(record)
  let progress = @transfer.direct_transfer_progress(record)
  if progress != @transfer.DirectTransferSourceSettled &&
    progress != @transfer.DirectTransferCommitted {
    return Err(ReconciliationRequired)
  }
  let receipt = match read_direct_destination_receipt(client, origin, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if progress == @transfer.DirectTransferSourceSettled {
    let committed = match @transfer.prepare_destination_commit(record) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match commit_durable_transition(journal, committed) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok((record, receipt))
}

///|
fn commit_direct_destination(
  client : @http.Client,
  transfer_url : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  transfer_exchange(
    client,
    @http.Post,
    transfer_url + "/commit",
    [{ name: "content-length", value: "0", }],
    b"",
    request,
  )
}

///|
priv enum DirectSendFailure {
  DirectCopyFailed(NativeRemoteTransferClientIssue)
  DirectCommitUnknown(NativeRemoteTransferClientIssue)
  DirectSourceStopFailed(NativeRemoteTransferClientIssue)
  DirectSourceSettlementFailed(NativeRemoteTransferClientIssue)
}

///|
fn send_direct_transfer_operation_from_source(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  admitted~ : @transfer.RemoteTransferRecord? = None,
  before_commit~ : () -> Result[Unit, NativeRemoteTransferClientIssue] = () => {
    Ok(())
  },
) -> Result[@transfer.RemoteTransferRecord, DirectSendFailure] {
  match admit_chunk_source(request, source, "direct") {
    Err(issue) => return Err(DirectCopyFailed(issue))
    Ok(_) => ()
  }
  let (base, transfer_url) = match direct_location(origin, request) {
    Ok(value) => value
    Err(issue) => return Err(DirectCopyFailed(issue))
  }
  let admitted = match admitted {
    Some(value) => value
    None =>
      match admit_direct_destination(client, base, request) {
        Ok(value) => value
        Err(issue) => return Err(DirectCopyFailed(issue))
      }
  }
  if @transfer.record_is_destination_committed(admitted) {
    match source.close_source() {
      Ok(_) => ()
      Err(issue) => return Err(DirectSourceStopFailed(Consumer(issue)))
    }
    return Ok(admitted)
  }
  let chunk_count = @transfer.request_chunk_cids(request).length()
  for index = 0; index < chunk_count; index = index + 1 {
    let chunk = match source.read_chunk(request) {
      Ok(value) => value
      Err(issue) => return Err(DirectCopyFailed(issue))
    }
    let uploaded = transfer_exchange(
      client,
      @http.Put,
      transfer_url + "/chunks/" + index.to_string(),
      [
        { name: "content-type", value: "application/octet-stream", },
        { name: "content-length", value: chunk.length().to_string(), },
      ],
      chunk,
      request,
    )
    if uploaded is Err(issue) {
      return Err(DirectCopyFailed(issue))
    }
  }
  match source.finish_source(request) {
    Ok(_) => ()
    Err(issue) => return Err(DirectCopyFailed(issue))
  }
  match before_commit() {
    Ok(_) => ()
    Err(issue) => return Err(DirectSourceSettlementFailed(issue))
  }
  let committed = commit_direct_destination(client, transfer_url, request)
  match committed {
    Err(issue) => Err(DirectCommitUnknown(issue))
    Ok(record) =>
      if @transfer.record_is_destination_committed(record) {
        Ok(record)
      } else {
        Err(DirectCommitUnknown(Protocol(@transfer.InvalidTransfer)))
      }
  }
}

///|
pub fn send_direct_transfer_from_source(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferSendFailure] {
  match
    send_direct_transfer_operation_from_source(client, origin, request, source) {
    Ok(record) => Ok(record)
    Err(DirectCommitUnknown(issue))
    | Err(DirectSourceSettlementFailed(issue)) =>
      Err({
        issue,
        source: if source.stopped {
          None
        } else {
          Some(source)
        },
        cleanup: None,
      })
    Err(DirectSourceStopFailed(issue)) => Err(failed_stream_send(issue, source))
    Err(DirectCopyFailed(issue)) => {
      match direct_location(origin, request) {
        Ok((_, transfer_url)) =>
          ignore(direct_cancel(client, transfer_url, request))
        Err(_) => ()
      }
      Err(failed_stream_send(issue, source))
    }
  }
}

///|
pub fn send_direct_transfer(
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  chunks : Array[Bytes],
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let source = array_chunk_source(request, chunks)
  match send_direct_transfer_from_source(client, origin, request, source) {
    Ok(record) => Ok(record)
    Err(failure) => Err(failure.issue)
  }
}

///|
fn commit_durable_transition(
  journal : @journal.Journal,
  transition : @transfer.RemoteTransferTransition,
) -> Result[Unit, NativeRemoteTransferClientIssue] {
  match journal.commit_transition(transition) {
    Ok(_) => Ok(())
    Err(issue) => Err(Durable(issue))
  }
}

///|
fn require_durable_record(
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  match journal.require(request) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Durable(issue))
  }
}

///|
fn send_durable_direct_transfer_operation(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  cleanup_destination : Array[Bool],
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let (_, accepted) = match journal.accept(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  let record = accepted
  let mut progress = @transfer.direct_transfer_progress(record)
  if progress == @transfer.DirectTransferCommitted {
    match source.close_source() {
      Ok(_) => ()
      Err(issue) => return Err(Consumer(issue))
    }
    return Ok(record)
  }
  if progress == @transfer.DirectTransferReconciliationRequired {
    return Err(ReconciliationRequired)
  }
  if progress == @transfer.DirectTransferStart {
    let transition = match @transfer.prepare_start(record) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match commit_durable_transition(journal, transition) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    progress = @transfer.direct_transfer_progress(record)
  }
  let remote = if progress == @transfer.DirectTransferSourceSettled {
    match source.close_source() {
      Ok(_) => ()
      Err(issue) => return Err(Consumer(issue))
    }
    let (base, transfer_url) = match direct_location(origin, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let admitted = match admit_direct_destination(client, base, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if @transfer.record_is_destination_committed(admitted) {
      Ok(admitted)
    } else {
      commit_direct_destination(client, transfer_url, request)
    }
  } else if progress == @transfer.DirectTransferCopying {
    let (base, _) = match direct_location(origin, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let observed = match admit_direct_destination(client, base, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if @transfer.record_is_destination_committed(observed) {
      match source.close_source() {
        Ok(_) => ()
        Err(issue) => return Err(Consumer(issue))
      }
      Ok(observed)
    } else {
      match
        send_direct_transfer_operation_from_source(
          client,
          origin,
          request,
          source,
          admitted=Some(observed),
          before_commit=() => {
            // Persist confirmed source stop before the first commit request.
            // An uncertain reply can then resume without reading a chunk.
            let transition = match
              @transfer.prepare_source_settled(record, true, false) {
              Ok(value) => value
              Err(issue) => return Err(Protocol(issue))
            }
            commit_durable_transition(journal, transition)
          },
        ) {
        Ok(value) => Ok(value)
        Err(DirectCopyFailed(issue)) => {
          cleanup_destination[0] = true
          Err(issue)
        }
        Err(DirectSourceStopFailed(issue))
        | Err(DirectSourceSettlementFailed(issue)) => Err(issue)
        Err(DirectCommitUnknown(_)) => Err(ReconciliationRequired)
      }
    }
  } else {
    return Err(ReconciliationRequired)
  }
  match remote {
    Err(issue) => return Err(issue)
    Ok(value) =>
      if !@transfer.record_is_destination_committed(value) {
        return Err(Protocol(@transfer.InvalidTransfer))
      }
  }
  if @transfer.direct_transfer_progress(record) ==
    @transfer.DirectTransferCopying {
    let settled = match @transfer.prepare_source_settled(record, true, false) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match commit_durable_transition(journal, settled) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let committed = match @transfer.prepare_destination_commit(record) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match commit_durable_transition(journal, committed) {
    Ok(_) => Ok(record)
    Err(issue) => Err(issue)
  }
}

///|
/// Reconcile only an already started direct occurrence. The physical query
/// must return the original committed destination; no payload reads, writes,
/// new admission or commit requests are allowed by this continuation.
fn reconcile_durable_direct_operation(
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  current : () -> Bool,
  query : () -> Result[
    @transfer.RemoteTransferRecord,
    NativeRemoteTransferClientIssue,
  ],
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let projection = @transfer.request_projection(request)
  if projection[1] != "direct" ||
    source.index != 0 ||
    projection[6] != source.material_generation ||
    projection[7] != source.physical_manifest_cid {
    return Err(SourceMismatch)
  }
  if !current() {
    return Err(ReconciliationRequired)
  }
  let mut record = match require_durable_record(journal, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let progress = @transfer.direct_transfer_progress(record)
  if progress != @transfer.DirectTransferCopying &&
    progress != @transfer.DirectTransferSourceSettled &&
    progress != @transfer.DirectTransferCommitted {
    return Err(ReconciliationRequired)
  }
  let remote = match query() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !current() {
    return Err(ReconciliationRequired)
  }
  if @transfer.record_request_identity(remote) != @transfer.request_cid(request) {
    return Err(SourceMismatch)
  }
  if !@transfer.record_is_destination_committed(remote) {
    return Err(ReconciliationRequired)
  }
  // Local stop is independently confirmed by the actual source owner. An
  // observed receiver commit is not evidence that a local reader has stopped.
  match source.close_source() {
    Ok(_) => ()
    Err(issue) => return Err(Consumer(issue))
  }
  if !current() {
    return Err(ReconciliationRequired)
  }
  // Reload after physical access: another observer may have committed or
  // cancelled this occurrence. Never apply a stale pre-query revision.
  record = match require_durable_record(journal, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let progress = @transfer.direct_transfer_progress(record)
  if progress == @transfer.DirectTransferCommitted {
    return Ok(record)
  }
  if progress == @transfer.DirectTransferCopying {
    let settled = match @transfer.prepare_source_settled(record, true, false) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match commit_durable_transition(journal, settled) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    record = match require_durable_record(journal, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  } else if progress != @transfer.DirectTransferSourceSettled {
    return Err(ReconciliationRequired)
  }
  let committed = match @transfer.prepare_destination_commit(record) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match commit_durable_transition(journal, committed) {
    Ok(_) => require_durable_record(journal, request)
    Err(issue) => Err(issue)
  }
}

///|
/// Query the original direct destination and reconcile a saved sender whose
/// commit response was lost. An uncommitted destination remains unresolved;
/// this API never uploads payload, creates an attempt or sends a commit.
/// Current authorization/lifetime must be checked by the trusted caller port.
pub fn reconcile_durable_direct_transfer_from_source(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
  current : () -> Bool,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferSendFailure] {
  let operation = () => {
    let (_, transfer_url) = match direct_location(origin, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    reconcile_durable_direct_operation(journal, request, source, current, () => {
      transfer_exchange(client, @http.Get, transfer_url, [], b"", request)
    })
  }
  match operation() {
    Ok(record) => Ok(record)
    Err(issue) => Err(failed_stream_send(issue, source))
  }
}

///|
pub fn send_durable_direct_transfer_from_source(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferSendFailure] {
  let cleanup_destination = [false]
  match
    send_durable_direct_transfer_operation(
      journal, client, origin, request, source, cleanup_destination,
    ) {
    Ok(record) => Ok(record)
    Err(issue) =>
      if cleanup_destination[0] {
        Err(
          failed_durable_direct_stream_send(issue, source, () => {
            match
              cancel_durable_direct_transfer(journal, client, origin, request) {
              Ok(record) => @transfer.direct_transfer_cleanup_confirmed(record)
              Err(_) => false
            }
          }),
        )
      } else {
        Err(failed_stream_send(issue, source))
      }
  }
}

///|
pub fn send_durable_direct_transfer(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  chunks : Array[Bytes],
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let source = array_chunk_source(request, chunks)
  match
    send_durable_direct_transfer_from_source(
      journal, client, origin, request, source,
    ) {
    Ok(record) => Ok(record)
    Err(failure) => Err(failure.issue)
  }
}

///|
/// Cancel a durable direct Transfer only after the destination confirms that
/// source access stopped and its temporary generation was reclaimed.
pub fn cancel_durable_direct_transfer(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if @transfer.request_projection(request)[1] != "direct" {
    return Err(InvalidRequest)
  }
  let mut record = match require_durable_record(journal, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @transfer.record_is_destination_committed(record) {
    return Err(InvalidRequest)
  }
  if @transfer.direct_transfer_cleanup_confirmed(record) {
    return Ok(record)
  }
  let (_, transfer_url) = match direct_location(origin, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let remote = match direct_cancel(client, transfer_url, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !@transfer.direct_transfer_cleanup_confirmed(remote) {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  let failure = match @transfer.prepare_failure(record, true, true) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match commit_durable_transition(journal, failure) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  record = match require_durable_record(journal, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let cleanup = match @transfer.prepare_cleanup(record, true, true, true) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match commit_durable_transition(journal, cleanup) {
    Ok(_) => require_durable_record(journal, request)
    Err(issue) => Err(issue)
  }
}

///|
fn send_durable_store_upload_operation(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let (_, accepted) = match journal.accept(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  let mut record = accepted
  let mut progress = @transfer.store_upload_progress(record)
  if progress == @transfer.StoreUploadCommitted {
    match source.close_source() {
      Ok(_) => ()
      Err(issue) => return Err(Consumer(issue))
    }
    return Ok(record)
  }
  if progress == @transfer.StoreUploadSealed {
    match source.close_source() {
      Ok(_) => ()
      Err(issue) => return Err(Consumer(issue))
    }
    let observed = match
      await_store_destination_commit(client, origin, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    return commit_store_destination_observation(
      journal, request, record, observed,
    )
  }
  if progress == @transfer.StoreUploadReconciliationRequired {
    return Err(ReconciliationRequired)
  }
  if progress == @transfer.StoreUploadStart {
    let transition = match @transfer.prepare_start(record) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match commit_durable_transition(journal, transition) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    record = match require_durable_record(journal, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    progress = @transfer.store_upload_progress(record)
  }
  if progress != @transfer.StoreUploadCopying {
    return Err(ReconciliationRequired)
  }
  match upload_store_transfer_from_source(client, origin, request, source) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let settled = match @transfer.prepare_source_settled(record, true, true) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match commit_durable_transition(journal, settled) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  record = match require_durable_record(journal, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let observed = match await_store_destination_commit(client, origin, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  commit_store_destination_observation(journal, request, record, observed)
}

///|
pub fn send_durable_store_upload_from_source(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  source : NativeRemoteTransferChunkSource,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferSendFailure] {
  match
    send_durable_store_upload_operation(
      journal, client, origin, request, source,
    ) {
    Ok(record) => Ok(record)
    Err(issue) => Err(failed_stream_send(issue, source))
  }
}

///|
pub fn send_durable_store_upload(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  chunks : Array[Bytes],
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  let source = array_chunk_source(request, chunks)
  match
    send_durable_store_upload_from_source(
      journal, client, origin, request, source,
    ) {
    Ok(record) => Ok(record)
    Err(failure) => Err(failure.issue)
  }
}

///|
pub fn receive_durable_store_transfer(
  journal : @journal.Journal,
  client : @http.Client,
  destination_root : @filesystem.Root,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  max_destination_bytes : Int64,
  max_destination_objects : Int64,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if !origin.has_prefix("https://") ||
    origin.has_suffix("/") ||
    use_id.is_empty() ||
    use_id.length() > 256 ||
    @transfer.request_projection(request)[1] != "store" {
    return Err(InvalidRequest)
  }
  let (_, accepted) = match journal.accept(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  match journal.bind_destination_use(request, use_id) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  let mut record = accepted
  let mut progress = @transfer.store_upload_progress(record)
  if progress == @transfer.StoreUploadReconciliationRequired {
    return Err(ReconciliationRequired)
  }
  let newly_reserved = match
    journal.reserve_destination_holding(
      request, max_destination_bytes, max_destination_objects,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  // A concurrent terminal transition cannot turn this call into a new owner.
  // Release only the reservation acquired by this call; an older reservation
  // may protect live I/O or an unreclaimed allocation.
  record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  progress = @transfer.store_upload_progress(record)
  if progress == @transfer.StoreUploadReconciliationRequired {
    if newly_reserved {
      match journal.release_destination_holding(request) {
        Ok(_) => ()
        Err(issue) => return Err(Durable(issue))
      }
    }
    return Err(ReconciliationRequired)
  }
  if progress == @transfer.StoreUploadStart {
    let transition = match @transfer.prepare_start(record) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match commit_durable_transition(journal, transition) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    record = match require_durable_record(journal, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    progress = @transfer.store_upload_progress(record)
  }
  let chunk_cids = @transfer.request_chunk_cids(request)
  let chunk_lengths = @transfer.request_chunk_byte_lengths(request)
  if chunk_cids.length() != chunk_lengths.length() {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  let generations : Array[@filesystem.NativeFileGeneration] = []
  if progress != @transfer.StoreUploadCommitted {
    let admitted = match
      admit_store_use(client, origin + "/v1/transfer-store", request, use_id) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if admitted[0] != @transfer.request_cid(request) || admitted[1] != use_id {
      return Err(Protocol(@transfer.InvalidTransfer))
    }
    if progress == @transfer.StoreUploadCopying {
      let settled = match @transfer.prepare_source_settled(record, true, true) {
        Ok(value) => value
        Err(issue) => return Err(Protocol(issue))
      }
      match commit_durable_transition(journal, settled) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      record = match require_durable_record(journal, request) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      progress = @transfer.store_upload_progress(record)
    }
    if progress != @transfer.StoreUploadSealed {
      return Err(ReconciliationRequired)
    }
  }
  for index, expected_cid in chunk_cids {
    let generation = match
      prepare_destination_chunk(
        journal,
        destination_root,
        client,
        origin + "/v1/transfer-store",
        request,
        use_id,
        index,
        expected_cid,
        chunk_lengths[index],
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    generations.push(generation)
  }
  match destination_root.sync_directory() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  let material_generation = match
    destination_material_generation(request, generations) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if progress == @transfer.StoreUploadCommitted {
    let receipt = match journal.inspect_destination_receipt(request) {
      Ok(Some(value)) => value
      Ok(None) => return Err(ReconciliationRequired)
      Err(issue) => return Err(Durable(issue))
    }
    if @transfer.destination_receipt_projection(receipt)[4] !=
      material_generation {
      return Err(ReconciliationRequired)
    }
    return Ok(record)
  }
  let receipt = match
    @transfer.prepare_destination_receipt(request, material_generation) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let receipt = match journal.commit_destination_receipt(receipt, request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  let receipt_body = match @transfer.destination_receipt_json(receipt) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  let request_component = match
    transfer_path_component(@transfer.request_cid(request)) {
    Some(value) => value
    None => return Err(InvalidRequest)
  }
  let use_component = match transfer_path_component(use_id) {
    Some(value) => value
    None => return Err(InvalidRequest)
  }
  let completed = match
    store_use_exchange(
      client,
      @http.Post,
      origin +
      "/v1/transfer-store/downloads/" +
      request_component +
      "/" +
      use_component +
      "/complete",
      [
        { name: "content-type", value: "application/json", },
        { name: "content-length", value: receipt_body.length().to_string(), },
        {
          name: "actql-destination-receipt-cid",
          value: @transfer.destination_receipt_cid(receipt),
        },
      ],
      receipt_body,
      request,
      use_id,
      @transfer.StoreUseCompletionReply,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if completed[2] != "1" {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  let committed = match @transfer.prepare_destination_commit(record) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match commit_durable_transition(journal, committed) {
    Ok(_) => require_durable_record(journal, request)
    Err(issue) => Err(issue)
  }
}

///|
pub fn cancel_durable_store_transfer(
  journal : @journal.Journal,
  client : @http.Client,
  destination_root : @filesystem.Root,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferClientIssue] {
  if !origin.has_prefix("https://") ||
    origin.has_suffix("/") ||
    use_id.is_empty() ||
    use_id.length() > 256 ||
    @transfer.request_projection(request)[1] != "store" {
    return Err(InvalidRequest)
  }
  match journal.bind_destination_use(request, use_id) {
    Ok(_) => ()
    Err(issue) => return Err(Durable(issue))
  }
  let mut record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Durable(issue))
  }
  let initial = @transfer.record_projection(record)
  if initial[1] == 2 {
    return Err(InvalidRequest)
  }
  if initial[1] == 1 {
    match cancel_store_use(client, origin, request, use_id) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let chunk_count = @transfer.request_chunk_cids(request).length()
  let reclaiming : Array[@journal.NativeRemoteDestinationAllocation] = []
  for index = 0; index < chunk_count; index = index + 1 {
    let final_name = match destination_object_name(request, index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let staging_name = match destination_staging_name(request, use_id, index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let allocation = match
      journal.prepare_destination_allocation(
        request, use_id, index, staging_name, final_name,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Durable(issue))
    }
    match @journal.destination_allocation_phase(allocation) {
      @journal.DestinationAllocationIntent => {
        let staging = match destination_root.inspect_generation(staging_name) {
          Ok(value) => value
          Err(issue) => return Err(Destination(issue))
        }
        let final_generation = match
          destination_root.inspect_generation(final_name) {
          Ok(value) => value
          Err(issue) => return Err(Destination(issue))
        }
        if staging is Some(_) || final_generation is Some(_) {
          return Err(ReconciliationRequired)
        }
        match journal.release_destination_allocation_intent(allocation) {
          Ok(_) => ()
          Err(issue) => return Err(Durable(issue))
        }
      }
      @journal.DestinationAllocationReused(_) =>
        match journal.begin_destination_allocation_reclaim(allocation) {
          Ok(_) => ()
          Err(issue) => return Err(Durable(issue))
        }
      @journal.DestinationAllocationReleased => ()
      @journal.DestinationAllocationStagingOwned(_)
      | @journal.DestinationAllocationSealed(_)
      | @journal.DestinationAllocationReclaimingOwned(_)
      | @journal.DestinationAllocationReclaimingSealed(_) => {
        let active = match
          journal.begin_destination_allocation_reclaim(allocation) {
          Ok(value) => value
          Err(issue) => return Err(Durable(issue))
        }
        let (ownership, sealed_generation) = match
          @journal.destination_allocation_phase(active) {
          @journal.DestinationAllocationReclaimingOwned(value) => (value, None)
          @journal.DestinationAllocationReclaimingSealed(value) =>
            ({ device: value.device, inode: value.inode, }, Some(value))
          _ => return Err(Durable(@journal.StateCollision))
        }
        let staging = match destination_root.inspect_generation(staging_name) {
          Ok(value) => value
          Err(issue) => return Err(Destination(issue))
        }
        match staging {
          Some(value) if value.device == ownership.device &&
            value.inode == ownership.inode =>
            match destination_root.reclaim_generation(staging_name, value) {
              Ok(_) => ()
              Err(issue) => return Err(Destination(issue))
            }
          Some(_) => return Err(ReconciliationRequired)
          None => ()
        }
        let final_generation = match
          destination_root.inspect_generation(final_name) {
          Ok(value) => value
          Err(issue) => return Err(Destination(issue))
        }
        match final_generation {
          Some(value) if value.device == ownership.device &&
            value.inode == ownership.inode &&
            (sealed_generation is None || sealed_generation == Some(value)) =>
            match destination_root.reclaim_generation(final_name, value) {
              Ok(_) => ()
              Err(issue) => return Err(Destination(issue))
            }
          Some(_) if sealed_generation is Some(_) =>
            return Err(ReconciliationRequired)
          Some(_) | None => ()
        }
        reclaiming.push(active)
      }
    }
  }
  match destination_root.sync_directory() {
    Ok(_) => ()
    Err(issue) => return Err(Destination(issue))
  }
  for allocation in reclaiming {
    match journal.finish_destination_allocation_reclaim(allocation) {
      Ok(_) => ()
      Err(issue) => return Err(Durable(issue))
    }
  }
  let state = @transfer.record_projection(record)
  if state[1] != 3 && state[1] != 4 {
    let failure = match @transfer.prepare_failure(record, true, true) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match commit_durable_transition(journal, failure) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    record = match require_durable_record(journal, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  if @transfer.record_projection(record)[4] != 1 {
    let cleanup = match @transfer.prepare_cleanup(record, true, true, true) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    match commit_durable_transition(journal, cleanup) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    record = match require_durable_record(journal, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  match journal.release_destination_holding(request) {
    Ok(_) => Ok(record)
    Err(issue) => Err(Durable(issue))
  }
}
