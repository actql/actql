///|
fn EffectCaptureCustody::persist_result_in_scope(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  owner : EffectResultJournalOwner,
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
    register_private_result_capture(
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
    seal_named_private_evidence(
      crypto,
      key,
      "effect_capture",
      generation,
      plain,
      store.private_record_evidence_extent(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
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
