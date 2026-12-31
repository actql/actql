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
fn Store::publication_storage_wire_limit(self : Store) -> Int32 {
  self.capacity_bytes.min(2147483647L).to_int()
}

///|
// The historical Capture and Model parts already use their holding address.
// Other holdings use the reservation address, which includes the original
// role and separates Checkpoint, Review and continuation with the same CID.
fn private_effect_part_address(
  table : String,
  holding : String,
  reservation : String,
) -> String {
  match table {
    "effect_capture_custody" | MODEL_EVIDENCE_CUSTODY => holding
    _ => reservation
  }
}

///|
fn Store::private_effect_evidence_extent(
  self : Store,
) -> @publication.PrivateEvidenceExtent {
  @publication.StoreRecord(self.publication_storage_wire_limit())
}

///|
fn Store::private_effect_evidence_layout(
  self : Store,
  wire : String,
) -> Result[PrivateEvidenceCustodyConstruction, NativePublicationStoreIssue] {
  guard !self.closed && !self.retiring else { return Err(InvalidConfiguration) }
  private_evidence_custody_wire_construction(
    wire,
    self.private_effect_evidence_extent(),
  ).bind(layout => {
    self
    .private_effect_reservation(layout.envelope_bytes)
    .map(_ => {
      if layout.envelope_bytes > self.max_record_bytes {
        effect_capture_parts_construction(layout, layout.envelope_bytes)
      } else {
        layout
      }
    })
  })
}

///|
fn Store::private_effect_reservation(
  self : Store,
  envelope_bytes : Int32,
) -> Result[(Int64, Int64), NativePublicationStoreIssue] {
  if envelope_bytes <= self.max_record_bytes {
    return Ok((envelope_bytes.to_int64(), 1L))
  }
  guard self.max_record_bytes >= effect_capture_parts_reference_bytes else {
    return Err(InvalidConfiguration)
  }
  let (bytes, objects) = self.private_evidence_part_reservation(envelope_bytes)
  if bytes > self.capacity_bytes || objects > self.max_objects {
    return Err(Database(@sqlite.CapacityExceeded))
  }
  Ok((bytes, objects))
}

///|
fn Store::insert_private_effect_envelope(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  table : String,
  holding : String,
  reservation : String,
  envelope : Bytes,
) -> Result[Bytes, NativePublicationStoreIssue] {
  if envelope.length() > self.max_record_bytes {
    let parts = self.private_evidence_parts({
      bytes: envelope.length(),
      digest: @sha.hex(envelope),
    })
    parts.insert_with_locator(
      write,
      (table, holding),
      private_effect_part_address(table, holding, reservation),
      envelope,
    )
  } else {
    match
      write.insert_with_body_extent(
        table,
        holding,
        envelope,
        envelope.length().to_int64(),
      ) {
      Ok(0L) => Ok(envelope)
      Ok(_) => Err(StateCollision)
      Err(issue) => Err(Database(issue))
    }
  }
}

///|
priv struct PrivateEffectRecordExtent {
  header : @sqlite.NativeJournalHeader
  parts : PrivateEvidenceRecordParts?
}

///|
fn PrivateEffectRecordExtent::envelope_bytes(self : Self) -> Int32 {
  match self.parts {
    None => self.header.body_bytes.to_int()
    Some(parts) => parts.reference.bytes
  }
}

///|
fn PrivateEffectRecordExtent::layout(
  self : Self,
  extent : @publication.PrivateEvidenceExtent,
) -> PrivateEvidenceCustodyConstruction? {
  let bytes = self.envelope_bytes()
  private_evidence_envelope_construction(bytes.to_int64(), extent).map(layout => {
    if self.parts is Some(_) {
      effect_capture_parts_construction(layout, bytes)
    } else {
      layout
    }
  })
}

///|
fn Store::observe_private_effect_record(
  self : Store,
  read : @sqlite.NativeStoreRead,
  table : String,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  maximum : Int32,
) -> Result[PrivateEffectRecordExtent, NativePublicationStoreIssue] {
  guard header.revision == 0L &&
    header.body_bytes > 0L &&
    header.body_bytes <= self.max_record_bytes.to_int64() else {
    return Err(RecoveryRequired)
  }
  if header.body_bytes == effect_capture_parts_reference_bytes.to_int64() {
    return read
      .read_exact_body_extent(table, holding, header)
      .map_err(issue => Database(issue))
      .bind(row => {
        self
        .decode_private_evidence_parts_bounded(row.body, maximum)
        .map(parts => { header, parts, })
      })
  }
  if header.body_bytes > maximum.to_int64() {
    return Err(RecoveryRequired)
  }
  Ok({ header, parts: None, })
}

///|
fn Store::observe_private_effect_layout(
  self : Store,
  read : @sqlite.NativeStoreRead,
  table : String,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  extent : @publication.PrivateEvidenceExtent,
) -> Result[
  (PrivateEffectRecordExtent, PrivateEvidenceCustodyConstruction),
  NativePublicationStoreIssue,
] {
  self
  .observe_private_effect_record(
    read,
    table,
    holding,
    header,
    self.publication_storage_wire_limit(),
  )
  .bind(physical => {
    match physical.layout(extent) {
      Some(layout) => Ok((physical, layout))
      None => Err(RecoveryRequired)
    }
  })
}

///|
fn PrivateEffectRecordExtent::read(
  self : Self,
  read : @sqlite.NativeStoreRead,
  table : String,
  holding : String,
  reservation : String,
) -> Result[(@sqlite.NativeJournalValue, Bytes), NativePublicationStoreIssue] {
  let row = match read.read_exact_body_extent(table, holding, self.header) {
    Ok(row) => row
    Err(issue) => return Err(Database(issue))
  }
  guard self.parts is Some(parts) else { return Ok((row, row.body)) }
  guard row.body == parts.encode() else { return Err(StateCollision) }
  parts
  .check_reservation(read.read_capacity("publication_payload", reservation))
  .bind(_ => {
    parts
    .read(read, private_effect_part_address(table, holding, reservation))
    .map(envelope => (row, envelope))
  })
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
      self.publication_storage_wire_limit(),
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
  table : String,
  holding : String,
  reservation : String,
  row : @sqlite.NativeJournalValue,
  envelope : Bytes,
  terminal : Bytes?,
) -> Result[Unit, NativePublicationStoreIssue] {
  let (bytes, objects) = self.reservation()
  match write.read_access().read_capacity("publication_payload", reservation) {
    Ok(value) if value.reserved_bytes == bytes &&
      value.reserved_objects == objects => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  match
    self.remove(
      write,
      private_effect_part_address(table, holding, reservation),
      envelope,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match terminal {
    Some(body) =>
      match write.compare_exchange(table, holding, row.revision, body) {
        Ok(1L) => ()
        Ok(_) => return Err(StateCollision)
        Err(issue) => return Err(Database(issue))
      }
    None =>
      match
        write.remove_exact_with_body_extent(
          table,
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
      "publication_payload", reservation, bytes, objects,
    ) {
    Ok(true) => Ok(())
    Ok(false) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}
