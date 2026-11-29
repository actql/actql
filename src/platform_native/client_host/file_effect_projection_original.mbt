///|
priv struct NativeFileEffectProjectionRead {
  packet_originals : @publication.FileEffectProjectionOriginals
  pair_digest : String
}

///|
fn file_projection_read_issue() -> NativeLocalAdoptionIssue {
  Journal(CustodyLost)
}

///|
fn NativeLocalJournalCapture::read_file_effect_projection_originals(
  self : Self,
  store : @publication_store.Store,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  principal : String,
  connection : String,
  namespace_id : String,
  selection : @publication.FileEffectProjectionSelection,
  limits : (Int, Int, Int),
  owner_current : () -> Bool,
  operation : String,
  expected_pair_digest? : String? = None,
  retained_before? : Int64 = 0L,
) -> Result[NativeFileEffectProjectionRead, NativeLocalAdoptionIssue] {
  let run = @publication.publication_contract_identity(definition)
  let scope = @host.client_request_scope_cid(request)
  let authority = @host.client_request_authority_scope_cid(request)
  let slots = selection.slots.length().to_int64()
  let control = @execution.preparation_array_representation(
    4L,
    16L * slots + 16L,
    true,
  )
  guard control is Some(shape) else { return Err(ConfigurationLimit) }
  match
    self.prepare_model_entry_construction(
      Some(limits.0),
      nodes=limits.1,
      depth=limits.2,
      additional_controls=Some({
        record_headers: shape.record_headers + 34L * slots + 48L,
        reference_slots: shape.reference_slots + 145L * slots + 72L,
        scalar_words: shape.scalar_words + 26L * slots + 32L,
        owned_utf16_units: 353L * slots + 256L,
        owned_wire_bytes: retained_before + 32768L,
      }),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    guard self.original_resources is Some(resources) else {
      return Err(OriginalResourceScopePending)
    }
    let queries : NativeLocalJournalReadQueries = {
      original: resources,
      database: host.database,
      failure: None,
      invalidate_snapshot: _ => (),
    }
    let current = () => {
      owner_current() &&
      self.operation_scope(host, material, principal, connection) is Ok(actual) &&
      actual == authority &&
      self.operation_account(host, material, {
        principal,
        connection,
        resource: "run",
        operation,
      })
      is Ok(@authorization.Allow(_))
    }
    let original = match
      host.journal.retained(request, reads=Some(operations.reads)) {
      Ok(Some(record)) => record
      Ok(None) => return Err(file_projection_read_issue())
      Err(issue) => return Err(Journal(issue))
    }
    let location = match store.custody_location() {
      Ok(value) => value
      Err(issue) => return Err(Journal(PublicationObservation(issue)))
    }
    let (store_authority, device, inode) = location
    let binding = match
      installed_publication_binding(
        namespace_id, store_authority, device, inode,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    guard @publication.publication_contract_identity(original.definition) == run &&
      original.publication_binding == Some(binding) &&
      !original.cancellation_requested() &&
      original.physical_start_claimed &&
      current() else {
      return Err(file_projection_read_issue())
    }
    let pairs = Array(capacity=selection.slots.length())
    let mut originals_bytes = 0L
    // Fund the exact next SQLite copy alongside already retained UTF-16 pair
    // wires. The existing account/Adoption query owner supplies every flight.
    let point = (table : String, key : String, retained : Int64) => {
      let observed = queries.query(() => {
        host.database.observe_body_extent(table, key)
      })
      let header = match observed {
        Ok(Ok(header)) => header
        Ok(Err(issue)) | Err(issue) =>
          return Err(queries.failure.unwrap_or(Journal(Physical(issue))))
      }
      let extent = header.body_bytes
      if header.revision != 0L ||
        extent < 1L ||
        extent > 1048576L ||
        retained > 16777216L - extent ||
        !owner_current() {
        return Err(file_projection_read_issue())
      }
      match
        self.prepare_model_entry_construction(
          Some(limits.0),
          nodes=limits.1,
          depth=limits.2,
          additional_controls=Some({
            record_headers: shape.record_headers + 34L * slots + 48L,
            reference_slots: shape.reference_slots + 145L * slots + 72L,
            scalar_words: shape.scalar_words + 26L * slots + 32L,
            owned_utf16_units: retained + extent + 353L * slots + 256L,
            owned_wire_bytes: retained_before + 32768L + 3L * extent,
          }),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      match
        queries.query(() => {
          host.database.read_exact_body_extent(table, key, header)
        }) {
        Ok(Ok(value)) => Ok((value.body, extent))
        Ok(Err(issue)) | Err(issue) =>
          Err(queries.failure.unwrap_or(Journal(Physical(issue))))
      }
    }
    let holds = try {
      let writer = @encode.hashing_writer(
        Int::max(2048, selection.slots.length() * 240),
        1 + 4 * selection.slots.length(),
        3,
      )
      defer @encode.cancel_writer(writer)
      @encode.begin_array(writer)
      for slot in selection.slots {
        if !owner_current() {
          return Err(file_projection_read_issue())
        }
        let key = run + ":" + slot
        let (a, a_extent) = match
          point("client_lookup_activation_originals", key, originals_bytes) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let (p, p_extent) = match
          point("client_lookup_page_originals", key, originals_bytes + a_extent) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        originals_bytes += a_extent + p_extent
        @encode.begin_array(writer)
        @encode.string_value(writer, slot)
        @encode.string_value(writer, @sha.hex(a))
        @encode.string_value(writer, @sha.hex(p))
        @encode.end_array(writer)
        let pair : @publication.FileEffectProjectionPair = {
          activation: @utf8.decode(a),
          page: @utf8.decode(p),
        }
        pairs.push(pair)
      }
      @encode.end_array(writer)
      "sha256:" + @encode.finish_hash(writer)
    } catch {
      _ => return Err(Encoding)
    }
    if expected_pair_digest is Some(expected) && expected != holds {
      return Err(file_projection_read_issue())
    }
    let failed : Ref[@publication_store.NativePublicationStoreIssue?] = Ref(
      None,
    )
    let book = @publication.build_file_effect_projection_originals(
      pairs,
      selection,
      run,
      scope,
      authority,
      store_authority,
      limits,
      original => {
        match
          store.verify_file_effect_projection_store_original(
            original, owner_current,
          ) {
          Ok(_) => true
          Err(issue) => {
            failed.val = Some(issue)
            false
          }
        }
      },
    )
    let packet_originals = match book {
      Ok(value) => value
      Err(_) => {
        if failed.val is Some(issue) {
          return Err(Journal(PublicationObservation(issue)))
        }
        return Err(file_projection_read_issue())
      }
    }
    if !current() {
      return Err(Journal(AuthorizationDenied))
    }
    match queries.query(() => host.database.read_header("client_runs", scope)) {
      Ok(Ok(header)) if header.revision == original.revision => ()
      Ok(Ok(_)) => return Err(file_projection_read_issue())
      Ok(Err(issue)) | Err(issue) =>
        return Err(queries.failure.unwrap_or(Journal(Physical(issue))))
    }
    match host.journal.retained(request, reads=Some(operations.reads)) {
      Ok(Some(record)) if record.revision == original.revision &&
        record.publication_binding == Some(binding) &&
        !record.cancellation_requested() &&
        @publication.publication_contract_identity(record.definition) == run =>
        Ok({ packet_originals, pair_digest: holds, })
      Ok(_) => Err(file_projection_read_issue())
      Err(issue) => Err(Journal(issue))
    }
  })
}

///|
fn NativeLocalJournalCapture::prepare_file_effect_projection_in_original_read(
  self : Self,
  store : @publication_store.Store,
  first : NativeClientWorkFirstStart,
  definition : @publication.PublicationContract,
  prepared : @publication.PreparedCapturedEffectRun,
  preview : @publication.EffectPreviewIdentity,
  review_wire : String,
  principal : String,
  connection : String,
  namespace_id : String,
  authority : String,
  max_record_bytes : Int,
  current : () -> Bool,
) -> Result[@publication.FileEffectProjectionPacket, NativeClientMockModelIssue] {
  let selection = match
    @publication.select_file_effect_projection_originals(prepared) {
    Ok(value) => value
    Err(_) => return Err(ForeignOriginal)
  }
  let originals = match
    self.read_file_effect_projection_originals(
      store,
      first.request,
      definition,
      principal,
      connection,
      namespace_id,
      selection,
      @publication.prepared_captured_effect_run_limits(prepared),
      current,
      "submit",
    ) {
    Ok(value) => value
    Err(issue) => return Err(Original(issue))
  }
  @publication.issue_file_effect_projection_packet(
    prepared,
    preview,
    review_wire,
    originals.packet_originals,
    selection,
    @host.client_request_scope_cid(first.request),
    @host.client_request_authority_scope_cid(first.request),
    authority,
    originals.pair_digest,
    max_record_bytes,
  ).map_err(_ => Encoding)
}

///|
priv struct NativeRestoredFileEffectProjection {
  packet : @publication.FileEffectProjectionPacket
  locator : @publication_store.NativeFileEffectProjectionLocator
  captured : String
  preview : String
}

///|
fn NativeLocalSavedEffectReview::read_file_effect_projection_packet(
  self : Self,
  continuation : String,
  definition : @publication.PublicationContract,
  persisted : @checkpoint.PersistedCheckpoint,
  key : Bytes,
) -> Result[
  (
    @publication.FileEffectProjectionPacket,
    @publication_store.NativeFileEffectProjectionLocator,
  )?,
  NativeLocalAdoptionIssue,
] {
  // The existing emitter writes the version first. The selected branch still
  // admits every field after the authenticated Checkpoint proves the bytes.
  if !continuation.has_prefix(
      "{\"version\":\"actql-native-local-effect-review-file-projection/0.1\",",
    ) {
    return Ok(None)
  }
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 1048576,
    max_nodes: 100000,
    max_depth: 64,
  }
  let cursor = match self.admit_wire_in_original_read(continuation, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let fields = match saved_effect_review_fields_from_cursor(cursor) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let request = self.selected.request
  let scope = @host.client_request_scope_cid(request)
  let authority = @host.client_request_authority_scope_cid(request)
  let run = @publication.publication_contract_identity(definition)
  guard epoch_text(fields, "file_projection_cid") is Some(projection_cid) &&
    epoch_text(fields, "captured_run_cid") is Some(capture_cid) &&
    epoch_text(fields, "request_scope_cid") == Some(scope) &&
    epoch_text(fields, "authority_scope_cid") == Some(authority) &&
    epoch_text(fields, "request_id") ==
    Some(@host.client_request_caller_id(request)) &&
    epoch_text(fields, "run_definition_wire") ==
    Some(@publication.publication_contract_json(definition)) &&
    persisted.artifact.checkpoint.run_definition_cid() == Some(run) else {
    return Err(Journal(CustodyLost))
  }
  let (extent, layout) = match
    self.store.effect_capture_restore_construction(definition, capture_cid) {
    Ok(value) => value
    Err(issue) => return Err(Journal(PublicationObservation(issue)))
  }
  match
    self.capture.prepare_private_store_layouts_construction(
      1,
      _ => Some(layout),
      additional_retained=self._retained_constructor_bytes,
    ) {
    Ok(retained) => self._retained_constructor_bytes = retained
    Err(Original(issue)) => return Err(issue)
    Err(_) => return Err(Encoding)
  }
  let (packet, locator) = match
    extent.read_file_effect_projection(self.capture.crypto, key, projection_cid) {
    Ok(value) => value
    Err(issue) => return Err(Journal(PublicationObservation(issue)))
  }
  guard packet.run_cid == run &&
    packet.capture_cid == capture_cid &&
    packet.request_scope == scope &&
    packet.authority_scope == authority &&
    packet.preview_cid == persisted.artifact.checkpoint.required_artifact_cid &&
    packet.preview_digest == persisted.artifact.checkpoint.review_projection_cid else {
    return Err(Journal(CustodyLost))
  }
  Ok(Some((packet, locator)))
}

///|
fn NativeLocalSavedEffectReview::expand_file_effect_projection(
  self : Self,
  definition : @publication.PublicationContract,
  packet : @publication.FileEffectProjectionPacket,
  locator : @publication_store.NativeFileEffectProjectionLocator,
  now : Double,
) -> Result[NativeRestoredFileEffectProjection, NativeLocalAdoptionIssue] {
  guard self.saved_capture_store_current() is Ok(_) else {
    return Err(Journal(CustodyLost))
  }
  let original = match
    self.capture.read_file_effect_projection_originals(
      self.store,
      self.selected.request,
      definition,
      self.principal,
      self.connection,
      self.namespace_id,
      packet.selection,
      packet.logical_limits,
      () => !self.retired,
      "read",
      expected_pair_digest=Some(packet.pair_digest),
      retained_before=self._retained_constructor_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let captured = match
    @publication.restore_file_effect_capture_projection(
      original.packet_originals,
      packet.capture,
      false,
      packet.capture_digest,
      packet.logical_limits,
    ) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  let preview = match
    @publication.restore_file_effect_capture_projection(
      original.packet_originals,
      packet.preview,
      true,
      packet.preview_digest,
      packet.logical_limits,
    ) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  let expanded = @execution.preparation_representation_cost({
    record_headers: 4L,
    reference_slots: 5L,
    scalar_words: 2L,
    owned_utf16_units: captured.length().to_int64() +
    preview.length().to_int64(),
    owned_wire_bytes: 0L,
  }).unwrap()
  guard @execution.checked_preparation_add_product(
      self._retained_constructor_bytes,
      expanded,
      1L,
    )
    is Some(retained) else {
    return Err(ConfigurationLimit)
  }
  self._retained_constructor_bytes = retained
  self.capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    self
    .require_saved_capture_current(host, material, operations, now)
    .map(_ => { packet, locator, captured, preview, })
  })
}
