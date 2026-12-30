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
  self.rows
  .read_with_body_limit(
    MODEL_EVIDENCE_CUSTODY,
    address,
    effect_capture_parts_reference_bytes.to_int64(),
  )
  .map_err(issue => Database(issue))
  .bind(row => {
    guard row.revision == 0L else { return Err(StateCollision) }
    store
    .read_model_evidence_envelope(self.rows, address, row.body, extent, fund)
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
fn Store::read_model_evidence_envelope(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  address : String,
  body : Bytes,
  extent : @publication.PrivateEvidenceExtent,
  fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  match self.decode_private_evidence_parts(body, extent) {
    Err(issue) => Err(issue)
    Ok(Some(parts)) => {
      let bytes = parts.reference.bytes
      if !fund(
          7L * bytes.to_int64() + 512L + private_evidence_parts_workspace(bytes),
        ) {
        return Err(Database(@sqlite.CapacityExceeded))
      }
      parts.read(rows, address)
    }
    Ok(None) => {
      guard self.decode_single_model_evidence_reference(body, extent)
        is Some(reference) else {
        return Err(StateCollision)
      }
      if !fund(7L * reference.bytes.to_int64() + 512L) {
        return Err(Database(@sqlite.CapacityExceeded))
      }
      self.open_private_model_file(address, reference)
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
