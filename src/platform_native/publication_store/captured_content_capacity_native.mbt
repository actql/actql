///|
/// Simultaneous storage of this Store's existing captured-content child. The
/// original candidate, Source bytes and Store/SQLite/Root owners are borrowed
/// and keep their separate backing. Reserve this inventory BEFORE preparing
/// the child or entering persist/confirm/cleanup. Disk quota is not this memory.
///
/// Closed records retain two intent bodies, terminal/readback/canonical bodies
/// and four writer construction peaks, including failed cleanup readback. The
/// preserving parser/index uses its original common inventory (8 nodes, depth2).
/// Writer/Reader payloads come from THIS compiled filesystem; their same Root's
/// positive diagnostic limit bounds both C and returned/decoded details.
/// Neither an unbounded Root nor an unsupported backend supplies a quote.
///
/// This is logical representation DATA, not permission, a reservation, an
/// allocator/RSS measurement or funding of the original SQLite operation.
pub fn Store::captured_content_custody_construction_inventory(
  self : Store,
  chunk_bytes : Int32,
  candidate~ : @publication.CapturedContentReference? = None,
) -> @execution.PreparationRepresentationUnits? {
  let wire = match candidate {
    None => None
    Some(original) =>
      Some(@publication.captured_content_reference_wire(original))
  }
  self.captured_payload_construction_inventory(chunk_bytes, wire)
}

///|
/// Quote the same Native custody owner using the actual generated reference.
/// Encoder pieces and the bounded bytes passed to persist keep their own
/// existing generation backing.
pub fn Store::generated_content_custody_construction_inventory(
  self : Store,
  chunk_bytes : Int32,
  original : @publication.GeneratedContentReference,
) -> @execution.PreparationRepresentationUnits? {
  let (authority, _, _, _) = @publication.generated_content_reference_storage(
    original,
  )
  guard authority == self.authority_cid else { return None }
  self.captured_payload_construction_inventory(
    chunk_bytes,
    Some(@publication.generated_content_reference_wire(original)),
    retiring=true,
  )
}

///|
/// The same Native readback inventory, derived from the exact saved candidate.
pub fn Store::saved_generated_content_custody_construction_inventory(
  self : Store,
  chunk_bytes : Int32,
  original : @publication.StoredGeneratedContentReference,
) -> @execution.PreparationRepresentationUnits? {
  let (_, authority, _, _, _) = @publication.stored_generated_content_reference_storage(
    original,
  )
  guard authority == self.authority_cid else { return None }
  self.captured_payload_construction_inventory(
    chunk_bytes,
    Some(@publication.stored_generated_content_reference_wire(original)),
  )
}

///|
/// Same file/record/verification/cleanup inventory as Content, with actual raw
/// metadata. Original response bytes and semantic issuance keep their own
/// Source backing; this quotes no disk grant or execution permission.
pub fn Store::lookup_raw_custody_construction_inventory(
  self : Store,
  chunk_bytes : Int32,
  original : @publication.PublicationContract,
) -> @execution.PreparationRepresentationUnits? {
  guard @publication.lookup_raw_response_content(original) is Some((_, count)) &&
    lookup_raw_extent(original, count) is Some(extent) &&
    private_evidence_custody_construction(
      extent.descriptor,
      @publication.EvidenceLeaf,
    )
    is Some(cipher) &&
    cipher.envelope_bytes == extent.envelope &&
    self.captured_payload_construction_inventory(
      chunk_bytes,
      None,
      lookup=extent,
    )
    is Some(custody) else {
    return None
  }
  // The encrypted descriptor and ordered leaf headers survive until cleanup.
  // One content leaf overlaps the original read window, input slice, AEAD
  // scratch, status/result, managed output and detached ciphertext. All leaf
  // buffers are reused or released before the next leaf.
  let leaf = Int32::min(extent.content, @publication.EvidenceLeaf.limit()).to_int64()
  @execution.compose_preparation_representation([
    custody,
    cipher.retained,
    cipher.workspace,
    {
      record_headers: 24L,
      reference_slots: 32L,
      scalar_words: 25L,
      owned_utf16_units: 512L,
      owned_wire_bytes: extent.descriptor.to_int64() + 5L * leaf + 1024L,
    },
  ])
}

///|
fn Store::captured_payload_construction_inventory(
  self : Store,
  chunk_bytes : Int32,
  wire : String?,
  lookup? : LookupRawExtent,
  retiring~ : Bool = false,
) -> @execution.PreparationRepresentationUnits? {
  if self.closed || self.retiring {
    return None
  }
  let record = match (wire, lookup) {
    (_, Some(extent)) => {
      guard extent.record_bound(self.max_record_bytes) is Some(bytes) else {
        return None
      }
      Some(bytes)
    }
    (None, None) => None
    (Some(wire), None) => {
      guard captured_content_record_bound(
          wire,
          self.max_record_bytes,
          retiring~,
        )
        is Some(bytes) else {
        return None
      }
      Some(bytes)
    }
  }
  guard self.root.file_custody_io_layout(chunk_bytes) is Some(physical) else {
    return None
  }
  captured_content_custody_inventory(
    self.max_record_bytes,
    self.active_writers.length(),
    physical,
    canonical_record_bytes=record,
  )
}

///|
/// Both captured references and encrypted descriptors use the seven-string
/// custody record. Exclude the quoted payload and the digits of the three
/// generation fields. The validated holding is always a 71-byte CID.
fn captured_content_record_frame_bytes(state : String) -> Int64 {
  2L +
  6L +
  12L +
  @run_host.CLIENT_CAPTURED_CONTENT_CUSTODY_VERSION.length().to_int64() +
  71L +
  state.length().to_int64()
}

///|
/// A reference can expand to six UTF-8 bytes per UTF-16 unit. This bounds
/// construction and canonical readback within the original Store limit.
fn captured_content_record_bound(
  wire : String,
  maximum : Int32,
  retiring~ : Bool = false,
) -> Int32? {
  guard maximum > 0 else { return None }
  let state = if retiring { "retiring" } else { "pending" }
  let fixed = captured_content_record_frame_bytes(state) + 2L + 3L * 20L
  @execution.checked_preparation_add_product(
    fixed,
    wire.length().to_int64(),
    6L,
  ).map(bytes => Int64::min(bytes, maximum.to_int64()).to_int())
}

///|
/// The ciphertext has a fixed quoted extent before encryption. Only the
/// device and inode are unknown before exclusive creation. An impossible
/// minimum cannot be admitted by capping a construction estimate.
fn LookupRawExtent::record_bound(
  self : LookupRawExtent,
  maximum : Int32,
  owner? : @filesystem.NativeFileOwnership,
) -> Int32? {
  let fixed = captured_content_record_frame_bytes("sealed") +
    self.quoted_envelope +
    self.content.to_string().length().to_int64()
  let (least, most) = match owner {
    None => (2L, 40L)
    Some(owner) => {
      let digits = (owner.device.to_string().length() +
      owner.inode.to_string().length()).to_int64()
      (digits, digits)
    }
  }
  guard fixed + least <= maximum.to_int64() else { return None }
  Some(Int64::min(fixed + most, maximum.to_int64()).to_int())
}

///|
/// Retained representation of this SAME verified child after its original I/O
/// cleanup. No parser, writer or temporary readback remains. Durable bytes and
/// the Store/Root/SQLite originals keep their separate custody and backing.
/// This callback-free inventory is DATA, never a cleanup or currentness ACK.
pub fn CapturedContentCustody::retained_inventory(
  self : Self,
) -> @execution.PreparationRepresentationUnits? {
  guard self.closed &&
    self.committed &&
    self.verified &&
    !self.registered &&
    !self.store.closed &&
    !self.store.retiring &&
    self.writer is None &&
    self.failed_writer is None &&
    self.reader is None &&
    self.failed_reader is None &&
    self.generation is Some(_) &&
    @shape.map_retained_extent(
      1L,
      @map_capacity.map_bucket_capacity(self.store.active_writers).to_int64(),
      self.store.active_writers.length().to_int64(),
    )
    is Some(registration) else {
    return None
  }
  let raw = match self.original {
    LookupRaw(custody) => {
      guard custody.protection is None && custody.descriptor is None else {
        return None
      }
      // LookupRawCustody and the four numeric extents, with borrowed original.
      1L
    }
    _ => 0L
  }
  @execution.compose_preparation_representation([
    {
      record_headers: registration.record_headers,
      reference_slots: registration.reference_slots,
      scalar_words: registration.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    {
      // Original custody H1/R15/W8 plus closed purpose H1/R1/W1;
      // retained generation plus Some H2/R1/W4;
      // three owned names H3; two retained record Bytes H2. Candidate wire,
      // holding/digest and Store are borrowed, not copied by this child.
      // A removed Map entry does NOT mean its bucket backing was freed.
      record_headers: 2L + 2L + 3L + 2L + 2L * raw,
      reference_slots: 16L + 1L + 4L * raw,
      scalar_words: 9L + 4L + 4L * raw,
      owned_utf16_units: self.key.length().to_int64() +
      self.staging.length().to_int64() +
      self.name.length().to_int64(),
      owned_wire_bytes: self.intent.length().to_int64() +
      self.retired_record.length().to_int64(),
    },
  ])
}
