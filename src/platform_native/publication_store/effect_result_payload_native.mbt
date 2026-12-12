///|
// A private Result is owned by the computation capture for this Run. Its
// canonical row digest remains the same when the public codec writes the rows.
fn effect_result_payload_generation(
  holding : String,
  captured_cid : String,
  definition : String,
) -> String {
  "sha256:" +
  @sha.text_hex(
    "actql-native-effect-result\u0000" + holding + captured_cid + definition,
  ).unwrap()
}

///|
fn effect_result_payload_request(
  store : Store,
  holding : String,
  captured : @publication.PublicationContract,
  snapshot : @publication.CapturedResultSnapshot,
  ordering : @publication.PublicationContract,
  codec : String,
) -> Result[@payload.PublicationPayloadRequest, NativePublicationStoreIssue] {
  let (definition, logical, schema, count, bytes) = @publication.captured_result_snapshot_payload_identity(
    snapshot,
  )
  guard bytes >= 2 &&
    bytes <= 1048576 &&
    @publication.captured_run_snapshot_reference_matches(captured, snapshot) else {
    return Err(StateCollision)
  }
  let generation = effect_result_payload_generation(
    holding,
    @publication.publication_contract_identity(captured),
    definition,
  )
  @payload.prepare_publication_payload_request(
    store.authority_cid,
    holding,
    generation,
    definition,
    logical,
    schema,
    @publication.publication_contract_identity(ordering),
    codec,
    raw_cipher_envelope_bytes(bytes.to_int64()),
    count.to_int64(),
  ).map_err(issue => Protocol(issue))
}

///|
fn EffectCaptureCustody::persist_result_in_scope(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  owner : (String, String),
  snapshot : @publication.CapturedResultSnapshot,
  ordering : @publication.PublicationContract,
  codec : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  let custody = self.private_custody
  let store = custody.store
  let captured = @publication.effect_capture_holding_contract(self.binding)
  let request = match
    effect_result_payload_request(
      store,
      custody.holding,
      captured,
      snapshot,
      ordering,
      codec,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let generation = @payload.publication_payload_material_identity(request)
  if self.result_generations.contains(generation) {
    return Err(StateCollision)
  }
  match
    register_private_result_intent(
      write,
      request,
      @publication.effect_capture_holding_run_definition_cid(self.binding),
      owner,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.result_generations.push(generation)
  let plain = match effect_result_payload_plaintext(snapshot) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  persist_private_result_payload(
    store,
    write,
    request,
    custody.crypto,
    custody.key,
    plain,
  )
}

///|
fn persist_private_result_payload(
  store : Store,
  write : @sqlite.NativeStoreWrite,
  request : @payload.PublicationPayloadRequest,
  crypto : @signature.Library,
  key : Bytes,
  plain : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  let generation = @payload.publication_payload_material_identity(request)
  match store.reconcile_payload_in_scope(write.read_access(), request) {
    Ok(None) => ()
    Ok(Some(_)) => {
      let physical = read_effect_result_payload_bytes(
        store,
        write.read_access(),
        request,
        crypto,
        key,
      )
      return match physical {
        Ok(value) if value == plain => Ok(())
        Ok(_) => Err(DigestMismatch)
        Err(issue) => Err(issue)
      }
    }
    Err(issue) => return Err(issue)
  }
  let envelope = match
    crypto.seal_private_evidence(key, "effect_capture", generation, plain) {
    Ok(value) => value
    Err(issue) => return Err(PrivateEvidence(issue))
  }
  if envelope.length().to_int64() !=
    @payload.publication_payload_request_max_bytes(request) {
    return Err(StateCollision)
  }
  let writer = match store.begin_payload_in_scope(write, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if store.operation_original is Some(_) {
    ignore(store.pending_writers.remove(generation))
  }
  store.active_writers[generation] = true
  let result = writer
    .append_file(envelope)
    .bind(_ => writer.seal_in_scope(write).map(_ => ()))
  if result is Err(issue) {
    return match writer.cancel_in_scope(write) {
      Ok(_) => Err(issue)
      Err(_) => Err(CleanupPending)
    }
  }
  Ok(())
}

///|
fn effect_result_payload_plaintext(
  snapshot : @publication.CapturedResultSnapshot,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard @publication.captured_result_snapshot_reference(snapshot)
    is Some(reference) &&
    reference.byte_length <= 1048576L else {
    return Err(InvalidConfiguration)
  }
  let stream = match
    @publication.start_captured_result_snapshot_payload(snapshot, 65536) {
    Ok(value) => value
    Err(_) => return Err(StateCollision)
  }
  defer stream.cancel()
  let plain = StringBuilder()
  while true {
    match stream.next() {
      Ok(Some(chunk)) => plain.write_string(chunk)
      Ok(None) => break
      Err(_) => return Err(StateCollision)
    }
  }
  let bytes = @utf8.encode(plain.to_string())
  if bytes.length().to_int64() != reference.byte_length {
    return Err(DigestMismatch)
  }
  Ok(bytes)
}

///|
fn read_effect_result_payload_bytes(
  store : Store,
  read : @sqlite.NativeStoreRead,
  request : @payload.PublicationPayloadRequest,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let generation = @payload.publication_payload_material_identity(request)
  let info = match store.reconcile_payload_in_scope(read, request) {
    Ok(Some(value)) => value
    Ok(None) => return Err(RecoveryRequired)
    Err(issue) => return Err(issue)
  }
  let extent = info.generation.size
  if extent < 1L || extent > 1398272L {
    return Err(StateCollision)
  }
  let reader = match
    store.open_payload_reader_in_scope(read, generation, expected_seal=info) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let bytes = FixedArray::make(extent.to_int(), (0 : Byte))
  let mut received = 0
  let result = (fn() {
    while true {
      let chunk = match reader.next_in_scope(65536) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if chunk.bytes.length() > bytes.length() - received {
        return Err(DigestMismatch)
      }
      for byte in chunk.bytes {
        bytes[received] = byte
        received += 1
      }
      if chunk.eof {
        break
      }
    }
    if received != bytes.length() {
      return Err(DigestMismatch)
    }
    reader
    .finish_in_scope()
    .bind(_ => {
      crypto
      .open_private_evidence(
        key,
        "effect_capture",
        generation,
        bytes.unsafe_reinterpret_as_bytes(),
      )
      .map_err(issue => NativePublicationStoreIssue::PrivateEvidence(issue))
    })
  })()
  if result is Err(_) && !reader.closed {
    if reader.close_in_scope() is Err(_) {
      return Err(CleanupPending)
    }
  }
  result
}

///|
pub fn NativePublicationRead::read_effect_result_payload(
  self : NativePublicationRead,
  run : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  snapshot : @publication.CapturedResultSnapshot,
  ordering : @publication.PublicationContract,
  codec : String,
  crypto : @signature.Library,
  key : Bytes,
  limits : @checkpoint.WireLimits,
) -> Result[@publication.CapturedResultSnapshot, NativePublicationStoreIssue] {
  let store = self.store
  guard self.retained_data_current() is Ok(_) &&
    @publication.effect_computation_record_holding_cid(run, store.authority_cid)
    is Some(holding) else {
    return Err(StateCollision)
  }
  let request = match
    effect_result_payload_request(
      store, holding, captured, snapshot, ordering, codec,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  read_effect_result_payload_bytes(store, self.rows, request, crypto, key).bind(bytes => {
      let wire = @utf8.decode(bytes) catch { _ => return Err(DigestMismatch) }
      @publication.admit_captured_result_payload(
        snapshot,
        wire,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ).map_err(_ => DigestMismatch)
    },
  )
}

///|
pub fn Store::effect_result_payload_construction(
  self : Store,
  snapshot : @publication.CapturedResultSnapshot,
) -> PrivateEvidenceCustodyConstruction? {
  guard !self.closed &&
    !self.retiring &&
    @publication.captured_result_snapshot_reference(snapshot) is Some(reference) &&
    reference.byte_length <= 1048576L else {
    return None
  }
  private_evidence_custody_construction(reference.byte_length.to_int())
}
