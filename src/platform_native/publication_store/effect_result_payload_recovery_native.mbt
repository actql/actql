///|
const EFFECT_RESULT_OWNER_NAMESPACE = "effect_result_payload_owner"

///|
const EFFECT_RESULT_OWNER_FORMAT = "actql-native-effect-result-payload-owner/0.1"

///|
const DIRECT_EFFECT_RESULT_OWNER_FORMAT = "actql-native-direct-effect-result-payload-owner/0.1"

///|
priv enum EffectResultCaptureOwner {
  CheckpointCapture(String)
  DirectCapture(String)
}

///|
priv struct EffectResultJournalOwner {
  run_key : String
  capture : EffectResultCaptureOwner
}

///|
priv struct EffectResultPayloadOwner {
  run_definition_cid : String
  journal : EffectResultJournalOwner
  request_cid : String
}

///|
// Persist the exact owner before the allocator can create a file.
fn register_private_result_capture(
  write : @sqlite.NativeStoreWrite,
  request : @payload.PublicationPayloadRequest,
  run_definition_cid : String,
  owner : EffectResultJournalOwner,
) -> Result[Unit, NativePublicationStoreIssue] {
  let { run_key, capture, } = owner
  let (format, capture_cid) = match capture {
    CheckpointCapture(cid) => (EFFECT_RESULT_OWNER_FORMAT, cid)
    DirectCapture(cid) => (DIRECT_EFFECT_RESULT_OWNER_FORMAT, cid)
  }
  guard @publication.valid_contract_cid(run_definition_cid) &&
    @publication.valid_contract_cid(run_key) &&
    @publication.valid_contract_cid(capture_cid) else {
    return Err(StateCollision)
  }
  let request_cid = @payload.publication_payload_request_identity(request)
  let generation = @payload.publication_payload_material_identity(request)
  let body = @utf8.encode(
    "[\"\{format}\",\"\{run_definition_cid}\",\"\{run_key}\",\"\{capture_cid}\",\"\{request_cid}\"]",
  )
  match write.insert(EFFECT_RESULT_OWNER_NAMESPACE, generation, body) {
    Ok(0L) => Ok(())
    Err(@sqlite.Collision) =>
      match
        write.read_access().read(EFFECT_RESULT_OWNER_NAMESPACE, generation) {
        Ok(row) if row.revision == 0L && row.body == body => Ok(())
        Ok(_) => Err(StateCollision)
        Err(issue) => Err(Database(issue))
      }
    Ok(_) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn decode_effect_result_payload_owner(
  body : Bytes,
) -> EffectResultPayloadOwner? {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: 512,
      max_nodes: 6,
      max_depth: 2,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 6,
      max_depth: 2,
      max_string_bytes: 71,
      max_total_string_bytes: 512,
    })
    is Ok(cursor) &&
    @decode.elements(cursor) is Ok(fields) &&
    fields.length() == 5 &&
    @decode.text(fields[0]) is Ok(format) &&
    @decode.text(fields[1]) is Ok(run_definition_cid) &&
    @decode.text(fields[2]) is Ok(run_key) &&
    @decode.text(fields[3]) is Ok(capture_cid) &&
    @decode.text(fields[4]) is Ok(request_cid) &&
    [run_definition_cid, run_key, capture_cid, request_cid].all(
      @publication.valid_contract_cid,
    ) else {
    return None
  }
  let capture = match format {
    value if value == EFFECT_RESULT_OWNER_FORMAT =>
      CheckpointCapture(capture_cid)
    value if value == DIRECT_EFFECT_RESULT_OWNER_FORMAT =>
      DirectCapture(capture_cid)
    _ => return None
  }
  Some({ run_definition_cid, journal: { run_key, capture, }, request_cid, })
}

///|
fn decode_private_effect_run(
  store : Store,
  read : @sqlite.NativeStoreRead,
  row : @sqlite.NativeJournalValue,
  quote : ((@run_host.ClientRunJournalConstruction) -> (Int64, Int64, Int64)?)?,
) -> Result[@run_host.ClientRunJournalEncoding, NativePublicationStoreIssue] {
  if row.body.length() <= @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES {
    return @run_host.decode_native_client_run_journal_row_with_checkpoint_companion(
        row.body,
        None,
      )
      .map(value => value.0)
      .map_err(_ => StateCollision)
  }
  // A canonical Native Run can retain several exact originals in one row.
  // Its existing observed decoder admits that extent only through the
  // current read's construction budget. Recovery keeps this owner local.
  guard quote is Some(quote) &&
    store.operation_body_active &&
    store.operation_original is Some(original) &&
    read.matches_original_store_operation(original) else {
    return Err(InvalidConfiguration)
  }
  match original.prepare_publication_scaffold(index=true) {
    Ok(_) => ()
    Err(issue) => return Err(Database(issue))
  }
  let failure : Ref[@sqlite.NativeSqliteIssue?] = Ref(None)
  let decoded = @run_host.decode_native_client_run_journal_row_with_checkpoint_companion(
    row.body,
    None,
    before_construction=Some(stage => {
      if stage is @run_host.RunJournalRetained(_, _, _, _) {
        // The decoded Run is consumed during this same recovery step.
        return Ok(())
      }
      guard quote(stage) is Some((retained, execution, block)) else {
        return Err(CustodyLost)
      }
      match
        original.prepare_publication_construction(
          retained, execution, block, false,
        ) {
        Ok(_) => Ok(())
        Err(issue) => {
          failure.val = Some(issue)
          Err(CustodyLost)
        }
      }
    }),
  )
  if failure.val is Some(issue) {
    return Err(Database(issue))
  }
  decoded.map(value => value.0).map_err(_ => StateCollision)
}

///|
fn private_result_capture_visible(
  store : Store,
  read : @sqlite.NativeStoreRead,
  owner : EffectResultPayloadOwner,
  generation : String,
  quote : ((@run_host.ClientRunJournalConstruction) -> (Int64, Int64, Int64)?)?,
) -> Result[Bool, NativePublicationStoreIssue] {
  // The exact Native Run row can include the publication and effect
  // originals in addition to the ordinary Journal body. Use the Store's
  // existing bounded extent read and preserve revision and BLOB checks.
  let maximum = store.max_record_bytes.to_int64()
  let ordinary = @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()
  let row = match
    read_publication_bounded_row(
      read,
      "client_runs",
      owner.journal.run_key,
      if quote is None {
        maximum.min(ordinary)
      } else {
        maximum
      },
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) =>
      return match owner.journal.capture {
        CheckpointCapture(_) => Ok(false)
        DirectCapture(_) => Err(StateCollision)
      }
    // Cleanup-only Store access cannot fund a larger decode. Keep the
    // exact durable owner for the observation original; absence of a
    // decoded checkpoint is no evidence that retirement is safe.
    Err(@sqlite.BodyTooLarge) if quote is None && maximum > ordinary =>
      return Ok(true)
    Err(issue) => return Err(Database(issue))
  }
  let run = match decode_private_effect_run(store, read, row, quote) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @run_host.client_request_scope_cid(run.request) == owner.journal.run_key &&
    @publication.publication_contract_identity(run.definition) ==
    owner.run_definition_cid else {
    return Err(StateCollision)
  }
  match owner.journal.capture {
    CheckpointCapture(checkpoint_cid) =>
      private_result_checkpoint_visible(run, checkpoint_cid)
    DirectCapture(anchor) =>
      private_result_direct_capture_visible(
        store,
        read,
        run,
        anchor,
        owner.request_cid,
        generation,
      )
  }
}

///|
fn private_result_checkpoint_visible(
  run : @run_host.ClientRunJournalEncoding,
  checkpoint_cid : String,
) -> Result[Bool, NativePublicationStoreIssue] {
  guard run.checkpoint is Some(wire) else { return Ok(false) }
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 65536,
    max_nodes: 4096,
    max_depth: 64,
  }
  guard @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: 262144,
      max_nodes: 4096,
      max_depth: 64,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 4096,
      max_depth: 64,
      max_string_bytes: 262144,
      max_total_string_bytes: 262144,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "version", "checkpoint", "declared_results", "unknown_effects", "state", "updated_at",
      "authorization_context_cid", "environment_binding_cid", "resolution_cid", "verified_wire",
      "resume_intent_id", "resume_intent", "settlement_only", "effect_ledger", "effect_authorization",
    ])
    is Ok(checkpoint_record) &&
    @decode.lookup(checkpoint_record, "checkpoint") is Some(checkpoint) &&
    @decode.text(checkpoint) is Ok(checkpoint_wire) &&
    @checkpoint.admit_checkpoint_wire(checkpoint_wire, limits) is Ok(artifact) &&
    artifact.checkpoint_cid == checkpoint_cid &&
    artifact.checkpoint.run_definition_cid() ==
    Some(@publication.publication_contract_identity(run.definition)) &&
    @decode.lookup(checkpoint_record, "state") is Some(state) &&
    @decode.text(state) is Ok(state_wire) &&
    @checkpoint.admit_run_state_wire(state_wire, limits) is Ok(observed) &&
    @publication.run_definition_run_id(run.definition) == Ok(observed.run_id) else {
    return Err(StateCollision)
  }
  match observed.status {
    Succeeded | Failed | Cancelled => Ok(false)
    Preparing | Running | WaitingCheckpoint | Resuming | NeedsReconciliation =>
      Ok(true)
  }
}

///|
/// An unpublished direct capture owns its payload through the original Run
/// and durable ledger. Release requires the same capture in a committed index.
fn private_result_direct_capture_visible(
  store : Store,
  read : @sqlite.NativeStoreRead,
  run : @run_host.ClientRunJournalEncoding,
  anchor : String,
  request_cid : String,
  generation : String,
) -> Result[Bool, NativePublicationStoreIssue] {
  let capture = @run_host.read_client_direct_effect_capture_identity(
    run,
    (table, key, bound) => {
      match read_publication_bounded_row(read, table, key, bound) {
        Ok(row) => Ok(Some({ key, revision: row.revision, body: row.body, }))
        Err(@sqlite.NotFound) => Ok(None)
        Err(issue) => Err(NativePublicationStoreIssue::Database(issue))
      }
    },
    StateCollision,
  )
  let preview = match capture {
    Ok((original, preview)) if original == anchor => preview
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(issue)
  }
  guard @publication.run_definition_namespace(run.definition)
    is Some(namespace_id) &&
    @publication.effect_computation_record_holding_cid(
      run.definition,
      store.authority_cid,
    )
    is Some(holding) else {
    return Err(StateCollision)
  }
  let index = match
    store.inspect_committed_publication_in_scope(
      read,
      namespace_id,
      @run_host.client_request_authority_scope_cid(run.request),
      @publication.publication_contract_identity(run.definition),
      store.max_record_bytes.min(65536),
      4096,
      64,
    ) {
    Ok(None) => return Ok(true)
    Ok(Some(index)) => index
    Err(issue) => return Err(issue)
  }
  guard @publication.public_index_run_observation_cids(index)
    is Ok((receipt_cid, captured)) else {
    return Err(StateCollision)
  }
  let receipt = match
    store.read_publication_contract_in_scope(read, "run_receipt", receipt_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @publication.saved_file_final_receipt_matches(
    receipt, preview, captured,
  ) else {
    return Err(StateCollision)
  }
  let payload = match load_record(read, generation) {
    Ok(value) => @payload.publication_payload_record_request(value)
    Err(issue) => return Err(issue)
  }
  guard @payload.publication_payload_request_identity(payload) == request_cid &&
    effect_result_payload_generation(
      holding,
      captured,
      @payload.publication_payload_request_result_definition(payload),
    ) ==
    generation else {
    return Err(StateCollision)
  }
  Ok(false)
}

///|
fn reclaim_private_result_intent(
  store : Store,
  write : @sqlite.NativeStoreWrite,
  generation : String,
  exact_owner~ : (String, String, String)? = None,
) -> Result[Unit, NativePublicationStoreIssue] {
  let row = match
    write.read_access().read(EFFECT_RESULT_OWNER_NAMESPACE, generation) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  if row.revision == 1L && row.body == b"retired" {
    return Ok(())
  }
  guard row.revision == 0L &&
    decode_effect_result_payload_owner(row.body) is Some(owner) else {
    return Err(StateCollision)
  }
  if exact_owner is Some((definition, run_key, checkpoint)) {
    guard owner.run_definition_cid == definition &&
      owner.journal.run_key == run_key &&
      owner.journal.capture is CheckpointCapture(cid) &&
      cid == checkpoint else {
      return Err(StateCollision)
    }
  }
  match load_record(write.read_access(), generation) {
    Ok(record) => {
      let request = @payload.publication_payload_record_request(record)
      if @payload.publication_payload_request_identity(request) !=
        owner.request_cid {
        return Err(StateCollision)
      }
      let reclaimed = match store.pending_writers.get(generation) {
        Some(pending) if pending.staged is None =>
          retry_pending_writer(write, store, generation, original=Some(pending)).map(_ => {
              ()
            },
          )
        _ => reclaim_record(write, store, record)
      }
      match reclaimed {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    // A committed capture already owned this allocation. Missing metadata
    // cannot take the earlier, preallocation exit in that case.
    Err(Database(@sqlite.NotFound)) if exact_owner is None => ()
    Err(issue) => return Err(issue)
  }
  match
    write.compare_exchange(
      EFFECT_RESULT_OWNER_NAMESPACE,
      generation,
      0L,
      b"retired",
    ) {
    Ok(1L) => Ok(())
    Ok(_) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn recover_private_effect_results(
  store : Store,
  write : @sqlite.NativeStoreWrite,
  quote : ((@run_host.ClientRunJournalConstruction) -> (Int64, Int64, Int64)?)?,
) -> Result[Int32, NativePublicationStoreIssue] {
  let read = write.read_access()
  let mut cursor = ""
  let mut reclaimed = 0
  while true {
    let row = match read.scan_after(EFFECT_RESULT_OWNER_NAMESPACE, cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Database(issue))
    }
    cursor = row.key
    guard row.revision == 0L &&
      decode_effect_result_payload_owner(row.body) is Some(owner) else {
      return Err(StateCollision)
    }
    match private_result_capture_visible(store, read, owner, row.key, quote) {
      Ok(true) => ()
      Err(issue) => return Err(issue)
      Ok(false) =>
        match reclaim_private_result_intent(store, write, row.key) {
          Ok(_) => reclaimed += 1
          Err(issue) => return Err(issue)
        }
    }
  }
  Ok(reclaimed)
}

///|
/// Reconcile the exact private owners while the original command can still
/// fund a Run decode. The Store may switch only through its existing scope.
pub fn Store::recover_private_results_in_original_read(
  self : Store,
  quote : (@run_host.ClientRunJournalConstruction) -> (Int64, Int64, Int64)?,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.preserve_abandoned_results {
    return Ok(())
  }
  guard self.operation_original is Some(_) else {
    return Err(InvalidConfiguration)
  }
  self.with_write(write => {
    recover_private_effect_results(self, write, Some(quote)).map(_ => ())
  })
}
