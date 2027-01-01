///|
let effect_capture_parts_namespace = "effect_capture_custody_parts"

///|
let effect_capture_parts_reference_bytes : Int32 = @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES +
  4

///|
/// Physical extent of a bounded evidence body, including the exact digest and
/// part width selected at save.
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
fn Store::admit_effect_capture_storage(
  self : Store,
  envelope_bytes : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  let reservation = if envelope_bytes <= self.max_record_bytes {
    (envelope_bytes.to_int64(), 1L)
  } else {
    guard self.max_record_bytes >= effect_capture_parts_reference_bytes else {
      return Err(InvalidConfiguration)
    }
    self.private_evidence_part_reservation(envelope_bytes)
  }
  guard reservation.0 <= self.capacity_bytes &&
    reservation.1 <= self.max_objects else {
    return Err(Database(@sqlite.CapacityExceeded))
  }
  Ok(())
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
  self.decode_private_evidence_parts_bounded(
    body,
    self.captured_publication_wire_limit(),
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
fn captured_publication_part_key(identity : String) -> String {
  "captured-publication:" + identity
}

///|
fn Store::captured_publication_wire_limit(self : Store) -> Int32 {
  self.capacity_bytes.min(2147483647L).to_int()
}

///|
fn Store::retain_captured_publication_parts(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  identity : String,
  wire : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  let table = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  guard self.max_record_bytes >= effect_capture_parts_reference_bytes else {
    return Err(PublicationStorageCapacityRefused)
  }
  let parts = self.private_evidence_parts({
    bytes: wire.length(),
    digest: @sha.hex(wire),
  })
  let holding = captured_publication_part_key(identity)
  let (bytes, objects) = parts.reservation()
  match
    write.reserve_capacity_in_transaction(
      "publication_payload",
      holding,
      bytes,
      objects,
      self.capacity_bytes,
      self.max_objects,
    ) {
    Ok(true) =>
      parts
      .insert_with_locator(write, (table, identity), holding, wire)
      .map(_ => ())
    Ok(false) => Err(StateCollision)
    Err(@sqlite.CapacityExceeded) => Err(PublicationStorageCapacityRefused)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn Store::read_captured_publication_body(
  self : Store,
  read : @sqlite.NativeStoreRead,
  identity : String,
  body : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  match
    self.decode_private_evidence_parts_bounded(
      body,
      self.captured_publication_wire_limit(),
    ) {
    Ok(None) => Ok(body)
    Err(issue) => Err(issue)
    Ok(Some(parts)) => {
      let holding = captured_publication_part_key(identity)
      parts
      .check_reservation(read.read_capacity("publication_payload", holding))
      .bind(_ => parts.read(read, holding))
    }
  }
}

///|
fn Store::match_retained_publication_contract(
  self : Store,
  read : @sqlite.NativeLookupRead,
  identity : String,
  body : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  let table = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  match match_fenced_store_row(read, table, identity, 0L, body) {
    Ok(true) => return Ok(())
    Ok(false) if body.length() > effect_capture_parts_reference_bytes => ()
    Ok(false) => return Err(StateCollision)
    Err(issue) => return Err(issue)
  }
  let locator = match
    read.read_with_body_limit(
      table,
      identity,
      effect_capture_parts_reference_bytes.to_int64(),
    ) {
    Ok(row) if row.revision == 0L => row.body
    Ok(_) | Err(@sqlite.NotFound | @sqlite.BodyTooLarge) =>
      return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  guard self.decode_private_evidence_parts_bounded(locator, body.length())
    is Ok(Some(parts)) &&
    parts.reference.bytes == body.length() &&
    parts.reference.digest == @sha.hex(body) else {
    return Err(StateCollision)
  }
  let holding = captured_publication_part_key(identity)
  if parts.check_reservation(read.read_capacity("publication_payload", holding))
    is Err(issue) {
    return Err(issue)
  }
  parts
  .visit(holding, (key, start, end) => {
    match
      read.matches_exact_record(
        effect_capture_parts_namespace,
        key,
        0L,
        body[start:end].to_owned(),
      ) {
      Ok(true) => Ok(())
      Ok(false) => Err(StateCollision)
      Err(issue) => Err(Database(issue))
    }
  })
  .bind(_ => {
    parts.check_end(holding, (scope, key) => read.read_header(scope, key))
  })
}

///|
fn PrivateEvidenceRecordParts::check_reservation(
  self : Self,
  reservation : Result[@sqlite.NativeCapacityUsage, @sqlite.NativeSqliteIssue],
) -> Result[Unit, NativePublicationStoreIssue] {
  let (bytes, objects) = self.reservation()
  match reservation {
    Ok(value) if value.reserved_bytes == bytes &&
      value.reserved_objects == objects => Ok(())
    Ok(_) | Err(@sqlite.NotFound) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn PrivateEvidenceRecordParts::insert_with_locator(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  locator_key : (String, String),
  holding : String,
  envelope : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  self
  .insert(write, holding, envelope)
  .bind(_ => {
    let locator = self.encode()
    match
      write.insert_with_body_extent(
        locator_key.0,
        locator_key.1,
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
  self.visit(holding, (key, start, finish) => {
    match
      write.insert_with_body_extent(
        effect_capture_parts_namespace,
        key,
        envelope[start:finish].to_owned(),
        (finish - start).to_int64(),
      ) {
      Ok(0L) => Ok(())
      Ok(_) => Err(StateCollision)
      Err(issue) => Err(Database(issue))
    }
  })
}

///|
fn PrivateEvidenceRecordParts::visit(
  self : Self,
  holding : String,
  visit : (String, Int32, Int32) -> Result[Unit, NativePublicationStoreIssue],
) -> Result[Unit, NativePublicationStoreIssue] {
  let count = effect_capture_part_count(self.reference.bytes, self.part_bytes)
  for index in 0..<count {
    let key = holding + ":" + index.to_string()
    let start = index * self.part_bytes
    let end = start + self.part_bytes.min(self.reference.bytes - start)
    if visit(key, start, end) is Err(issue) {
      return Err(issue)
    }
  }
  Ok(())
}

///|
fn PrivateEvidenceRecordParts::check_end(
  self : Self,
  holding : String,
  header : (String, String) -> Result[
    @sqlite.NativeJournalHeader,
    @sqlite.NativeSqliteIssue,
  ],
) -> Result[Unit, NativePublicationStoreIssue] {
  let count = effect_capture_part_count(self.reference.bytes, self.part_bytes)
  match
    header(effect_capture_parts_namespace, holding + ":" + count.to_string()) {
    Err(@sqlite.NotFound) => Ok(())
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
}

///|
fn PrivateEvidenceRecordParts::read(
  self : Self,
  read : @sqlite.NativeStoreRead,
  holding : String,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let buffer = Buffer(capacity=self.reference.bytes)
  if self.visit(holding, (key, start, end) => {
      let length = end - start
      // The Store's part width may exceed the Journal's default body bound.
      match
        read_publication_bounded_row(
          read,
          effect_capture_parts_namespace,
          key,
          length.to_int64(),
        ) {
        Ok(row) if row.revision == 0L && row.body.length() == length => {
          buffer.write_bytesview(row.body[:])
          Ok(())
        }
        Ok(_) | Err(@sqlite.NotFound) => Err(StateCollision)
        Err(issue) => Err(Database(issue))
      }
    })
    is Err(issue) {
    return Err(issue)
  }
  if self.check_end(holding, (scope, key) => {
      read.observe_body_extent(scope, key)
    })
    is Err(issue) {
    return Err(issue)
  }
  let envelope = buffer.to_bytes()
  if @sha.hex(envelope) != self.reference.digest {
    return Err(DigestMismatch)
  }
  Ok(envelope)
}

///|
fn PrivateEvidenceRecordParts::remove(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  holding : String,
  envelope : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.visit(holding, (key, start, finish) => {
    match
      write.remove_exact_with_body_extent(
        effect_capture_parts_namespace,
        key,
        0L,
        envelope[start:finish].to_owned(),
        (finish - start).to_int64(),
      ) {
      Ok(_) => Ok(())
      Err(issue) => Err(Database(issue))
    }
  })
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
