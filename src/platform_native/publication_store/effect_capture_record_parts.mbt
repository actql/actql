///|
let effect_capture_parts_namespace = "effect_capture_custody_parts"

///|
let effect_capture_parts_reference_bytes : Int32 = @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES +
  4

///|
fn effect_capture_max_envelope_bytes() -> Int32 {
  @publication.private_evidence_record_bytes(@publication.EvidenceLeaf.limit()).unwrap()
}

///|
/// Physical extent of the existing ciphertext. The root row keeps the same
/// holding key, with the exact extent, digest and part width selected at save.
priv struct EffectCaptureRecordParts {
  reference : @run_host.ClientModelEvidenceFileReference
  part_bytes : Int32
}

///|
fn effect_capture_part_count(bytes : Int32, part_bytes : Int32) -> Int32 {
  (bytes - 1) / part_bytes + 1
}

///|
fn EffectCaptureRecordParts::reservation(self : Self) -> (Int64, Int64) {
  (
    self.reference.bytes.to_int64() +
    effect_capture_parts_reference_bytes.to_int64(),
    1L +
    effect_capture_part_count(self.reference.bytes, self.part_bytes).to_int64(),
  )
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
      // One bounded part and the ordered readback buffer/returned Bytes.
      owned_wire_bytes: layout.workspace.owned_wire_bytes +
      3L * envelope_bytes.to_int64() +
      effect_capture_parts_reference_bytes.to_int64(),
    },
  }
}

///|
fn EffectCaptureRecordParts::encode(self : Self) -> Bytes {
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
fn EffectCaptureRecordParts::decode(
  body : Bytes,
  max_record_bytes : Int32,
) -> Result[EffectCaptureRecordParts?, NativePublicationStoreIssue] {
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
      effect_capture_max_envelope_bytes(),
    )
    is Some(reference) &&
    part_bytes >= effect_capture_parts_reference_bytes &&
    part_bytes <= max_record_bytes &&
    part_bytes < reference.bytes else {
    return Err(StateCollision)
  }
  Ok(Some({ reference, part_bytes, }))
}

///|
fn EffectCaptureRecordParts::insert(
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
fn EffectCaptureRecordParts::read(
  self : Self,
  read : @sqlite.NativeStoreRead,
  holding : String,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let buffer = Buffer(capacity=self.reference.bytes)
  let count = effect_capture_part_count(self.reference.bytes, self.part_bytes)
  for index in 0..<count {
    let length = self.part_bytes.min(self.reference.bytes - buffer.length())
    let key = holding + ":" + index.to_string()
    // The Store's part width may exceed the Journal's default body bound.
    match
      read_publication_bounded_row(
        read,
        effect_capture_parts_namespace,
        key,
        length.to_int64(),
      ) {
      Ok(row) if row.revision == 0L && row.body.length() == length =>
        buffer.write_bytesview(row.body[:])
      Ok(_) | Err(@sqlite.NotFound) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  match
    read.observe_body_extent(
      effect_capture_parts_namespace,
      holding + ":" + count.to_string(),
    ) {
    Err(@sqlite.NotFound) => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  let envelope = buffer.to_bytes()
  if @sha.hex(envelope) != self.reference.digest {
    return Err(DigestMismatch)
  }
  Ok(envelope)
}

///|
fn EffectCaptureRecordParts::remove(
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
fn EffectCaptureRecordParts::retire_in_transaction(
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
