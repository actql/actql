///|
// Callback-free post-current/charge fence. Entry observes the actual parent;
// local handoffs retain that observation instead of rechecking it in helpers.
fn NativeRelationFileCapture::retained_keyed_original(self : Self) -> Bool {
  self.normal_original() &&
  self.failure is None &&
  !(self.phase is Closing) &&
  !(self.phase is Closed) &&
  self.acquisition is Some(ManagedFileKeyedAcquisition(acquisition, read, _, _)) &&
  @local.installed_keyed_source_read_acquisition_matches(read, acquisition)
}

///|
/// Use the original managed keyed read on this Native execution's SAME Ledger.
/// The Source retains its original nominal Resource resolver/issuer and its
/// Store child separately; physical Text-row declaration is not Content schema.
/// The caller funds this constructor before entry. The existing capture owns
/// its full raw provider reservation before any filesystem I/O can begin.
/// The optional automatic Content continuation is the original Model-owned
/// path; it must match that read's SAME Request, compiled Run and Definition.
/// Omitting it retains the existing separately supplied keyed-page protocol.
pub fn prepare_native_managed_relation_file_keyed_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  source_ref : String,
  read : @local.ClientInstalledKeyedSourceRead,
  acquisition : @rows.RowKeyedAcquisition,
  physical : NativeRelationFilePreparedProvider,
  issuer : @admitted.ReferenceIssuer,
  nonce : String,
  content? : NativeRelationFileContentInput? = None,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  if !file_capture_text(nonce, 128) ||
    !file_capture_text(source_ref, 1024) ||
    !file_capture_selected_input_valid(physical.selection, physical.limits) {
    return Err({ issue: InvalidInput, owner: None, })
  }
  if content is Some(input) {
    guard input.projection is DocumentContent(fields, content_utf8, _, profile) else {
      return Err({ issue: ForeignOriginal, owner: None, })
    }
    if profile is Some(profile) &&
      !native_file_keyed_read_profile_matches(
        profile, declaration, source_ref, physical, fields, content_utf8,
      ) {
      return Err({ issue: ForeignOriginal, owner: None, })
    }
  }
  prepare_native_managed_keyed_capture_original(
    arena,
    execution,
    declaration,
    source_ref,
    read,
    acquisition,
    issuer,
    nonce,
    KeyedDocument(physical),
    Some(physical.selection),
    physical.limits,
    Some(physical),
    content,
  )
}

///|
/// Retain the selected ordinary File and exact keyed request on this original
/// managed Read. The caller has admitted the Source and funded its input.
pub fn prepare_native_managed_listed_file_keyed_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  source_ref : String,
  read : @local.ClientInstalledKeyedSourceRead,
  acquisition : @rows.RowKeyedAcquisition,
  listing : NativeDirectoryListingSource,
  issuer : @admitted.ReferenceIssuer,
  nonce : String,
  limits : NativeRelationFileLimits,
  content : NativeRelationFileContentInput,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  if !file_capture_text(nonce, 128) ||
    !file_capture_text(source_ref, 1024) ||
    !file_capture_text(listing.path, 4096) ||
    !native_file_capture_protocol_limits_valid(limits) {
    return Err({ issue: InvalidInput, owner: None, })
  }
  guard content.projection is ListedContent &&
    listing.stopped.val &&
    !listing.retiring_files &&
    keyed_file_request_keys(content.original_request)
    is Some((_, reference, version)) &&
    listing.original_listed_file(reference, version) is Some(file) else {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if file.size < 0L ||
    file.size > limits.page.max_bytes.to_int64() ||
    file.size > content.max_content_bytes.to_int64() {
    return Err({ issue: FileLimit, owner: None, })
  }
  prepare_native_managed_keyed_capture_original(
    arena,
    execution,
    declaration,
    source_ref,
    read,
    acquisition,
    issuer,
    nonce,
    KeyedListed(listing),
    None,
    limits,
    None,
    Some(content),
  )
}

///|
fn prepare_native_managed_keyed_capture_original(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  source_ref : String,
  read : @local.ClientInstalledKeyedSourceRead,
  acquisition : @rows.RowKeyedAcquisition,
  issuer : @admitted.ReferenceIssuer,
  nonce : String,
  provider : NativeKeyedPhysicalProvider,
  selection : NativeRelationFileSelection?,
  limits : NativeRelationFileLimits,
  prepared : NativeRelationFilePreparedProvider?,
  content : NativeRelationFileContentInput?,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  let ledger = match arena.borrow_domain_retained_execution_ledger(execution) {
    Ok(value) => value
    Err(issue) => return Err({ issue: Execution(issue), owner: None, })
  }
  match @local.check_installed_keyed_source_read_ledger(read, ledger) {
    Ok(_) => ()
    Err(issue) => return Err({ issue: ManagedRead(issue), owner: None, })
  }
  if !@local.installed_keyed_source_read_acquisition_matches(read, acquisition) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if content is Some(input) &&
    !@local.installed_keyed_source_read_request_matches(
      read,
      acquisition,
      input.keyed,
      input.request,
      input.compiled,
      input.definition,
    ) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  match @rows.check_row_keyed_acquisition_original(acquisition, declaration) {
    Ok(_) => ()
    Err(issue) => return Err({ issue: Row(issue), owner: None, })
  }
  if provider is KeyedListed(listing) && !physical_equal(listing.ledger, ledger) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  prepare_native_relation_file_capture_original(
    arena,
    execution,
    declaration,
    source_ref,
    ManagedFileKeyedAcquisition(acquisition, read, provider, issuer),
    nonce,
    selection,
    limits,
    prepared_provider=prepared,
    content~,
  )
}

///|
fn keyed_file_request_keys(
  request : @sourceviews.KeyedRowRequest,
) -> (@admitted.CheckedValue, @admitted.ReferenceValue, String)? {
  guard @sourceviews.keyed_row_request_field(request, "resource")
    is Some(resource) &&
    resource.value is @admitted.Reference(reference) &&
    @sourceviews.keyed_row_request_field(request, "version")
    is Some(version_value) &&
    version_value.value is @admitted.Text(version) else {
    return None
  }
  Some((resource, reference, version))
}

///|
/// Borrow the original fully received/charged physical document. The Source
/// must resolve its own nominal Resource, enforce the original version and
/// retain/fund its Store custody before projection or persistence. This is not
/// a successful keyed response, issued ContentRef or cleanup acknowledgement.
pub fn NativeRelationFileCapture::keyed_content_document(
  self : Self,
) -> Result[@rows.RelationDocument, NativeRelationFileIssue] {
  guard self.current() &&
    self.phase is ContentReady &&
    self.acquisition is Some(ManagedFileKeyedAcquisition(_, _, _, _)) &&
    self.document is Some(original) else {
    return Err(Unavailable)
  }
  Ok(original)
}

///|
/// Continue the SAME keyed RowRun only after Source/Store produced its page.
/// The original raw receive ticket is consumed once, without charging the
/// derived ContentRef wire again. Common still admits schema/cardinality and
/// the original issuer; no projection may fabricate Source authority.
pub fn NativeRelationFileCapture::complete_keyed_content_page(
  self : Self,
  original : @rows.RelationDocument,
  body : Bytes,
) -> Result[Unit, NativeRelationFileFailure] {
  if !self.same() {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if self.advancing {
    return Err(self.fail(Unavailable))
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  self.complete_keyed_content_page_original(KeyedDocumentBody(original), body)
}

///|
priv enum NativeKeyedReceivedFile {
  KeyedDocumentBody(@rows.RelationDocument)
  KeyedListedBody(NativeListedFileRead, Bytes)
}

///|
fn NativeRelationFileCapture::received_keyed_file_matches(
  self : Self,
  original : NativeKeyedReceivedFile,
) -> Bool {
  match original {
    KeyedDocumentBody(document) =>
      self.acquisition
      is Some(ManagedFileKeyedAcquisition(_, _, KeyedDocument(_), _)) &&
      self.document is Some(retained) &&
      physical_equal(retained, document)
    KeyedListedBody(loan, bytes) =>
      self.acquisition
      is Some(ManagedFileKeyedAcquisition(_, _, KeyedListed(_), _)) &&
      self.transport_complete &&
      self.transport_retired &&
      self.document is None &&
      self.listed_file is Some(retained) &&
      physical_equal(retained, loan) &&
      self.bytes is Some(received) &&
      physical_equal(received, bytes) &&
      self.content is Some(content) &&
      content.raw_snapshot is Some(raw) &&
      physical_equal(raw, bytes) &&
      content.raw_response is Some(response) &&
      content.raw_custody is Some(custody) &&
      custody.matches_lookup_raw_confirmed(response.metadata)
  }
}

///|
fn NativeRelationFileCapture::complete_keyed_content_page_original(
  self : Self,
  original : NativeKeyedReceivedFile,
  body : Bytes,
) -> Result[Unit, NativeRelationFileFailure] {
  if !self.same() {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if self.failure is Some(failure) {
    return Err(failure)
  }
  if !self.current() ||
    !(self.phase is ContentReady) ||
    !(self.acquisition is Some(ManagedFileKeyedAcquisition(_, _, _, _))) ||
    !self.received_keyed_file_matches(original) ||
    !(self.charge is Some(_)) {
    return Err(self.fail(ForeignOriginal))
  }
  let run = self.run.unwrap()
  match
    @rows.begin_charged_row_run_keyed_page(run, self.charge.unwrap(), body) {
    Err(issue) => Err(self.fail(Row(issue)))
    Ok(_) => {
      // Keyed currentness can reenter the native owner. Never revive a closed
      // frame or replace its original response after a successful Core call.
      if !self.same() ||
        !(self.phase is ContentReady) ||
        self.failure is Some(_) ||
        !self.received_keyed_file_matches(original) ||
        !(self.run is Some(retained_run) && physical_equal(retained_run, run)) {
        return Err(self.fail(Unavailable))
      }
      self.charge = None
      self.bytes = Some(body)
      self.phase = KeyedPage
      Ok(())
    }
  }
}

///|
/// The same completed keyed capture remains available only through this live
/// original. Its existing supplied-read gate closes with child retirement.
pub fn NativeRelationFileCapture::keyed_capture(
  self : Self,
) -> Result[@rows.RowKeyedSourceCapture, NativeRelationFileIssue] {
  guard self.current() &&
    self.phase is Captured &&
    self.keyed_result is Some(original) else {
    return Err(Unavailable)
  }
  Ok(original)
}

///|
/// Identity/size of the SAME fully received physical snapshot retained by this
/// completed automatic Content capture. It is distinct from derived rows and
/// the logical Content value. Reading this original DATA neither creates an
/// Artifact/attempt receipt nor proves durable custody or physical cleanup.
/// No raw Bytes escape this owner and no hash/projection is performed again.
pub fn NativeRelationFileCapture::keyed_raw_snapshot_identity(
  self : Self,
) -> Result[(String, Int), NativeRelationFileIssue] {
  guard self.current() &&
    self.retained_keyed_original() &&
    self.phase is Captured &&
    self.keyed_result is Some(_) &&
    self.content is Some(content) &&
    content.raw_snapshot is Some(raw) &&
    content.raw_snapshot_cid is Some(cid) else {
    return Err(Unavailable)
  }
  Ok((cid, raw.length()))
}
