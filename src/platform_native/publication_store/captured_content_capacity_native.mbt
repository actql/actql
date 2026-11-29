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
  chunk_bytes : Int,
  candidate? : @publication.CapturedContentReference? = None,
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
  chunk_bytes : Int,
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
  chunk_bytes : Int,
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
  chunk_bytes : Int,
  original : @publication.PublicationContract,
) -> @execution.PreparationRepresentationUnits? {
  guard @publication.lookup_raw_response_content(original) is Some(_) else {
    return None
  }
  self.captured_payload_construction_inventory(
    chunk_bytes,
    Some(@publication.publication_contract_json(original)),
  )
}

///|
fn Store::captured_payload_construction_inventory(
  self : Store,
  chunk_bytes : Int,
  wire : String?,
  retiring? : Bool = false,
) -> @execution.PreparationRepresentationUnits? {
  if self.closed || self.retiring {
    return None
  }
  let record = match wire {
    None => None
    Some(wire) => {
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
  guard self.root.diagnostic_ceiling() is Some(diagnostics) &&
    @filesystem.native_filesystem_read_layout() is Some(read) &&
    @filesystem.native_filesystem_write_layout() is Some(write) else {
    return None
  }
  captured_content_custody_inventory(
    self.max_record_bytes,
    self.active_writers.length(),
    chunk_bytes,
    diagnostics,
    read,
    write,
    canonical_record_bytes=record,
  )
}

///|
// The canonical closed record has at most seven Strings. Count array syntax,
// this exact tag, the validated 71-character holding CID, the longest
// selected state and three <=20-character generation numbers. A JSON-escaped UTF16
// unit needs at most six UTF8 bytes. This is an output/parse geometry bound,
// not another Store policy limit; raw database readback keeps its full bound.
fn captured_content_record_bound(
  wire : String,
  maximum : Int,
  retiring? : Bool = false,
) -> Int? {
  if maximum <= 0 {
    return None
  }
  let state = if retiring { "retiring" } else { "pending" }
  let fixed = 2L +
    6L +
    14L +
    "actql-native-captured-content-custody/0.1".length().to_int64() +
    71L +
    state.length().to_int64() +
    3L * 20L
  @execution.checked_preparation_add_product(
    fixed,
    wire.length().to_int64(),
    6L,
  ).map(bytes => Int64::min(bytes, maximum.to_int64()).to_int())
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
      self.store.active_writers.capacity().to_int64(),
      self.store.active_writers.length().to_int64(),
    )
    is Some(registration) else {
    return None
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
      record_headers: 2L + 2L + 3L + 2L,
      reference_slots: 16L + 1L,
      scalar_words: 9L + 4L,
      owned_utf16_units: self.key.length().to_int64() +
      self.staging.length().to_int64() +
      self.name.length().to_int64(),
      owned_wire_bytes: self.intent.length().to_int64() +
      self.retired_record.length().to_int64(),
    },
  ])
}

///|
/// Same-generation verification during an Effect's private staging. The
/// restored custody already owns its record and original material; only the
/// reader, one window and the verification/return frame are quoted here.
pub fn CapturedContentCustody::staging_reader_capacity(
  self : Self,
  original : @publication.CapturedContentReference,
  chunk_bytes : Int,
) -> (Int64, Int64)? {
  guard self.original is Content(retained) &&
    physical_equal(retained, original) &&
    self.committed &&
    !self.closed &&
    !self.store.closed &&
    !self.store.retiring &&
    self.reader is None &&
    self.failed_reader is None &&
    self.store.root.diagnostic_ceiling() is Some(diagnostics) else {
    return None
  }
  staging_reader_capacity(diagnostics, self.name.length(), chunk_bytes)
}

///|
/// Fixed private Content file name and the selected Native Store policy.
/// This is a pre-acquisition allowance. Physical staging still requires the
/// original sealed Content and same-generation Reader from the actual Store.
pub fn native_captured_content_staging_reader_bound(
  diagnostics : Int,
  chunk_bytes : Int,
) -> (Int64, Int64)? {
  // The same constructor uses the checked SHA-256 holding's 64 hex digits.
  staging_reader_capacity(
    diagnostics,
    captured_content_name_prefix.length() + 64,
    chunk_bytes,
  )
}

///|
fn staging_reader_capacity(
  diagnostics : Int,
  name_units : Int,
  chunk_bytes : Int,
) -> (Int64, Int64)? {
  guard diagnostics > 0 &&
    name_units > 0 &&
    chunk_bytes > 0 &&
    chunk_bytes <= 65536 &&
    @filesystem.native_filesystem_read_layout() is Some(read) &&
    read.reader_payload_bytes > 0L &&
    read.acquisition_payload_bytes > 0L &&
    read.external_object_overhead_bytes > 0L else {
    return None
  }
  let diagnostics = diagnostics.to_int64()
  let window = chunk_bytes.to_int64()
  let retained_units : @execution.PreparationRepresentationUnits = {
    // Original Reader or failed-Reader holder, its Some and error details.
    record_headers: 8L,
    reference_slots: 12L,
    scalar_words: 12L,
    owned_utf16_units: 4L * diagnostics,
    // A failed append may keep the reader's native chunk until cleanup.
    owned_wire_bytes: read.reader_payload_bytes +
    read.acquisition_payload_bytes +
    2L * read.external_object_overhead_bytes +
    3L * (diagnostics + 1L) +
    window,
  }
  let scratch : @execution.PreparationRepresentationUnits = {
    // The bounded SHA state, digest/hex output, and original Store routing,
    // chunk/Result and close frames. The returned chunk exists beside the
    // reader's native chunk, while Writer::append borrows those same bytes.
    record_headers: 18L + 32L,
    reference_slots: 10L + 40L,
    scalar_words: 186L + 32L,
    owned_utf16_units: 526L + 4L * diagnostics,
    owned_wire_bytes: 192L +
    window +
    8L * name_units.to_int64() +
    3L * (diagnostics + 1L) +
    2L,
  }
  guard @execution.preparation_representation_cost(retained_units)
    is Some(retained) &&
    @execution.compose_preparation_representation([retained_units, scratch]).bind(
      @execution.preparation_representation_cost,
    )
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}
