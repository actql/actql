///|
pub(all) enum NativeClientModelRawIssue {
  ForeignOriginal
  Original(NativeLocalAdoptionIssue)
  Capture(@model.ModelRawCaptureSaveIssue)
  Store(@publication_store.NativePublicationStoreIssue)
}

///|
#derive(Eq)
priv enum NativeModelRawCapturePhase {
  Prepared
  Checking
  StoreAttempted
  StoreCapacityRefused
  ReturningCapacityRefusal
  StoreConfirmed
  ReceiptReady
  DecodeAttempted
}

///|
// A single Call's captured Store child. A failure leaves this same object in
// the Native Model caller's possession. Recovery must keep its original
// encrypted holding even if current authority is lost after the write.
struct NativeClientModelRawCapture {
  capture : NativeLocalJournalCapture
  request : @host.ClientRequestIdentity
  definition : @publication.PublicationContract
  binding : String
  view : @model.ModelRawCaptureSave
  scratch : NativeModelReadScratch
  bytes : Bytes
  mut child : @publication_store.ModelEvidenceCustody?
  mut phase : NativeModelRawCapturePhase
}

///|
// External Model steps can span other actors' durable changes. Compare the
// actual row with the authenticated operation's already decoded Run; do not
// adopt a later revision or reparse an unchanged body to keep driving it.
fn NativeClientRunJournal::recheck_model_run_cut(
  self : Self,
  request : @host.ClientRequestIdentity,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !self.operation_active {
    // Without the operation cache, the immediately preceding retained read
    // already observed the actual Run.
    return Ok(())
  }
  let key = @host.client_request_scope_cid(request)
  guard self.operation_row(key) is Some(original) else {
    return Err(CustodyLost)
  }
  match
    read_client_journal_value(self.database, "client_runs", key, Some(reads)) {
    Ok(current) if current.revision == original.revision &&
      current.body == original.body => Ok(())
    Ok(_) | Err(@sqlite.NotFound) => Err(ForeignRun)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn native_model_raw_run_current(
  host : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match host.journal.retained_for_run_observation(request, reads) {
    Ok(Some(run)) if run.dispatch_reserved &&
      run.physical_start_claimed &&
      !run.cancellation_requested() &&
      run.publication_binding == Some(binding) &&
      @publication.publication_contract_identity(run.definition) ==
      @publication.publication_contract_identity(definition) =>
      host.journal
      .recheck_model_run_cut(request, reads)
      .map_err(issue => Journal(issue))
    Ok(_) => Err(Journal(ForeignRun))
    Err(issue) => Err(Journal(issue))
  }
}

///|
/// Prepare the original Store child on the consuming Read. The checked Call,
/// durable Run and physical Store all have to agree. Key material comes from
/// the existing adopted epoch and Store binding. The caller must retain this
/// result before attempting persistence.
fn NativeLocalJournalCapture::prepare_model_raw_capture_in_original_read(
  self : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  namespace_id : String,
  store : @publication_store.Store,
  view : @model.ModelRawCaptureSave,
  bytes : Bytes,
  call : @model.ModelPhysicalCall,
  scratch : NativeModelReadScratch,
  retain : (NativeClientModelRawCapture) -> Unit,
) -> Result[NativeClientModelRawCapture, NativeClientModelRawIssue] {
  guard scratch.call is Some(bound) &&
    physical_equal(bound, call) &&
    view.belongs_to_call(call) &&
    @model.model_raw_capture_save_matches_run(view, compiled, definition) else {
    return Err(ForeignOriginal)
  }
  match self.check_original_read_lifetime() {
    Ok(_) => ()
    Err(issue) => return Err(Original(issue))
  }
  match @model.model_raw_capture_save_current(view) {
    Ok(_) => ()
    Err(issue) => return Err(Capture(issue))
  }
  let (key_bytes, key_nodes, key_depth) = native_private_evidence_read_codec_limits
  match
    self.prepare_model_entry_construction(
      Some(key_bytes),
      nodes=key_nodes,
      depth=key_depth,
      additional=Some((32, 1, 1)),
      additional_controls=Some({
        // The receiver, retain closure (code plus two captures) and the two
        // optional aliases stay live through the original Store return.
        record_headers: 4L,
        reference_slots: 15L,
        scalar_words: 1L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Original(issue))
  }
  let (authority, device, inode) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  let original = @model.model_raw_capture_save_binding(view)
  if !@publication.model_raw_response_matches_store(original, authority) {
    return Err(ForeignOriginal)
  }
  let binding = match
    installed_publication_binding(namespace_id, authority, device, inode) {
    Ok(value) => value
    Err(issue) => return Err(Original(Journal(issue)))
  }
  let key = match
    self.with_current_adoption_material_in_original_read((host, _, operations) => {
      match
        native_model_raw_run_current(
          host,
          request,
          definition,
          binding,
          operations.reads,
        ) {
        Ok(_) => native_content_evidence_key(host, operations.reads)
        Err(issue) => Err(issue)
      }
    }) {
    Ok(value) => value
    Err(issue) => return Err(Original(issue))
  }
  match
    self.prepare_private_store_layouts_construction(1, _ => {
      store.model_raw_evidence_custody_construction(original)
    }) {
    Ok(_) => ()
    Err(NativeClientMockModelIssue::Original(issue)) =>
      return Err(Original(issue))
    Err(_) => return Err(Original(ConfigurationLimit))
  }
  match @model.model_raw_capture_save_current(view) {
    Ok(_) => ()
    Err(issue) => return Err(Capture(issue))
  }
  let raw : NativeClientModelRawCapture = {
    capture: self,
    request,
    definition,
    binding,
    view,
    scratch,
    bytes,
    child: None,
    phase: Prepared,
  }
  store
  .prepare_model_raw_evidence_custody(original, bytes, self.crypto, key, retain=child => {
    raw.child = Some(child)
    retain(raw)
  })
  .map_err(issue => NativeClientModelRawIssue::Store(issue))
  .map(_ => raw)
}

///|
fn NativeClientModelRawCapture::require_current_in_original_read(
  self : NativeClientModelRawCapture,
) -> Result[Unit, NativeClientModelRawIssue] {
  match
    self.capture.with_current_adoption_material_in_original_read((
      host,
      _,
      operations,
    ) => {
      native_model_raw_run_current(
        host,
        self.request,
        self.definition,
        self.binding,
        operations.reads,
      )
    }) {
    Ok(_) =>
      @model.model_raw_capture_save_current(self.view).map_err(issue => {
        Capture(issue)
      })
    Err(issue) => Err(Original(issue))
  }
}

///|
/// Only one normal save attempt is admitted. Record authenticated readback
/// before rechecking current authority, so a late refusal cannot erase the
/// known durable holding or create permission to send again.
fn NativeClientModelRawCapture::persist_in_original_read(
  self : NativeClientModelRawCapture,
) -> Result[Unit, NativeClientModelRawIssue] {
  guard self.phase is Prepared && self.child is Some(child) else {
    return Err(ForeignOriginal)
  }
  // Current checks may invoke trusted installed callbacks. Refuse reentry
  // before the first such callback, while distinguishing a pre-Store refusal.
  self.phase = Checking
  match self.require_current_in_original_read() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.phase = StoreAttempted
  let receipt = @model.model_raw_capture_save_binding(self.view)
  let (_, eof, _) = @publication.model_raw_response_transport_facts(receipt)
  match
    child.persist(capacity_refused=() => {
      if eof {
        self.phase = StoreCapacityRefused
      }
    }) {
    Ok(_) => ()
    Err(issue) => return Err(Store(issue))
  }
  let confirmed = match child.confirm() {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  guard physical_equal(
    confirmed,
    @publication.model_raw_response_value(
      @model.model_raw_capture_save_binding(self.view),
    ),
  ) else {
    return Err(ForeignOriginal)
  }
  self.phase = StoreConfirmed
  self.require_current_in_original_read().map(_ => self.phase = ReceiptReady)
}

///|
fn NativeClientMockModelWork::return_refused_model_raw(
  self : Self,
  active : @infer.Execution,
) -> Bool {
  guard self.provider_role is PortableHttp(http) &&
    self.entry_attempt is Some((slot, _)) &&
    http.cooperative_calls.get(slot) is Some(Some(call)) &&
    call.raw is Some(raw) &&
    raw.phase is ReturningCapacityRefusal else {
    return true
  }
  guard call.io is Stopped &&
    call.call is Some(original) &&
    raw.view.belongs_to_call(original) else {
    return false
  }
  @infer.cancel(active) |> ignore
  if !@model.retire_refused_model_raw_capture(raw.view) {
    return false
  }
  call.raw = None
  true
}

///|
/// Call in the original Model frame after Store confirmation. The Core
/// issuer still rechecks its exact live Call and capture authority.
fn NativeClientModelRawCapture::acknowledge_saved(
  self : NativeClientModelRawCapture,
) -> Result[@model.ModelSavedRawReceipt, NativeClientModelRawIssue] {
  if self.phase != DecodeAttempted {
    return Err(ForeignOriginal)
  }
  match @model.acknowledge_saved_model_raw_capture(self.view) {
    Err(issue) => Err(Capture(issue))
    Ok(receipt) => {
      let descriptor = @publication.model_raw_response_value(
        @model.model_raw_capture_save_binding(self.view),
      )
      let wire = @publication.run_evidence_value_json(descriptor)
      native_model_confirmation_observation(1, wire, wire.length())
      Ok(receipt)
    }
  }
}

///|
/// Decode only this Store child's confirmed original body. The transport
/// determines stop and measured transfer independently of Store readback.
fn NativeClientModelRawCapture::prepare_saved_model_decode(
  self : Self,
  units : Int64,
) -> Result[@model.ModelSavedRawReceipt, NativeClientModelHttpIssue] {
  guard self.phase is ReceiptReady else { return Err(ForeignOriginal) }
  // The pinned decoder fills one UInt16 array then presents its backing as a
  // String. Admit the poll and Raw views that coexist with the Store receipt.
  guard @resources.managed_text_reference_placement(units) is Some(text) &&
    @execution.preparation_representation_cost({
      record_headers: 9L,
      reference_slots: 21L,
      scalar_words: 8L,
      owned_utf16_units: units + 1L,
      owned_wire_bytes: 0L,
    })
    is Some(decoded) else {
    return Err(Original(ConfigurationLimit))
  }
  self.phase = DecodeAttempted
  if self.scratch.grow(
      self.capture,
      decoded,
      Int64::max(text, @resources.managed_byte_buffer_placement(40L)),
    )
    is Err(issue) {
    return Err(issue)
  }
  self.acknowledge_saved().map_err(issue => RawStore(issue))
}

///|
fn NativeClientModelRawCapture::decode_saved_chat(
  self : Self,
  uploaded : Int64,
  downloaded : Int64,
  transport_current : () -> Bool,
) -> Result[@model.ModelPhysicalCallPoll, NativeClientModelHttpIssue] {
  let receipt = match
    self.prepare_saved_model_decode(self.bytes.length().to_int64()) {
    Ok(receipt) => receipt
    Err(issue) => return Err(issue)
  }
  if !transport_current() {
    return Err(ForeignOriginal)
  }
  if self.capture.check_original_read_lifetime() is Err(issue) {
    return Err(Original(issue))
  }
  @model.model_saved_http_chat_outcome(
    receipt,
    self.bytes,
    uploaded,
    downloaded,
  ).map_err(issue => Raw(issue))
}

///|
fn NativeClientMockModelWork::persist_cooperative_model_http_receipt_in_original_read(
  self : Self,
  physical : @model.ModelOriginalHttpDispatch,
  receipt : @connector_io.Receipt,
  transport_eof : Bool,
  scratch : NativeModelReadScratch,
  retain : (NativeClientModelRawCapture) -> Unit,
) -> Result[NativeClientModelRawCapture, NativeClientMockModelIssue] {
  guard self.provider_role is PortableHttp(http) &&
    self.observation_time is Some(at) else {
    return Err(ForeignOriginal)
  }
  let bytes = receipt.response.body
  physical
  .observe_raw_receipt(receipt, at, @sha.digest, transport_eof~)
  .map_err(issue => Transport(Raw(issue)))
  .bind(pair => {
    let (call, view) = pair
    self.capture
    .prepare_model_raw_capture_in_original_read(
      self.request,
      self.compiled,
      self.definition,
      self.namespace_id,
      http.store,
      view,
      bytes,
      call,
      scratch,
      retain,
    )
    .map_err(issue => Transport(RawStore(issue)))
  })
  .bind(raw => {
    raw
    .persist_in_original_read()
    .map_err(issue => Transport(RawStore(issue)))
    .map(_ => raw)
  })
}

///|
fn NativeClientMockModelWork::decode_cooperative_model_http_receipt_in_original_read(
  self : Self,
  raw : NativeClientModelRawCapture,
) -> Result[@model.ModelPhysicalCallPoll, NativeClientMockModelIssue] {
  raw
  .decode_saved_chat(-1L, raw.bytes.length().to_int64(), () => {
    !self.closing && !self.closed
  })
  .map_err(issue => Transport(issue))
}
