///|
/// Read only the fixed input named by an admitted Model continuation. The
/// caller retains the original Run and scope; neither the receipt nor this
/// observation supplies permission to enter a Model call.
pub fn NativePublicationRead::read_model_captured_input(
  self : Self,
  receipt : @run_host.ClientModelCapturedInputReceipt,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard self.live && receipt.aad() is Some(aad) else {
    return Err(InvalidConfiguration)
  }
  let store = self.store
  if store.pending_payload_verification is Some(_) {
    return Err(CleanupPending)
  }
  let address = @run_host.client_model_captured_input_key(
    receipt.run_definition_cid,
    receipt.cid,
  )
  let extent = @publication.ModelInput
  guard @publication.private_evidence_record_bytes(extent.limit(), extent~)
    is Some(maximum) else {
    return Err(InvalidConfiguration)
  }
  store
  .observe_model_evidence(self.rows, address, maximum)
  .bind(original => {
    guard !(original.location is InlineModelEvidence) else {
      return Err(StateCollision)
    }
    let bytes = original.envelope_bytes()
    let workspace = 7L * bytes.to_int64() + 512L + original.parts_workspace()
    if !fund(workspace) {
      return Err(Database(@sqlite.CapacityExceeded))
    }
    store
    .read_model_evidence_envelope(self.rows, address, original)
    .bind(envelope => {
      open_original_private_evidence(crypto, key, aad, envelope, extent).bind(plaintext => {
        if "sha256:" + @sha.hex(plaintext) == receipt.cid {
          Ok(plaintext)
        } else {
          Err(DigestMismatch)
        }
      })
    })
  })
}

///|
priv enum ModelEvidenceLocation {
  InlineModelEvidence
  ModelEvidenceFile(@run_host.ClientModelEvidenceFileReference)
  ModelEvidenceParts(PrivateEvidenceRecordParts)
}

///|
priv struct ObservedModelEvidence {
  header : @sqlite.NativeJournalHeader
  location : ModelEvidenceLocation
}

///|
fn ObservedModelEvidence::envelope_bytes(self : Self) -> Int32 {
  match self.location {
    InlineModelEvidence => self.header.body_bytes.to_int()
    ModelEvidenceFile(reference) => reference.bytes
    ModelEvidenceParts(parts) => parts.reference.bytes
  }
}

///|
fn ObservedModelEvidence::parts_workspace(self : Self) -> Int64 {
  match self.location {
    ModelEvidenceParts(parts) =>
      private_evidence_parts_workspace(parts.reference.bytes)
    _ => 0L
  }
}

///|
fn Store::observe_model_evidence(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  address : String,
  maximum : Int32,
) -> Result[ObservedModelEvidence, NativePublicationStoreIssue] {
  rows
  .observe_body_extent(MODEL_EVIDENCE_CUSTODY, address)
  .map_err(issue => Database(issue))
  .bind(header => {
    // Retirement advances the row before releasing its reservation.
    guard header.revision == 0L else { return Err(RecoveryRequired) }
    let size = header.body_bytes
    if size == effect_capture_parts_reference_bytes.to_int64() ||
      size == @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64() {
      return rows
        .read_exact_body_extent(MODEL_EVIDENCE_CUSTODY, address, header)
        .map_err(issue => Database(issue))
        .bind(row => {
          self
          .decode_model_evidence_location(row.body, maximum)
          .map(location => { header, location, })
        })
    }
    guard size <= maximum.to_int64() && size <= self.max_record_bytes.to_int64() else {
      return Err(RecoveryRequired)
    }
    Ok({ header, location: InlineModelEvidence, })
  })
}

///|
fn Store::decode_model_evidence_location(
  self : Store,
  body : Bytes,
  maximum : Int32,
) -> Result[ModelEvidenceLocation, NativePublicationStoreIssue] {
  match self.decode_private_evidence_parts_bounded(body, maximum) {
    Ok(Some(parts)) => Ok(ModelEvidenceParts(parts))
    Ok(None) if body.length() ==
      @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES =>
      match
        @run_host.ClientModelEvidenceFileReference::decode(
          body,
          maximum.min(self.max_record_bytes),
        ) {
        Some(reference) => Ok(ModelEvidenceFile(reference))
        None => Err(StateCollision)
      }
    Ok(None) if body.length() <= maximum.min(self.max_record_bytes) =>
      Ok(InlineModelEvidence)
    Ok(None) => Err(RecoveryRequired)
    Err(issue) => Err(issue)
  }
}

///|
fn Store::read_model_evidence_envelope(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  address : String,
  original : ObservedModelEvidence,
) -> Result[Bytes, NativePublicationStoreIssue] {
  rows
  .read_exact_body_extent(MODEL_EVIDENCE_CUSTODY, address, original.header)
  .map_err(issue => Database(issue))
  .bind(row => {
    self.open_model_evidence_envelope_at_row(
      rows,
      address,
      original.location,
      row.body,
    )
  })
}

///|
fn Store::open_model_evidence_envelope_at_row(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  address : String,
  location : ModelEvidenceLocation,
  body : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  match location {
    InlineModelEvidence => Ok(body)
    ModelEvidenceFile(reference) => {
      guard body == reference.encode() else { return Err(StateCollision) }
      self.open_private_model_file(address, reference)
    }
    ModelEvidenceParts(parts) => {
      guard body == parts.encode() else { return Err(StateCollision) }
      parts.read(rows, model_evidence_holding_reservation(address))
    }
  }
}

///|
/// Legacy rooted files were each subject to the original record ceiling.
/// Split locators use the role ceiling for their total and that same record
/// ceiling for each part.
fn Store::decode_single_model_evidence_reference(
  self : Store,
  body : Bytes,
  extent : @publication.PrivateEvidenceExtent,
) -> @run_host.ClientModelEvidenceFileReference? {
  guard @publication.private_evidence_record_bytes(extent.limit(), extent~)
    is Some(maximum) &&
    @run_host.ClientModelEvidenceFileReference::decode(body, maximum)
    is Some(reference) &&
    reference.bytes <= self.max_record_bytes else {
    return None
  }
  Some(reference)
}

///|
fn Store::open_private_model_file(
  self : Store,
  holding : String,
  reference : @run_host.ClientModelEvidenceFileReference,
) -> Result[Bytes, NativePublicationStoreIssue] {
  if self.pending_payload_verification is Some(_) {
    return Err(CleanupPending)
  }
  guard @run_host.client_model_evidence_file_name(holding) is Some(name) else {
    return Err(StateCollision)
  }
  self.read_model_evidence_file(name, reference)
}

///|
fn Store::read_model_evidence_file(
  self : Self,
  name : String,
  reference : @run_host.ClientModelEvidenceFileReference,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let observed = match self.root.open_child_with_custody(".model-evidence") {
    Ok(root) => {
      self.pending_payload_verification = Some(Child(root, None))
      self.read_model_evidence_child(root, name, reference)
    }
    Err(failure) => {
      self.pending_payload_verification = Some(RootOpen(failure))
      Err(Filesystem(failure.issue()))
    }
  }
  match self.finish_payload_verification_cleanup() {
    Ok(_) => observed
    Err(issue) => {
      let primary = match observed {
        Ok(_) => None
        Err(cause) => Some(cause)
      }
      Err(OperationCleanup(primary, issue))
    }
  }
}

///|
fn Store::read_model_evidence_child(
  self : Self,
  root : @filesystem.Root,
  name : String,
  reference : @run_host.ClientModelEvidenceFileReference,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let generation = match root.inspect_file_generation(name) {
    Ok(Some(value)) if value.size == reference.bytes.to_int64() => value
    Ok(_) => return Err(DigestMismatch)
    Err(issue) => return Err(Filesystem(issue))
  }
  let reader = match root.open_file_reader_with_custody(name, generation) {
    Ok(value) => value
    Err(failure) => {
      self.pending_payload_verification = Some(
        Child(root, Some(() => failure.retry_cleanup())),
      )
      return Err(Filesystem(failure.issue()))
    }
  }
  self.pending_payload_verification = Some(
    Child(root, Some(() => reader.close())),
  )
  read_model_evidence_body(reader, reference)
}

///|
fn read_model_evidence_body(
  reader : @filesystem.Reader,
  reference : @run_host.ClientModelEvidenceFileReference,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let output = Buffer(capacity=reference.bytes)
  while true {
    let chunk = match reader.next(Int32::min(reference.bytes, 16384)) {
      Ok(value) => value
      Err(issue) => return Err(Filesystem(issue))
    }
    if chunk.bytes.length() > reference.bytes - output.length() ||
      (!chunk.eof && chunk.bytes.is_empty()) {
      return Err(DigestMismatch)
    }
    output.write_bytesview(chunk.bytes[:])
    if chunk.eof {
      break
    }
  }
  match reader.finish() {
    Ok(_) => ()
    Err(issue) => return Err(Filesystem(issue))
  }
  let body = output.to_bytes()
  if body.length() == reference.bytes && @sha.hex(body) == reference.digest {
    Ok(body)
  } else {
    Err(DigestMismatch)
  }
}
