///|
priv enum NativeFileContentProjection {
  DocumentContent(
    NativeRelationFileListingFields,
    String,
    (@admitted.ReferenceValue) -> String?,
    NativeRelationFileKeyedReadProfile?
  )
  ListedContent
}

///|
/// Original per-occurrence inputs, not another Run, Store or cleanup owner.
/// The installing Source supplies its nominal resolver and the Host's original
/// clocks. Source/Account authorization remains the installing Host's duty.
/// Its caller funds this fixed binding before entry, just as it funds the
/// original prepared physical provider. Request wire is built only after the
/// SAME capture has reserved its full content construction overlap.
struct NativeRelationFileContentInput {
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  keyed : @publication_host.ClientKeyedAcquisition
  request : @publication_host.ClientKeyedRequest
  original_request : @sourceviews.KeyedRowRequest
  store : @store.Store
  projection : NativeFileContentProjection
  binding_wire : String
  reference_limits : @admitted.ReferenceLimits
  max_content_bytes : Int
  now_ms : () -> Int64
  now_utc : () -> String
}

///|
pub fn prepare_native_relation_file_content_input(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed : @publication_host.ClientKeyedAcquisition,
  request : @publication_host.ClientKeyedRequest,
  store : @store.Store,
  fields : NativeRelationFileListingFields,
  content_utf8 : String,
  binding_wire : String,
  reference_limits : @admitted.ReferenceLimits,
  max_content_bytes : Int,
  now_ms : () -> Int64,
  now_utc : () -> String,
  resolve_identity : (@admitted.ReferenceValue) -> String?,
  read_profile? : NativeRelationFileKeyedReadProfile? = None,
) -> Result[NativeRelationFileContentInput, NativeRelationFileIssue] {
  if !file_capture_text(content_utf8, 64) {
    return Err(ForeignOriginal)
  }
  prepare_native_file_content_input_original(
    compiled,
    definition,
    keyed,
    request,
    store,
    binding_wire,
    reference_limits,
    max_content_bytes,
    now_ms,
    now_utc,
    DocumentContent(fields, content_utf8, resolve_identity, read_profile),
  )
}

///|
/// Use the physical bytes of the ordinary File selected by the original keyed
/// Request. The managed capture still has to resolve and reopen its listing.
pub fn prepare_native_listed_file_content_input(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed : @publication_host.ClientKeyedAcquisition,
  request : @publication_host.ClientKeyedRequest,
  store : @store.Store,
  binding_wire : String,
  reference_limits : @admitted.ReferenceLimits,
  max_content_bytes : Int,
  now_ms : () -> Int64,
  now_utc : () -> String,
) -> Result[NativeRelationFileContentInput, NativeRelationFileIssue] {
  prepare_native_file_content_input_original(
    compiled,
    definition,
    keyed,
    request,
    store,
    binding_wire,
    reference_limits,
    max_content_bytes,
    now_ms,
    now_utc,
    ListedContent,
  )
}

///|
fn prepare_native_file_content_input_original(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed : @publication_host.ClientKeyedAcquisition,
  request : @publication_host.ClientKeyedRequest,
  store : @store.Store,
  binding_wire : String,
  reference_limits : @admitted.ReferenceLimits,
  max_content_bytes : Int,
  now_ms : () -> Int64,
  now_utc : () -> String,
  projection : NativeFileContentProjection,
) -> Result[NativeRelationFileContentInput, NativeRelationFileIssue] {
  if max_content_bytes < 0 ||
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Err(_) {
    return Err(ForeignOriginal)
  }
  guard @publication_host.client_keyed_request_value(request, keyed)
    is Some(original_request) else {
    return Err(ForeignOriginal)
  }
  Ok({
    compiled,
    definition,
    keyed,
    request,
    original_request,
    store,
    projection,
    binding_wire,
    reference_limits,
    max_content_bytes,
    now_ms,
    now_utc,
  })
}

///|
priv enum NativeFileContentPhase {
  PrepareRawResponse
  PrepareRawStore
  PersistRaw
  VerifyRaw
  RetireRawIO
  ProjectContent
  PrepareContentStore
  PersistContent
  VerifyContent
  RetireContentIO
  IssueContent
  CompleteContentPage
}

///|
// A field of the SAME NativeRelationFileCapture. Every acquired Store child is
// retained here before its first I/O. Escaped issuer closures retain only the
// capture's closed shell after all these optional aliases have been severed.
priv struct NativeRelationFileContent {
  mut input : NativeRelationFileContentInput?
  mut bytes : Bytes?
  mut raw_snapshot : Bytes?
  mut raw_snapshot_cid : String?
  mut raw_retention : @publication.PublicationContract?
  mut raw_response : @publication_host.ClientKeyedNativeRawResponse?
  mut raw_custody : @store.CapturedContentCustody?
  mut captured_page : @publication_host.ClientKeyedNativeCapturedPage?
  mut candidate : @publication_host.ClientCapturedContent?
  mut custody : @store.CapturedContentCustody?
  mut value : @admitted.CheckedValue?
  mut issuer : @admitted.ReferenceIssuer?
  mut phase : NativeFileContentPhase
  mut last_ms : Int64
  mut issuing : Bool
  mut io_complete : Bool
}

///|
fn native_relation_file_content(
  input : NativeRelationFileContentInput,
) -> NativeRelationFileContent {
  {
    input: Some(input),
    bytes: None,
    raw_snapshot: None,
    raw_snapshot_cid: None,
    raw_retention: None,
    raw_response: None,
    raw_custody: None,
    captured_page: None,
    candidate: None,
    custody: None,
    value: None,
    issuer: None,
    phase: ProjectContent,
    last_ms: -1L,
    issuing: false,
    io_complete: false,
  }
}

///|
priv enum NativeFileStorageCapacity {
  ConstructRaw(@publication.PublicationContract)
  ConstructContent(@publication.CapturedContentReference)
  RetainStorage(@store.CapturedContentCustody)
}

///|
priv enum NativeFileContentWorkspace {
  NoContentWorkspace
  ProjectContentWorkspace
  RetainProjectedContentBytes(Int)
  BuildContentPageWorkspace
}

///|
let no_file_content_workspace : @execution.PreparationRepresentationUnits = {
  record_headers: 0L,
  reference_slots: 0L,
  scalar_words: 0L,
  owned_utf16_units: 0L,
  owned_wire_bytes: 0L,
}

///|
fn file_storage_capacity_inventory(
  store : @store.Store,
  chunk_bytes : Int,
  phase : NativeFileStorageCapacity?,
) -> @execution.PreparationRepresentationUnits? {
  match phase {
    None => Some(no_file_content_workspace)
    Some(ConstructRaw(original)) =>
      store.lookup_raw_custody_construction_inventory(chunk_bytes, original)
    Some(ConstructContent(original)) =>
      store.captured_content_custody_construction_inventory(
        chunk_bytes,
        candidate=Some(original),
      )
    Some(RetainStorage(original)) => original.retained_inventory()
  }
}

///|
fn native_relation_file_content_capacity(
  input : NativeRelationFileContentInput,
  limits : NativeRelationFileLimits,
  provider? : NativeRelationFilePreparedProvider? = None,
  response_bytes? : Int? = None,
  storage? : NativeFileStorageCapacity? = None,
  raw_storage? : NativeFileStorageCapacity? = None,
  workspace? : NativeFileContentWorkspace = NoContentWorkspace,
) -> (Int64, Int64)? {
  let profile_extra = match (input.projection, provider) {
    (DocumentContent(fields, _, _, profile), Some(provider)) if file_listing_fields_valid(
        provider, fields,
      ) => if profile is Some(_) { 1L } else { 0L }
    (ListedContent, None) => 0L
    _ => return None
  }
  guard file_storage_capacity_inventory(
      input.store,
      limits.chunk_bytes,
      storage,
    )
    is Some(storage) &&
    file_storage_capacity_inventory(
      input.store,
      limits.chunk_bytes,
      raw_storage,
    )
    is Some(raw_storage) &&
    @publication_host.client_captured_content_workspace_capacity(
      input.reference_limits.max_bytes,
    )
    is Some((reference_retained, reference_execution)) else {
    return None
  }
  let phase : @execution.PreparationRepresentationUnits = match workspace {
    NoContentWorkspace => no_file_content_workspace
    ProjectContentWorkspace =>
      if provider is Some(provider) {
        match
          file_content_projection_workspace(
            provider,
            response_bytes
            .map(bytes => Int::min(input.max_content_bytes, Int::max(1, bytes)))
            .unwrap_or(input.max_content_bytes),
            response_bytes,
          ) {
          Some(inventory) => inventory
          None => return None
        }
      } else {
        // Ordinary Content aliases the original already-funded raw Bytes.
        no_file_content_workspace
      }
    RetainProjectedContentBytes(_) if input.projection is ListedContent =>
      no_file_content_workspace
    RetainProjectedContentBytes(bytes) =>
      // The same projected Bytes leave the constructor and stay with the
      // Source through Content Store persist and verification.
      {
        ..no_file_content_workspace,
        record_headers: 1L,
        owned_wire_bytes: bytes.to_int64(),
      }
    BuildContentPageWorkspace => {
      guard @encode.text_writer_construction_inventory(
          limits.page.max_bytes,
          limits.page.max_nodes,
          limits.page.max_depth,
        )
        is Some(writer) else {
        return None
      }
      {
        record_headers: writer.record_headers,
        reference_slots: writer.reference_slots,
        scalar_words: writer.scalar_words,
        owned_utf16_units: writer.owned_utf16_units,
        owned_wire_bytes: limits.page.max_bytes.to_int64(),
      }
    }
  }
  guard @execution.compose_preparation_representation([
      phase,
      storage,
      raw_storage,
      {
        // Content holder H1/R8/W4 + eight Some slots H8/R8/W8; issuer identity,
        // two callbacks and domain delegation H7/R10/W3; page writer and
        // output UTF8 Bytes and retained raw digest H2; four-view access and Store/
        // candidate/issuer/clock Result/refusal frontiers H24/R30/W24.
        // SHA block/state/digest/hex live beside projected bytes: H9/R5/W93,
        // B96/T263, with no copied Source text. Core candidate/reference
        // wire/tree construction uses its existing separate workspace below.
        // The installed profile body is borrowed, not copied. Retain its input
        // reference and actual Some carrier on this same Content reservation.
        // Raw retention/response/custody: three field refs, three Some
        // carriers H3/R3/W3, and bind/advance Result/clock frames H4/R5/W4.
        // Captured-page field+Some adds1H2R1W. Its fixed pre-entry
        // call frame6R6W and two Result carriers add3H8R8W. Phase quote
        // inputs add two optional storage variants and their backing
        // references, one workspace variant, and resize/quote frames
        // and results H9/R16/W14.
        // Dynamic identity/protocol bodies are backed by the original lookup.
        record_headers: 12L + 1L + 8L + 7L + 2L + 24L + 9L + 9L + profile_extra,
        reference_slots: 22L +
        8L +
        8L +
        10L +
        30L +
        5L +
        1L +
        16L +
        profile_extra,
        scalar_words: 17L + 4L + 8L + 3L + 24L + 93L + 14L + profile_extra,
        // The original raw Bytes are already included in the provider's
        // transport/document overlap. Retaining their alias makes no copy;
        // the one raw digest is additional to the later Content digest.
        owned_utf16_units: 263L + 71L,
        owned_wire_bytes: 96L,
      },
    ])
    is Some(inventory) &&
    @execution.preparation_representation_cost(inventory) is Some(bytes) &&
    @execution.checked_preparation_add_product(bytes, reference_retained, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(bytes, reference_execution, 1L)
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
fn NativeRelationFileCapture::content_clock(
  self : Self,
  input : NativeRelationFileContentInput,
) -> Result[Int64, NativeRelationFileIssue] {
  let now = (input.now_ms)()
  // This external clock may reenter an ancestor's retirement. Observe the
  // actual parent AFTER that boundary, before another physical operation.
  guard self.current() &&
    self.retained_keyed_original() &&
    self.content is Some(content) &&
    content.input is Some(original) &&
    physical_equal(original, input) &&
    now >= 0L &&
    now >= content.last_ms else {
    return Err(Unavailable)
  }
  content.last_ms = now
  Ok(now)
}

///|
fn NativeRelationFileCapture::content_available(
  self : Self,
  wire : String,
) -> Bool {
  guard self.same() && self.content is Some(content) && !content.issuing else {
    return false
  }
  let prior = self.advancing
  self.advancing = true
  content.issuing = true
  defer {
    content.issuing = false
    self.advancing = prior
  }
  guard content.input is Some(input) &&
    content.candidate is Some(candidate) &&
    content.custody is Some(custody) &&
    @publication_host.client_captured_content_wire(candidate) == wire &&
    custody.matches_confirmed(
      @publication_host.client_captured_content_candidate(candidate),
    ) else {
    return false
  }
  let at = (input.now_utc)()
  self.current() &&
  self.retained_keyed_original() &&
  self.content is Some(original) &&
  physical_equal(original, content) &&
  content.input is Some(retained) &&
  physical_equal(retained, input) &&
  @publication.run_publication_start_current(
    @publication_host.client_compiled_run_admission(input.compiled),
    input.definition,
    at,
  )
}

///|
fn NativeRelationFileCapture::content_issuer(
  self : Self,
) -> @admitted.ReferenceIssuer {
  @admitted.bind_reference_issuer(
    (contract, wire) => {
      self.same() &&
      self.failure is None &&
      !(self.phase is Closing) &&
      !(self.phase is Closed) &&
      contract.shape is @contract.ContentRef(..) &&
      self.content is Some(content) &&
      (content.phase is IssueContent || content.phase is CompleteContentPage) &&
      content.candidate is Some(candidate) &&
      @publication_host.client_captured_content_wire(candidate) == wire
    },
    wire => self.content_available(wire),
  )
}

///|
fn NativeRelationFileCapture::advance_content(
  self : Self,
  content : NativeRelationFileContent,
) -> Result[Unit, NativeRelationFileIssue] {
  guard self.retained_keyed_original() &&
    content.input is Some(input) &&
    self.acquisition
    is Some(ManagedFileKeyedAcquisition(acquisition, read, provider, _)) &&
    @local.installed_keyed_source_read_request_matches(
      read,
      acquisition,
      input.keyed,
      input.request,
      input.compiled,
      input.definition,
    ) else {
    return Err(ForeignOriginal)
  }
  guard keyed_file_request_keys(input.original_request)
    is Some((resource, reference, version)) &&
    @admitted.reference_available(reference) &&
    self.retained_keyed_original() else {
    return Err(ForeignOriginal)
  }
  let received = match (input.projection, provider) {
    (DocumentContent(_, _, _, _), KeyedDocument(_)) =>
      match self.document {
        Some(document) => KeyedDocumentBody(document)
        None => return Err(ForeignOriginal)
      }
    (ListedContent, KeyedListed(_)) => {
      guard self.listed_file is Some(loan) &&
        content.raw_snapshot is Some(bytes) else {
        return Err(ForeignOriginal)
      }
      if loan.check_current() is Err(issue) {
        return Err(issue)
      }
      KeyedListedBody(loan, bytes)
    }
    _ => return Err(ForeignOriginal)
  }
  if !self.retained_keyed_original() ||
    !self.received_keyed_file_matches(received) {
    return Err(ForeignOriginal)
  }
  match content.phase {
    PrepareRawResponse
    | PrepareRawStore
    | PersistRaw
    | VerifyRaw
    | RetireRawIO => return Err(Unavailable)
    ProjectContent => {
      // Raw Store I/O has retired. The same provider quote already funds
      // the target projection. Add the Content-specific workspace before
      // the original resolver callback or any construction.
      match
        self.resize_keyed_content_capacity(
          input,
          self.offset,
          raw_storage=content.raw_custody.map(custody => RetainStorage(custody)),
          workspace=ProjectContentWorkspace,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let (media_type, bytes, cid) = match
        (received, input.projection, provider) {
        (
          KeyedDocumentBody(document),
          DocumentContent(fields, content_utf8, resolve, _),
          KeyedDocument(provider),
        ) => {
          let identity = resolve(reference)
          guard self.retained_keyed_original() && identity is Some(identity) else {
            return Err(ForeignOriginal)
          }
          match
            project_native_relation_file_content_bytes(
              provider,
              document,
              fields,
              content_utf8,
              identity,
              version,
              input.max_content_bytes,
            ) {
            Ok((media, bytes)) => (media, bytes, "sha256:" + @sha.hex(bytes))
            Err(issue) => return Err(issue)
          }
        }
        (KeyedListedBody(loan, bytes), ListedContent, KeyedListed(_)) => {
          guard loan.file is Some(file) &&
            file.size == bytes.length().to_int64() &&
            content.raw_snapshot_cid is Some(cid) else {
            return Err(ForeignOriginal)
          }
          (file.media_type, bytes, cid)
        }
        _ => return Err(ForeignOriginal)
      }
      content.bytes = Some(bytes)
      let candidate = match
        @publication_host.prepare_client_run_captured_content(
          input.compiled,
          input.definition,
          input.keyed,
          input.request,
          input.binding_wire,
          media_type,
          cid,
          bytes.length(),
          input.reference_limits,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Content(issue))
      }
      content.candidate = Some(candidate)
      content.phase = PrepareContentStore
    }
    PrepareContentStore => {
      guard content.bytes is Some(bytes) else { return Err(Unavailable) }
      let candidate = content.candidate.unwrap()
      let original = @publication_host.client_captured_content_candidate(
        candidate,
      )
      let raw_storage = content.raw_custody.map(custody => {
        RetainStorage(custody)
      })
      let workspace = RetainProjectedContentBytes(bytes.length())
      // The preceding advance has returned, including target, text and hash
      // constructors. Keep the actual returned bytes while reserving Store I/O.
      match
        self.resize_keyed_content_capacity(
          input,
          self.offset,
          raw_storage~,
          workspace~,
          return_workspace=true,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      match
        self.resize_keyed_content_capacity(
          input,
          self.offset,
          storage=Some(ConstructContent(original)),
          raw_storage~,
          workspace~,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let holding = match
        @publication_host.client_captured_content_holding_cid(candidate) {
        Some(value) => value
        None => return Err(ForeignOriginal)
      }
      let child = match
        input.store.prepare_captured_content_custody(original, holding) {
        Ok(value) => value
        Err(issue) => return Err(Store(issue))
      }
      content.custody = Some(child)
      content.phase = PersistContent
    }
    PersistContent => {
      match content.custody.unwrap().persist(content.bytes.unwrap()) {
        Err(issue) => return Err(Store(issue))
        Ok(_) => ()
      }
      if !self.retained_keyed_original() {
        return Err(Unavailable)
      }
      content.phase = VerifyContent
    }
    VerifyContent => {
      match content.custody.unwrap().confirm(self.limits.chunk_bytes) {
        Err(issue) => return Err(Store(issue))
        Ok(_) => ()
      }
      if !self.retained_keyed_original() {
        return Err(Unavailable)
      }
      content.phase = RetireContentIO
    }
    RetireContentIO => {
      let custody = content.custody.unwrap()
      match custody.retry_cleanup() {
        Err(issue) => return Err(Store(issue))
        Ok(false) => return Err(Unavailable)
        Ok(true) => ()
      }
      if !self.retained_keyed_original() {
        return Err(Unavailable)
      }
      content.bytes = None
      match
        self.resize_keyed_content_capacity(
          input,
          self.offset,
          storage=Some(RetainStorage(custody)),
          raw_storage=content.raw_custody.map(custody => RetainStorage(custody)),
          return_workspace=true,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      content.phase = IssueContent
    }
    IssueContent => {
      let value = match
        @publication_host.issue_client_captured_content(
          content.candidate.unwrap(),
          content.issuer.unwrap(),
          input.reference_limits,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Content(issue))
      }
      if !self.retained_keyed_original() {
        return Err(Unavailable)
      }
      content.value = Some(value)
      content.phase = CompleteContentPage
    }
    CompleteContentPage => {
      match
        self.resize_keyed_content_capacity(
          input,
          self.offset,
          storage=Some(RetainStorage(content.custody.unwrap())),
          raw_storage=content.raw_custody.map(custody => RetainStorage(custody)),
          workspace=BuildContentPageWorkspace,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let body = try {
        let writer = @encode.writer(
          self.limits.page.max_bytes,
          self.limits.page.max_nodes,
          self.limits.page.max_depth,
        )
        @encode.begin_array(writer)
        @encode.begin_object(writer)
        @encode.key(writer, "resource")
        @admitted.emit_checked_wire_value(resource, writer)
        @encode.key(writer, "version")
        @encode.string_value(writer, version)
        if received is KeyedListedBody(loan, _) {
          let file = loan.file.unwrap()
          @encode.key(writer, "path")
          @encode.string_value(writer, file.name)
          @encode.key(writer, "media_type")
          @encode.string_value(writer, file.media_type)
        }
        @encode.key(writer, "content")
        @admitted.emit_checked_wire_value(content.value.unwrap(), writer)
        @encode.end_object(writer)
        @encode.end_array(writer)
        @utf8.encode(@encode.finish(writer))
      } catch {
        _ => return Err(FileLimit)
      }
      if received is KeyedListedBody(loan, _) {
        if loan.check_current() is Err(issue) {
          return Err(issue)
        }
      }
      match self.complete_keyed_content_page_original(received, body) {
        Ok(_) => ()
        Err(failure) => return Err(failure.issue())
      }
    }
  }
  Ok(())
}

///|
// Completed Content keeps its original candidate/issuer/value and Store child.
// After issuance and page construction have returned, use the matched
// reference's actual wire size with the existing Common envelope/control
// allowance. Currentness still checks the same candidate and Store custody.
fn native_relation_file_content_retained_capacity(
  content : NativeRelationFileContent,
) -> (Int64, Int64)? {
  let raw_storage : @execution.PreparationRepresentationUnits? = match
    (content.raw_response, content.raw_custody) {
    (None, None) =>
      Some({
        record_headers: 0L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
    (Some(original), Some(custody)) =>
      if custody.matches_lookup_raw_confirmed(original.metadata) {
        custody.retained_inventory()
      } else {
        None
      }
    _ => None
  }
  guard raw_storage is Some(raw_storage) &&
    content.phase is CompleteContentPage &&
    content.io_complete &&
    !content.issuing &&
    content.bytes is None &&
    content.raw_snapshot is Some(raw) &&
    content.raw_snapshot_cid is Some(_) &&
    content.input is Some(input) &&
    content.candidate is Some(candidate) &&
    content.value is Some(value) &&
    value.value is @admitted.Reference(reference) &&
    content.issuer is Some(_) &&
    content.custody is Some(custody) &&
    custody.matches_confirmed(
      @publication_host.client_captured_content_candidate(candidate),
    ) &&
    custody.retained_inventory() is Some(storage) &&
    @publication_host.client_captured_content_wire(candidate) ==
    @admitted.reference_wire(reference) &&
    @scalar.admit_utf8_length(
      @admitted.reference_wire(reference),
      input.reference_limits.max_bytes,
    )
    is Ok(reference_bytes) &&
    @publication_host.client_captured_content_workspace_capacity(
      reference_bytes,
    )
    is Some((reference_retained, reference_execution)) &&
    @execution.compose_preparation_representation([
      storage,
      raw_storage,
      {
        // Same holder H1/R8/W4, eight optional slots H8/R8/W8 and original
        // issuer identity/callbacks/domain delegation H7/R10/W3. Input DATA
        // remains borrowed. Actual raw Bytes and its one digest stay live
        // after derived-page/parser retirement: two headers, exact bytes,
        // and the 71 UTF16 units. No codec ceiling or borrowed spare room.
        record_headers: 3L + 1L + 8L + 7L + 2L,
        reference_slots: 6L + 8L + 8L + 10L,
        scalar_words: 3L + 4L + 8L + 3L,
        owned_utf16_units: 71L,
        owned_wire_bytes: raw.length().to_int64(),
      },
    ])
    is Some(inventory) &&
    @execution.preparation_representation_cost(inventory) is Some(bytes) &&
    @execution.checked_preparation_add_product(bytes, reference_retained, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(bytes, reference_execution, 1L)
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
// Called only in a later advance frame, after raw/page constructors returned.
// The same completed RowRun/Store/ContentRef remain live. Drop finished local
// aliases BEFORE contracting this original reservation; callbacks may retire
// the parent, so success never bypasses the original post-current fence.
fn NativeRelationFileCapture::retire_keyed_content_construction(
  self : Self,
  content : NativeRelationFileContent,
) -> Result[Unit, NativeRelationFileIssue] {
  guard self.retained_keyed_original() &&
    self.phase is Parsed &&
    self.transport_retired &&
    self.transient_retired &&
    self.root is None &&
    self.rejected_root is None &&
    self.reader is None &&
    self.rejected_reader is None &&
    self.observation is None &&
    self.document is None &&
    self.target is None &&
    self.content is Some(original) &&
    physical_equal(original, content) &&
    self.ledger is Some(ledger) &&
    self.metadata is Some(metadata) &&
    file_capture_keyed_retained_capacity(content) is Some((retained, execution)) else {
    return Err(Unavailable)
  }
  if self.listed_file is Some(loan) {
    loan.return_after_cleanup()
    self.listed_file = None
  }
  self.buffer = None
  self.bytes = None
  self.charge = None
  self.response_provider = None
  self.declaration = None
  self.selection = None
  match
    @resources.shrink_capacity_reservation(
      ledger, metadata, retained, execution,
    ) {
    Err(issue) => return Err(Resource(issue))
    Ok(_) => ()
  }
  guard self.retained_keyed_original() &&
    self.phase is Parsed &&
    self.content is Some(original) &&
    physical_equal(original, content) &&
    self.ledger is Some(original_ledger) &&
    physical_equal(original_ledger, ledger) &&
    self.metadata is Some(original_metadata) &&
    physical_equal(original_metadata, metadata) else {
    return Err(Unavailable)
  }
  Ok(())
}
