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
  let extent = store.private_record_evidence_extent()
  guard bytes >= 2 &&
    @publication.private_evidence_record_bytes(bytes, extent~) is Some(maximum) &&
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
    maximum.to_int64(),
    count.to_int64(),
  ).map_err(issue => Protocol(issue))
}

///|
fn read_effect_result_payload_bytes(
  store : Store,
  read : @sqlite.NativeStoreRead,
  request : @payload.PublicationPayloadRequest,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard store.pending_payload_verification is None else {
    return Err(CleanupPending)
  }
  let generation = @payload.publication_payload_material_identity(request)
  let info = match store.reconcile_payload_in_scope(read, request) {
    Ok(Some(value)) => value
    Ok(None) => return Err(SelectedResultMissing)
    // A mismatched named generation was observed before acquiring a reader.
    // Generic read, unfinished seal and snapshot failures retain their cause.
    Err(Filesystem(@filesystem.GenerationMismatch)) =>
      return Err(DigestMismatch)
    Err(issue) => return Err(issue)
  }
  let extent = info.generation.size
  if extent < 1L ||
    extent > @payload.publication_payload_request_max_bytes(request) {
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
      open_named_private_evidence(
        crypto,
        key,
        "effect_capture",
        generation,
        bytes.unsafe_reinterpret_as_bytes(),
        store.private_record_evidence_extent(),
      )
    })
  })()
  result.map_err(issue => reader.return_failed_effect_result_read(issue))
}

///|
fn PayloadReader::return_failed_effect_result_read(
  self : PayloadReader,
  primary : NativePublicationStoreIssue,
) -> NativePublicationStoreIssue {
  if self.closed {
    return primary
  }
  self.store.pending_payload_verification = Some(PinnedReader(self))
  match self.store.finish_payload_verification_cleanup() {
    Ok(_) => primary
    Err(_) => CleanupPending
  }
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
      ).map_err(issue => {
        match issue {
          CaptureIssuanceReferenceMismatch("captured_result_payload") =>
            DigestMismatch
          _ => StateCollision
        }
      })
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
    reference.byte_length <=
    self.private_record_evidence_extent().limit().to_int64() else {
    return None
  }
  private_evidence_custody_construction(
    reference.byte_length.to_int(),
    self.private_record_evidence_extent(),
  )
}
