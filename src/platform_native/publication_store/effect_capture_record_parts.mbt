///|
let effect_capture_parts_namespace = "effect_capture_custody_parts"

///|
let effect_capture_parts_reference_bytes : Int32 = @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES +
  4

///|
/// Physical extent of the existing ciphertext. The root row keeps the same
/// holding key, with the exact extent, digest and part width selected at save.
priv struct PrivateEvidenceRecordParts {
  reference : @run_host.ClientModelEvidenceFileReference
  part_bytes : Int32
}

///|
fn effect_capture_part_count(bytes : Int32, part_bytes : Int32) -> Int32 {
  (bytes - 1) / part_bytes + 1
}

///|
fn PrivateEvidenceRecordParts::reservation(self : Self) -> (Int64, Int64) {
  private_evidence_parts_reservation(self.reference.bytes, self.part_bytes)
}

///|
fn private_evidence_parts_reservation(
  bytes : Int32,
  part_bytes : Int32,
) -> (Int64, Int64) {
  (
    bytes.to_int64() + effect_capture_parts_reference_bytes.to_int64(),
    1L + effect_capture_part_count(bytes, part_bytes).to_int64(),
  )
}

///|
fn Store::private_evidence_part_reservation(
  self : Store,
  bytes : Int32,
) -> (Int64, Int64) {
  private_evidence_parts_reservation(bytes, self.max_record_bytes)
}

///|
fn private_evidence_parts_workspace(envelope_bytes : Int32) -> Int64 {
  // One bounded part and the ordered readback buffer/returned Bytes.
  3L * envelope_bytes.to_int64() +
  effect_capture_parts_reference_bytes.to_int64()
}

///|
fn effect_capture_parts_construction(
  layout : PrivateEvidenceCustodyConstruction,
  envelope_bytes : Int32,
) -> PrivateEvidenceCustodyConstruction {
  {
    ..layout,
    workspace: {
      ..layout.workspace,
      owned_wire_bytes: layout.workspace.owned_wire_bytes +
      private_evidence_parts_workspace(envelope_bytes),
    },
  }
}

///|
fn PrivateEvidenceRecordParts::encode(self : Self) -> Bytes {
  let width = self.part_bytes
  self.reference.encode() +
  Bytes::from_array([
    width.to_byte(),
    (width >> 8).to_byte(),
    (width >> 16).to_byte(),
    (width >> 24).to_byte(),
  ])
}

///|
fn Store::decode_private_evidence_parts(
  self : Store,
  body : Bytes,
  extent : @publication.PrivateEvidenceExtent,
) -> Result[PrivateEvidenceRecordParts?, NativePublicationStoreIssue] {
  let maximum = @publication.private_evidence_record_bytes(
    extent.limit(),
    extent~,
  )
  self.decode_private_evidence_parts_bounded(body, maximum.unwrap_or(0))
}

///|
fn Store::decode_private_evidence_parts_bounded(
  self : Store,
  body : Bytes,
  maximum : Int32,
) -> Result[PrivateEvidenceRecordParts?, NativePublicationStoreIssue] {
  if body.length() != effect_capture_parts_reference_bytes {
    return Ok(None)
  }
  let width_offset = @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES
  let part_bytes = body[width_offset].to_int() |
    (body[width_offset + 1].to_int() << 8) |
    (body[width_offset + 2].to_int() << 16) |
    (body[width_offset + 3].to_int() << 24)
  guard @run_host.ClientModelEvidenceFileReference::decode(
      body[:width_offset].to_owned(),
      maximum,
    )
    is Some(reference) &&
    part_bytes >= effect_capture_parts_reference_bytes &&
    part_bytes <= self.max_record_bytes &&
    part_bytes < reference.bytes else {
    return Err(StateCollision)
  }
  Ok(Some({ reference, part_bytes, }))
}

///|
fn Store::decode_effect_capture_parts(
  self : Store,
  body : Bytes,
) -> Result[PrivateEvidenceRecordParts?, NativePublicationStoreIssue] {
  self.decode_private_evidence_parts(
    body,
    self.private_record_evidence_extent(),
  )
}

///|
fn Store::private_evidence_parts(
  self : Store,
  reference : @run_host.ClientModelEvidenceFileReference,
) -> PrivateEvidenceRecordParts {
  { reference, part_bytes: self.max_record_bytes, }
}

///|
fn PrivateEvidenceRecordParts::insert_with_locator(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  namespace_name : String,
  holding : String,
  envelope : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  self
  .insert(write, holding, envelope)
  .bind(_ => {
    let locator = self.encode()
    match
      write.insert_with_body_extent(
        namespace_name,
        holding,
        locator,
        locator.length().to_int64(),
      ) {
      Ok(0L) => Ok(locator)
      Ok(_) => Err(StateCollision)
      Err(issue) => Err(Database(issue))
    }
  })
}

///|
fn PrivateEvidenceRecordParts::insert(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  holding : String,
  envelope : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  for
    index in 0..<effect_capture_part_count(
      self.reference.bytes,
      self.part_bytes,
    ) {
    let start = index * self.part_bytes
    let finish = start + self.part_bytes.min(self.reference.bytes - start)
    let key = holding + ":" + index.to_string()
    match
      write.insert_with_body_extent(
        effect_capture_parts_namespace,
        key,
        envelope[start:finish].to_owned(),
        (finish - start).to_int64(),
      ) {
      Ok(0L) => ()
      Ok(_) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  Ok(())
}

///|
fn PrivateEvidenceRecordParts::read(
  self : Self,
  read : @sqlite.NativeStoreRead,
  holding : String,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let buffer = Buffer(capacity=self.reference.bytes)
  self
  .visit(
    holding,
    (key, length) => {
      read_publication_bounded_row(
        read, effect_capture_parts_namespace, key, length,
      )
    },
    key => read.observe_body_extent(effect_capture_parts_namespace, key),
    body => buffer.write_bytesview(body[:]),
  )
  .map(_ => buffer.to_bytes())
}

///|
/// Read the same ordered, exact parts for payload delivery and uncertainty
/// observation. The latter consumes the digest without rebuilding a payload.
fn PrivateEvidenceRecordParts::visit(
  self : Self,
  holding : String,
  read : (String, Int64) -> Result[
    @sqlite.NativeJournalValue,
    @sqlite.NativeSqliteIssue,
  ],
  observe : (String) -> Result[
    @sqlite.NativeJournalHeader,
    @sqlite.NativeSqliteIssue,
  ],
  consume : (Bytes) -> Unit,
) -> Result[Unit, NativePublicationStoreIssue] {
  let hash = @sha.hasher()
  let count = effect_capture_part_count(self.reference.bytes, self.part_bytes)
  for index in 0..<count {
    let length = self.part_bytes.min(
      self.reference.bytes - index * self.part_bytes,
    )
    let key = holding + ":" + index.to_string()
    match read(key, length.to_int64()) {
      Ok(row) if row.revision == 0L && row.body.length() == length => {
        @sha.update(hash, row.body) catch {
          _ => return Err(DigestMismatch)
        }
        consume(row.body)
      }
      Ok(_)
      | Err(@sqlite.NotFound | @sqlite.BodyTooLarge | @sqlite.Collision) =>
        return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  match observe(holding + ":" + count.to_string()) {
    Err(@sqlite.NotFound) => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  let digest = @sha.finish_hex(hash) catch { _ => return Err(DigestMismatch) }
  if digest != self.reference.digest {
    return Err(DigestMismatch)
  }
  Ok(())
}

///|
fn PrivateEvidenceRecordParts::remove(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  holding : String,
  envelope : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  for
    index in 0..<effect_capture_part_count(
      self.reference.bytes,
      self.part_bytes,
    ) {
    let start = index * self.part_bytes
    let finish = start + self.part_bytes.min(self.reference.bytes - start)
    let key = holding + ":" + index.to_string()
    match
      write.remove_exact_with_body_extent(
        effect_capture_parts_namespace,
        key,
        0L,
        envelope[start:finish].to_owned(),
        (finish - start).to_int64(),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Database(issue))
    }
  }
  Ok(())
}

///|
/// The caller authenticated the exact sealed parts in the same Write. Retire
/// their locator and reservation together, keeping the existing tombstone
/// for a live owner's cleanup and absence for normal terminal retirement.
fn PrivateEvidenceRecordParts::retire_in_transaction(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  holding : String,
  row : @sqlite.NativeJournalValue,
  envelope : Bytes,
  terminal : Bytes?,
) -> Result[Unit, NativePublicationStoreIssue] {
  let key = "effect-capture:" + holding
  let (bytes, objects) = self.reservation()
  match write.read_access().read_capacity("publication_payload", key) {
    Ok(value) if value.reserved_bytes == bytes &&
      value.reserved_objects == objects => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  match self.remove(write, holding, envelope) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match terminal {
    Some(body) =>
      match
        write.compare_exchange(
          "effect_capture_custody",
          holding,
          row.revision,
          body,
        ) {
        Ok(1L) => ()
        Ok(_) => return Err(StateCollision)
        Err(issue) => return Err(Database(issue))
      }
    None =>
      match
        write.remove_exact_with_body_extent(
          "effect_capture_custody",
          holding,
          row.revision,
          row.body,
          row.body.length().to_int64(),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(Database(issue))
      }
  }
  match
    write.release_capacity_in_transaction(
      "publication_payload", key, bytes, objects,
    ) {
    Ok(true) => Ok(())
    Ok(false) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}
