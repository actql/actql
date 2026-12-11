///|
const EFFECT_RESULT_OWNER_NAMESPACE = "effect_result_payload_owner"

///|
const EFFECT_RESULT_OWNER_FORMAT = "actql-native-effect-result-payload-owner/0.1"

///|
priv struct EffectResultPayloadOwner {
  run_definition_cid : String
  run_key : String
  checkpoint_cid : String
  request_cid : String
}

///|
// Persist before the allocator can create a file. The Store lock serializes
// recovery with the whole original waiting transition, including its return.
fn register_private_result_intent(
  write : @sqlite.NativeStoreWrite,
  request : @payload.PublicationPayloadRequest,
  run_definition_cid : String,
  owner : (String, String),
) -> Result[Unit, NativePublicationStoreIssue] {
  let (run_key, checkpoint_cid) = owner
  guard @publication.valid_contract_cid(run_definition_cid) &&
    @publication.valid_contract_cid(run_key) &&
    @publication.valid_contract_cid(checkpoint_cid) else {
    return Err(StateCollision)
  }
  let request_cid = @payload.publication_payload_request_identity(request)
  let generation = @payload.publication_payload_material_identity(request)
  let body = @utf8.encode(
    "[\"\{EFFECT_RESULT_OWNER_FORMAT}\",\"\{run_definition_cid}\",\"\{run_key}\",\"\{checkpoint_cid}\",\"\{request_cid}\"]",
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
    @decode.text(fields[0]) == Ok(EFFECT_RESULT_OWNER_FORMAT) &&
    @decode.text(fields[1]) is Ok(run_definition_cid) &&
    @decode.text(fields[2]) is Ok(run_key) &&
    @decode.text(fields[3]) is Ok(checkpoint_cid) &&
    @decode.text(fields[4]) is Ok(request_cid) &&
    [run_definition_cid, run_key, checkpoint_cid, request_cid].all(
      @publication.valid_contract_cid,
    ) else {
    return None
  }
  Some({ run_definition_cid, run_key, checkpoint_cid, request_cid, })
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
priv enum EffectResultRecoveryRun {
  MissingRun
  DeferredRun
  ObservedRun(String, String?, Bool)
}

///|
fn read_private_result_recovery_run(
  store : Store,
  read : @sqlite.NativeStoreRead,
  run_key : String,
  quote : ((@run_host.ClientRunJournalConstruction) -> (Int64, Int64, Int64)?)?,
) -> Result[EffectResultRecoveryRun, NativePublicationStoreIssue] {
  // The exact Native Run row can include the publication and effect
  // originals in addition to the ordinary Journal body. Use the Store's
  // existing bounded extent read and preserve revision and BLOB checks.
  let maximum = store.max_record_bytes.to_int64()
  let ordinary = @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()
  let row = match
    read_publication_bounded_row(
      read,
      "client_runs",
      run_key,
      if quote is None {
        maximum.min(ordinary)
      } else {
        maximum
      },
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok(MissingRun)
    // Cleanup-only Store access cannot fund a larger decode. Keep the
    // exact durable owner for the observation original; absence of a
    // decoded checkpoint is no evidence that retirement is safe.
    Err(@sqlite.BodyTooLarge) if quote is None && maximum > ordinary =>
      return Ok(DeferredRun)
    Err(issue) => return Err(Database(issue))
  }
  let run = match decode_private_effect_run(store, read, row, quote) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @run_host.client_request_scope_cid(run.request) == run_key else {
    return Err(StateCollision)
  }
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  guard run.checkpoint is Some(wire) else {
    return Ok(ObservedRun(definition_cid, None, false))
  }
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
    artifact.checkpoint.run_definition_cid() == Some(definition_cid) &&
    @decode.lookup(checkpoint_record, "state") is Some(state) &&
    @decode.text(state) is Ok(state_wire) &&
    @checkpoint.admit_run_state_wire(state_wire, limits) is Ok(observed) &&
    @publication.run_definition_run_id(run.definition) == Ok(observed.run_id) else {
    return Err(StateCollision)
  }
  let visible = match observed.status {
    Succeeded | Failed | Cancelled => false
    Preparing | Running | WaitingCheckpoint | Resuming | NeedsReconciliation =>
      true
  }
  Ok(ObservedRun(definition_cid, Some(artifact.checkpoint_cid), visible))
}

///|
fn EffectResultRecoveryRun::visible(
  self : Self,
  owner : EffectResultPayloadOwner,
) -> Result[Bool, NativePublicationStoreIssue] {
  match self {
    MissingRun => Ok(false)
    DeferredRun => Ok(true)
    ObservedRun(definition, checkpoint, visible) =>
      if definition != owner.run_definition_cid ||
        (checkpoint is Some(value) && value != owner.checkpoint_cid) {
        Err(StateCollision)
      } else {
        Ok(visible)
      }
  }
}

///|
fn reclaim_private_result_intent(
  store : Store,
  write : @sqlite.NativeStoreWrite,
  generation : String,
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
  match load_record(write.read_access(), generation) {
    Ok(record) => {
      let request = @payload.publication_payload_record_request(record)
      if @payload.publication_payload_request_identity(request) !=
        owner.request_cid {
        return Err(StateCollision)
      }
      match reclaim_record(write, store, record) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    Err(Database(@sqlite.NotFound)) => ()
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
  let mut current_run_key = ""
  let mut current_run = MissingRun
  while true {
    let row = match read.scan_private_effect_result_recovery(cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Database(issue))
    }
    guard row.revision == 0L &&
      decode_effect_result_payload_owner(row.body) is Some(owner) else {
      return Err(StateCollision)
    }
    // The index groups owners by Run. Keep only this Run's checked identity
    // and status; the decoded journal and checkpoint can be released here.
    cursor = owner.run_key + ":" + row.key
    if owner.run_key != current_run_key {
      current_run = match
        read_private_result_recovery_run(store, read, owner.run_key, quote) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      current_run_key = owner.run_key
    }
    match current_run.visible(owner) {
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
  guard self.operation_original is Some(_) else {
    return Err(InvalidConfiguration)
  }
  self.with_write(write => {
    recover_private_effect_results(self, write, Some(quote)).map(_ => ())
  })
}
