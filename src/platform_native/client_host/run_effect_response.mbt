///|
priv struct NativeClientEffectResponseRecord {
  metadata : Bytes
  body : Bytes
  protocol : @host.ClientEffectResponseProtocol
}

///|
fn read_client_effect_response_row(
  database : @sqlite.Database,
  namespace_name : String,
  key : String,
  reads : NativeClientJournalReadAccess?,
) -> Result[@host.ClientJournalPhysicalRow?, NativeClientRunJournalIssue] {
  match read_client_journal_value(database, namespace_name, key, reads) {
    Ok(value) => Ok(Some({ key, revision: value.revision, body: value.body, }))
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Read a paired physical response; absence is not evidence of non-execution.
/// The independent original Run witness detects loss of a previously saved
/// pair. This helper neither copies payload nor grants disclosure authority.
fn read_client_effect_response_record(
  database : @sqlite.Database,
  scope : String,
  dispatch_cid : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeClientEffectResponseRecord?, NativeClientRunJournalIssue] {
  @host.read_client_effect_journal_response(
    scope,
    dispatch_cid,
    native_client_effect_storage_profile.response_bytes,
    native_client_effect_storage_profile.receipt,
    (namespace_name, key, _) => {
      read_client_effect_response_row(database, namespace_name, key, reads)
    },
    NativeClientRunJournalIssue::CustodyLost,
  ).map(response => {
    response.map(value => {
      metadata: value.metadata,
      body: value.body,
      protocol: value.protocol,
    })
  })
}

///|
fn require_client_file_response_binding(
  record : NativeClientRunRecord,
  dispatch : @effect.EffectLedgerEntry,
  response : NativeClientEffectResponseRecord,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if response.protocol.matches_original_dispatch(
      record.request,
      record.checkpoint,
      dispatch,
    ) {
    Ok(())
  } else {
    Err(CustodyLost)
  }
}

///|
/// Extend the existing witness with original saved-response identities. An
/// unsaved original keeps its exact previous witness bytes. Losing even both
/// response rows cannot turn saved history into an unsent or empty response.
fn effect_ledger_custody_with_responses(
  database : @sqlite.Database,
  record : NativeClientRunRecord,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[(Bytes, Int64), NativeClientRunJournalIssue] {
  guard record.checkpoint is Some(checkpoint) else { return Err(CustodyLost) }
  @host.client_effect_ledger_witness(
    record.request,
    record.definition,
    checkpoint,
    @host.client_effect_response_witness_reader(
      record.request,
      checkpoint,
      native_client_effect_storage_profile.response_bytes,
      native_client_effect_storage_profile.receipt,
      (namespace_name, key, _) => {
        read_client_effect_response_row(database, namespace_name, key, reads)
      },
      NativeClientRunJournalIssue::CustodyLost,
    ),
    entry => read_client_effect_receipt(database, entry, reads~),
    CustodyLost,
  )
}

///|
/// Validate an opaque original dispatch handle while the existing journal
/// transaction is held. This is observation custody, never a new send permit.
fn NativeClientRunJournal::require_effect_dispatch_locked(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  if !physical_equal(self, dispatch.journal) ||
    @effect.effect_ledger_entry_state_code(dispatch.dispatching) != 1 {
    return Err(Checkpoint(InvalidMaterial))
  }
  let record = match self.retained(dispatch.request, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard record.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint_cid == dispatch.checkpoint_cid &&
    checkpoint.resolution_cid == Some(dispatch.resolution_cid) &&
    checkpoint.effect_ledger.any(entry => {
      @effect.effect_ledger_entry_cid(entry) ==
      @effect.effect_ledger_entry_cid(dispatch.dispatching) &&
      @effect.effect_ledger_entry_wire(entry) ==
      @effect.effect_ledger_entry_wire(dispatch.dispatching)
    }) else {
    return Err(CustodyLost)
  }
  Ok(record)
}

///|
/// Preserve an observed original response even after cancellation, authority
/// loss or lease expiry. The exact response pair and original Run witness commit
/// in the same durable transaction. A lost commit reply returns no success;
/// retry retains these bytes and cannot dispatch or classify an Effect.
pub fn NativeClientRunJournal::record_effect_row_response(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  response : @journal.NativeEffectSavedResponse,
  max_response_bytes : Int32,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !physical_equal(self, dispatch.journal) {
    return Err(Checkpoint(InvalidMaterial))
  }
  if max_response_bytes < 1 ||
    max_response_bytes > native_client_effect_storage_profile.response_bytes {
    return Err(CapacityExceeded)
  }
  if response.body.length() > max_response_bytes {
    return Err(Physical(@sqlite.BodyTooLarge))
  }
  let metadata = match
    @effect.prepare_effect_response_record_metadata(
      response.credential_use_cid,
      response.status_code,
      response.body,
      max_response_bytes.to_int64(),
    ) {
    Some(value) => value
    None => return Err(Checkpoint(InvalidMaterial))
  }
  let response_metadata = metadata.wire()
  self.transaction(() => {
    let record = match self.require_effect_dispatch_locked(dispatch) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let cid = @effect.effect_ledger_entry_cid(dispatch.dispatching)
    let key = @host.client_request_scope_cid(record.request)
    match read_client_effect_response_record(self.database, key, cid) {
      Ok(Some(saved)) if saved.metadata == response_metadata &&
        saved.body == response.body &&
        saved.protocol is HttpOriginal(_, _) => return Ok(())
      Ok(Some(_)) => return Err(Checkpoint(InvalidMaterial))
      Ok(None) => ()
      Err(issue) => return Err(issue)
    }
    let prior = match self.database.read("client_effect_custody", key) {
      Ok(value) => value
      Err(issue) => return Err(Physical(issue))
    }
    let body_key = @host.client_effect_http_response_key(key, metadata)
    match self.database.read("client_effect_response_bytes", body_key) {
      Ok(original) if original.revision == 0L && original.body == response.body =>
        ()
      Ok(_) => return Err(CustodyLost)
      Err(@sqlite.NotFound) =>
        if self.database.insert(
            "client_effect_response_bytes",
            body_key,
            response.body,
          )
          is Err(issue) {
          return Err(Physical(issue))
        }
      Err(issue) => return Err(Physical(issue))
    }
    if self.database.insert(
        "client_effect_response_meta", cid, response_metadata,
      )
      is Err(issue) {
      return Err(Physical(issue))
    }
    let (witness, _) = match
      effect_ledger_custody_with_responses(self.database, record) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match
      self.database.compare_exchange(
        "client_effect_custody",
        key,
        prior.revision,
        witness,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
    self.save(record).map(_ => ())
  })
}

///|
/// Read the original saved response under current evidence authority, including
/// after a lease expires. The original dispatch handle and independent witness
/// must still match. Reading never renews approval, sends or changes Run state.
pub fn NativeClientRunJournal::effect_row_response(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  current : () -> Bool,
  max_response_bytes : Int32,
) -> Result[@journal.NativeEffectSavedResponse?, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self, dispatch.journal) {
    return Err(Checkpoint(InvalidMaterial))
  }
  if max_response_bytes < 1 ||
    max_response_bytes > native_client_effect_storage_profile.response_bytes {
    return Err(CapacityExceeded)
  }
  self.transaction(() => {
    match self.require_effect_dispatch_locked(dispatch) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let saved = match
      read_client_effect_response_record(
        self.database,
        dispatch.dispatching.logical_request_scope_cid,
        @effect.effect_ledger_entry_cid(dispatch.dispatching),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if saved is Some(response) && response.body.length() > max_response_bytes {
      return Err(Physical(@sqlite.BodyTooLarge))
    }
    if !current() {
      return Err(AuthorizationDenied)
    }
    match saved {
      None => Ok(None)
      Some(response) =>
        match response.protocol {
          HttpOriginal(credential_use_cid, status_code) =>
            Ok(
              Some({
                credential_use_cid,
                status_code,
                body: Bytes::from_array(response.body.to_array()),
              }),
            )
          FileOriginal(_) => Err(Checkpoint(InvalidMaterial))
        }
    }
  })
}
