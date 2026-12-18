///|
/// Return the existing SDK point-lookup summary from the same captured
/// Journal Read. Pending metadata never grants access to review content.
pub fn NativeLocalJournalCapture::lookup_pending_checkpoint_summary_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  namespace_id : String,
  checkpoint_id : String,
  store : @publication_store.Store,
  now : Double,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard !checkpoint_id.is_empty() &&
    checkpoint_id.length() <= 512 &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err(InvalidInput)
  }
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let scope = match
      self.operation_scope(host, material, principal, connection) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let current = () => {
      self.original_run_operation_allowed(
        host, material, principal, connection, scope, "read",
      )
      is Ok(true)
    }
    let fund = (bytes, nodes, depth) => {
      self
      .prepare_model_entry_construction(Some(bytes), nodes~, depth~)
      .map_err(_ => NativeClientRunJournalIssue::CapacityExceeded)
    }
    let fund_read = fn(
      bytes : Int64,
    ) -> Result[Unit, NativeClientRunJournalIssue] {
      if self.fund_saved_result_read_metadata(bytes, bytes) {
        Ok(())
      } else {
        Err(CapacityExceeded)
      }
    }
    let access = queries.access()
    let reads = Some(access)
    queries.with_original_journal_snapshot(access, () => {
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      let (authority, device, inode) = match store.custody_location() {
        Ok(value) => value
        Err(issue) => return Err(Journal(PublicationObservation(issue)))
      }
      let (binding_bytes, binding_nodes, binding_depth) = native_private_evidence_read_codec_limits
      // A summary checks the bound Store but does not copy an evidence key.
      if fund(binding_bytes, binding_nodes, binding_depth) is Err(_) {
        return Err(Journal(CapacityExceeded))
      }
      let store_binding = match
        installed_publication_binding(namespace_id, authority, device, inode) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let read = (namespace_name, key) => {
        client_journal_read(host.database, namespace_name, key, reads~)
      }
      let key = @host.client_checkpoint_locator_key(scope, checkpoint_id)
      let pending = match read("client_checkpoint_id_index", key) {
        Ok(None) => None
        Err(issue) => return Err(Journal(issue))
        Ok(Some(locator)) =>
          match
            @host.read_client_pending_run_checkpoint(
              namespace_id,
              scope,
              store_binding,
              locator,
              read,
              row => read_native_model_checkpoint_run(host.database, row, reads),
              (definition, model_scope) => {
                match
                  (access.read_bounded)(
                    "client_model_call_scopes",
                    definition,
                    @model.MODEL_SCOPE_INDEX_MAX_BYTES.to_int64(),
                  ) {
                  Ok(value) if @model.read_model_scope_index(
                      value.revision,
                      value.body,
                    )
                    is Some(items) =>
                    Ok(items.any(item => item.scope_cid == model_scope))
                  Ok(_) => Err(CustodyLost)
                  Err(issue) => Err(Physical(issue))
                }
              },
              NativeClientRunJournalIssue::CustodyLost,
              fund,
              fund_read,
              before_submission=submitted_decode_construction(
                host.database,
                reads,
              ),
              observed_at=Some(at),
            ) {
            Ok(value) => value
            Err(issue) => return Err(Journal(issue))
          }
      }
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      guard pending is Some(original) else { return Ok("{\"items\":[]}") }
      let max_bytes = Int32::min(
        1048576,
        Int32::max(16384, original.checkpoint.wire.length() * 3) + 1024,
      )
      if fund(max_bytes, 144, 8) is Err(_) {
        return Err(ConfigurationLimit)
      }
      try {
        let writer = @encode.writer(max_bytes, 144, 8)
        @encode.begin_object(writer)
        @encode.key(writer, "items")
        @encode.begin_array(writer)
        if !original.write_summary(writer) {
          return Err(CustodyLost)
        }
        @encode.end_array(writer)
        @encode.end_object(writer)
        Ok(@encode.finish(writer))
      } catch {
        _ => Err(Encoding)
      }
    })
  })
}
