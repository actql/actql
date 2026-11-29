///|
// The existing File STORE ACK is a four-field canonical object. Only the
// caller's admitted original and physically confirmed generation supply it.
fn file_store_observed_status_response(
  extent : @checkpoint.WireLimits,
  path : String,
  generation : @filesystem.NativeFileGeneration,
  credential_use : String,
  request : String,
) -> Result[@journal.NativeEffectSavedResponse, NativeClientRunJournalIssue] {
  let body = try {
    let writer = @encode.writer(
      extent.max_wire_bytes,
      extent.max_nodes,
      extent.max_depth,
    )
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "action")
    @encode.string_value(writer, "stored")
    @encode.ordered_key(writer, "bytes")
    @encode.number_value(writer, generation.size.to_double())
    @encode.ordered_key(writer, "path")
    @encode.string_value(writer, path)
    @encode.ordered_key(writer, "request_cid")
    @encode.string_value(writer, request)
    @encode.end_object(writer)
    @utf8.encode(@encode.finish(writer))
  } catch {
    _ => return Err(Encoding)
  }
  Ok({ credential_use_cid: credential_use, status_code: 200, body, })
}

///|
// The status envelope's original local use identifies the admitted approval,
// native dispatch and successful generation. It does not manufacture another
// provider's grant, another use ID or permission to access the destination.
fn native_file_store_physical_use(
  dispatch : NativeClientEffectDispatchClaim,
  generation : @filesystem.NativeFileGeneration,
  invocation_cid : String,
  installation_cid : String,
  policy_cid : String,
  subject_cid : String,
) -> String? {
  try {
    let writer = @encode.hashing_writer(1024, 21, 2)
    @encode.begin_ordered_object(writer)
    for
      (name, value) in [
        ("device", generation.device.to_string()),
        ("dispatch", dispatch.dispatching.cid),
        ("domain", "actql-native-file-store-physical-use"),
        ("inode", generation.inode.to_string()),
        ("installation", installation_cid),
        ("invocation", invocation_cid),
        ("policy", policy_cid),
        ("resolution", dispatch.resolution_cid),
        ("size", generation.size.to_string()),
        ("subject", subject_cid),
      ] {
      @encode.ordered_key(writer, name)
      @encode.string_value(writer, value)
    }
    @encode.end_object(writer)
    Some("sha256:" + @encode.finish_hash(writer))
  } catch {
    _ => None
  }
}

///|
/// Retain the exact one-shot STORE ACK under its original durable dispatch,
/// then use the existing row receipt owner. Failure of either transaction
/// leaves the same caller-held observation. This route owns no second send.
pub fn NativeLocalEffectResumeOriginal::record_file_store_row_receipt_in_original_read(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
  authorization : @authorization.DispatchAuthorization,
  member_index : Int,
  ordinal : Int,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  installation : @rows.RowDeclaration,
  installation_cid : String,
  target : (@filesystem.Root, @filesystem.NativeFileOwnership, String),
  content : @publication.CapturedContentReference,
  transfer : @row_file.NativeFileStoreTransfer,
) -> Result[
  (@publication.PublicationContract, @effect.EffectLedgerEntry),
  NativeLocalInitialHostAttestationIssue,
] {
  let original = match self.application_original_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let preview = original.preview
  let (root, directory, name) = target
  let request_cid = dispatch.dispatching.canonical_request_cid
  guard !self.settlement_only &&
    dispatch.file_store_response is Some((claim, extent)) &&
    self.action is Some(Claimed(live)) &&
    physical_equal(claim, live) &&
    physical_equal(dispatch.journal, self.host.journal) &&
    dispatch.request == self.request &&
    @publication.effect_preview_member_source_binding_cid(preview, member_index) ==
    Some(installation_cid) &&
    @publication.effect_preview_member_kind(preview, member_index) ==
    Some("command") &&
    original.ordered_row_original(member_index, ordinal) is Some(row) &&
    @canonical.object_field(row, "intended_changes") is Some(changes) &&
    @canonical.object_field(changes, "value") is Some(value) &&
    @canonical.object_field(value, "path") is Some(@canonical.String(path)) &&
    transfer.published_original_generation(
      dispatch.dispatching.cid,
      root,
      directory,
      name,
      content,
    )
    is Some(generation) &&
    generation.size >= 0L &&
    generation.size <= 9007199254740991L else {
    return Err(HostAttestationUnavailable)
  }
  let capture = match self.prepare_effect_journal_route() {
    Ok(Some(value)) => value
    Ok(None) => return Err(HostAttestationUnavailable)
    Err(issue) => return Err(issue)
  }
  match
    capture.with_current_adoption_material_in_original_read((
      host,
      material,
      operations,
    ) => {
      if !physical_equal(host, self.host) {
        return Err(CustodyLost)
      }
      let subject = @publication.effect_preview_semantic_identity(preview)
      let tuple : @authorization.AccessTuple = {
        principal: self.principal,
        connection: installation.connector_id,
        resource: "files",
        operation: "effect",
      }
      guard @host.client_local_adopted_current_account(material, host.database)
        is Ok(configuration) &&
        configuration.configuration_cid() == self.authentication.policy_cid &&
        @authorization.dispatch_authorization_matches(
          authorization,
          configuration,
          tuple,
          @authorization.EffectCommit,
          subject,
          self.authentication.authority_context_cid,
        ) &&
        native_file_store_physical_use(
          dispatch,
          generation,
          self.invocation_cid,
          installation_cid,
          self.authentication.policy_cid,
          subject,
        )
        is Some(credential_use) else {
        return Err(CustodyLost)
      }
      let response = match
        file_store_observed_status_response(
          extent.acknowledgment,
          path,
          generation,
          credential_use,
          request_cid,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let current = () => self.authority_current(dispatch=Some(dispatch))
      let max_bytes = extent.acknowledgment.max_wire_bytes
      match
        host.journal.retain_file_store_status_response(
          dispatch, preview, member_index, ordinal, locator, key, response, current,
          max_bytes, operations,
        ) {
        Err(issue) => return Err(Journal(issue))
        Ok(_) => ()
      }
      host.journal
      .record_effect_row_receipt_with_operations(
        dispatch,
        preview,
        member_index,
        ordinal,
        locator,
        key,
        request_cid,
        "{\"result\":{},\"state\":\"applied\"}",
        current,
        max_bytes,
        Some(operations),
      )
      .map_err(issue => Journal(issue))
    }) {
    Ok(value) => Ok(value)
    Err(Journal(issue)) => Err(HostAttestationJournal(issue))
    Err(issue) => Err(HostAttestationOriginal(issue))
  }
}
