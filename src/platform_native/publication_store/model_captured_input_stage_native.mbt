///|
const MODEL_EVIDENCE_CUSTODY : String = "model_evidence_custody"

///|
const MODEL_EVIDENCE_RESERVATION_PREFIX : String = "model-evidence"

///|
// The Store accounts for Model Evidence in one aggregate reservation.
// Each holding still has its own custody reservation name for its parts.
fn model_evidence_holding_reservation(holding : String) -> String {
  private_evidence_reservation_name(MODEL_EVIDENCE_RESERVATION_PREFIX, holding)
}

///|
/// Stages the fixed input in the original Write and returns the exact successor
/// for COMMIT observation. Its pending name survives until a later observation.
/// The caller supplies the original Run guard and owns COMMIT or rollback.
pub fn Store::stage_model_captured_input_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  receipt : @run_host.ClientModelCapturedInputReceipt,
  body : Bytes,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  let address = @run_host.client_model_captured_input_key(
    receipt.run_definition_cid,
    receipt.cid,
  )
  guard receipt.aad() is Some(aad) else { return Err(InvalidConfiguration) }
  self.stage_model_envelope_in_journal_write(
    write,
    address,
    aad,
    receipt.cid,
    @publication.ModelInput,
    body,
    crypto,
    key,
    fund,
  )
}

///|
pub fn Store::stage_stopped_model_leaf_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  address : String,
  leaf : @publication.RunEvidenceValue,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  let cid = @publication.run_evidence_value_identity(leaf)
  guard @publication.private_evidence_aad(
      @publication.run_evidence_value_name(leaf),
      cid,
    )
    is Some(aad) &&
    @publication.run_evidence_value_wire_usage(leaf) is Some((size, _, _)) &&
    size <= @publication.EvidenceLeaf.limit() else {
    return Err(InvalidConfiguration)
  }
  if !fund(size.to_int64()) {
    return Err(Database(@sqlite.CapacityExceeded))
  }
  let body = @utf8.encode(@publication.run_evidence_value_json(leaf))
  self
  .stage_model_envelope_in_journal_write(
    write,
    address,
    aad,
    cid,
    @publication.EvidenceLeaf,
    body,
    crypto,
    key,
    fund,
  )
  .map(_ => ())
}

///|
fn Store::stage_model_envelope_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  address : String,
  aad : Bytes,
  cid : String,
  kind : @publication.PrivateEvidenceExtent,
  body : Bytes,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  match self.require_borrowed_journal_write(write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if self.pending_payload_verification is Some(_) {
    return Err(CleanupPending)
  }
  guard @publication.private_evidence_record_bytes(body.length(), extent=kind)
    is Some(extent) else {
    return Err(InvalidConfiguration)
  }
  let workspace = 4L * body.length().to_int64() + 3L * extent.to_int64() + 512L
  let part_workspace = self.model_evidence_part_workspace(extent)
  if !fund(workspace + part_workspace) {
    return Err(Database(@sqlite.CapacityExceeded))
  }
  // Input receipts hash the bytes. A sealed leaf embeds its own identity,
  // which authenticates the canonical preimage without that field.
  if kind is @publication.ModelInput && "sha256:" + @sha.hex(body) != cid {
    return Err(DigestMismatch)
  }
  self.stage_model_evidence_envelope_in_scope(write, address, extent, () => {
    seal_original_private_evidence(crypto, key, aad, body, kind)
  })
}

///|
fn Store::model_evidence_part_workspace(self : Store, extent : Int32) -> Int64 {
  if extent > self.max_record_bytes {
    private_evidence_parts_workspace(extent)
  } else {
    0L
  }
}

///|
/// Parts and their locator share the original SQLite Write. A rolled-back
/// Write leaves neither parts nor a pending filesystem name to recover.
fn Store::stage_model_evidence_parts(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  address : String,
  extent : Int32,
  seal : () -> Result[Bytes, NativePublicationStoreIssue],
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  guard @run_host.client_model_evidence_file_name(address) is Some(_) else {
    return Err(InvalidConfiguration)
  }
  let rows = write.read_access()
  self
  .require_new_model_evidence(rows, address)
  .bind(_ => {
    let (bytes, objects) = self.private_evidence_part_reservation(extent)
    self
    .reserve_model_evidence(rows, MODEL_EVIDENCE_CUSTODY, bytes, objects)
    .bind(_ => {
      seal().bind(envelope => {
        guard envelope.length() == extent else { return Err(StateCollision) }
        let parts = self.private_evidence_parts({
          bytes: extent,
          digest: @sha.hex(envelope),
        })
        parts
        .insert_with_locator(
          write,
          (MODEL_EVIDENCE_CUSTODY, address),
          model_evidence_holding_reservation(address),
          envelope,
        )
        .map(body => {
          target: { namespace_name: MODEL_EVIDENCE_CUSTODY, key: address, },
          expected_revision: None,
          body,
        })
      })
    })
  })
}

///|
/// Stage one bounded encrypted leaf through the existing aggregate and
/// pending-file protocol. The caller already owns the original Write.
fn Store::stage_model_evidence_envelope_in_scope(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  address : String,
  extent : Int32,
  envelope : () -> Result[Bytes, NativePublicationStoreIssue],
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  if extent > self.max_record_bytes {
    guard self.max_record_bytes >= effect_capture_parts_reference_bytes else {
      return Err(Database(@sqlite.CapacityExceeded))
    }
    return self.stage_model_evidence_parts(write, address, extent, envelope)
  }
  let namespace_name = MODEL_EVIDENCE_CUSTODY
  guard @run_host.client_model_evidence_file_name(address) is Some(name) &&
    extent > 0 else {
    return Err(InvalidConfiguration)
  }
  let rows = write.read_access()
  match self.require_new_model_evidence(rows, address) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    self.reserve_model_evidence(rows, namespace_name, extent.to_int64(), 1L) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let envelope = match envelope() {
    Ok(value) if value.length() == extent => value
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(issue)
  }
  let reference : @run_host.ClientModelEvidenceFileReference = {
    bytes: envelope.length(),
    digest: @sha.hex(envelope),
  }
  self
  .with_model_evidence_pending(create=true, (files, pending) => {
    let writer = match
      pending.create_file_writer_with_custody(name, extent.to_int64()) {
      Ok(writer) => writer
      Err(failure) => {
        self.retain_model_evidence_close(
          files,
          pending,
          Some(() => failure.retry_cleanup()),
        )
        return Err(Filesystem(failure.issue()))
      }
    }
    self.retain_model_evidence_close(
      files,
      pending,
      Some(() => writer.close_retaining_files()),
    )
    let staged = writer
      .append(envelope)
      .bind(_ => writer.link_staging_retaining_name(files, name))
    if staged is Ok(_) {
      self.retain_model_evidence_close(files, pending, None)
    }
    staged.map_err(issue => Filesystem(issue))
  })
  .bind(_ => {
    let reference = reference.encode()
    let target : @run_host.ClientJournalPhysicalKey = {
      namespace_name,
      key: address,
    }
    match
      write.insert_with_body_extent(
        namespace_name,
        address,
        reference,
        reference.length().to_int64(),
      ) {
      Ok(0L) => Ok({ target, expected_revision: None, body: reference, })
      Ok(_) => Err(StateCollision)
      Err(issue) => Err(Database(issue))
    }
  })
}

///|
fn Store::require_new_model_evidence(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  address : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard rows.belongs_to(self.database) else { return Err(StateCollision) }
  require_model_evidence_not_retiring(rows, address).bind(_ => {
    match rows.observe_body_extent(MODEL_EVIDENCE_CUSTODY, address) {
      Err(@sqlite.NotFound) => Ok(())
      Ok(_) => Err(StateCollision)
      Err(issue) => Err(Database(issue))
    }
  })
}

///|
fn Store::reserve_model_evidence(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  namespace_name : String,
  bytes : Int64,
  objects : Int64,
) -> Result[Unit, NativePublicationStoreIssue] {
  let key = "store"
  let usage = rows
    .capacity_usage(namespace_name)
    .map_err(issue => Database(issue))
  usage.bind(usage => {
    match rows.read_capacity(namespace_name, key) {
      Err(@sqlite.NotFound) if usage.reserved_bytes == 0L &&
        usage.reserved_objects == 0L => ()
      Ok(original) if original.reserved_bytes == usage.reserved_bytes &&
        original.reserved_objects == usage.reserved_objects => ()
      Err(@sqlite.NotFound) | Ok(_) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
    match
      self.database.grow_pinned_capacity(
        @run_host.SharedNamespace,
        { namespace_name, key, },
        {
          reserved_bytes: usage.reserved_bytes,
          reserved_objects: usage.reserved_objects,
        },
        { reserved_bytes: bytes, reserved_objects: objects, },
        {
          reserved_bytes: self.capacity_bytes,
          reserved_objects: self.max_objects,
        },
      ) {
      Some(result) => result.map_err(issue => Database(issue))
      None => Err(InvalidConfiguration)
    }
  })
}

///|
fn Store::retain_model_evidence_close(
  self : Store,
  files : @filesystem.Root,
  pending : @filesystem.Root,
  close_file : (() -> Result[Unit, @filesystem.NativeFilesystemIssue])?,
) -> Unit {
  self.pending_payload_verification = Some(
    Child(
      files,
      Some(() => {
        match close_file {
          Some(close) => close().bind(_ => pending.close())
          None => pending.close()
        }
      }),
    ),
  )
}

///|
fn[T] Store::with_model_evidence_pending(
  self : Store,
  create~ : Bool,
  check_files~ : (@filesystem.Root) -> Result[Unit, NativePublicationStoreIssue] = _ => {
    Ok(())
  },
  operation : (@filesystem.Root, @filesystem.Root) -> Result[
    T,
    NativePublicationStoreIssue,
  ],
) -> Result[T?, NativePublicationStoreIssue] {
  if self.pending_payload_verification is Some(_) {
    return Err(CleanupPending)
  }
  let observed = self
    .open_model_evidence_child(self.root, ".model-evidence", create, None)
    .bind(files => {
      guard files is Some(files) else { return Ok(None) }
      match check_files(files) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      self
      .open_model_evidence_child(files, "pending", create, Some(files))
      .bind(pending => {
        guard pending is Some(pending) else { return Ok(None) }
        operation(files, pending).map(value => Some(value))
      })
    })
  match self.finish_payload_verification_cleanup() {
    Ok(_) => observed
    Err(issue) => {
      let cause = match observed {
        Ok(_) => None
        Err(primary) => Some(primary)
      }
      Err(OperationCleanup(cause, issue))
    }
  }
}

///|
/// Recover pending evidence on the writer's original Store, before starting a
/// Model Write. A fresh transaction cannot mistake a staged reference for a
/// committed one. Reference-only Store owners cannot reclaim these names.
pub fn Store::recover_model_evidence_before_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.uses_combined_publication() &&
    self.database.uses_pinned_local_journal() &&
    !self.preserve_abandoned_results else {
    return Err(InvalidConfiguration)
  }
  let rows = write.read_access()
  self
  .require_borrowed_journal_scope(rows)
  .bind(_ => {
    match self.database.transaction_state() {
      Ok(@sqlite.NoActiveSqliteTransaction) => ()
      Ok(@sqlite.ActiveSqliteTransaction) => return Err(Database(@sqlite.Busy))
      Err(issue) => return Err(Database(issue))
    }
    self
    .with_model_evidence_pending(create=false, (files, pending) => {
      self.with_payload_admission_transaction(() => {
        pending
        .scan_file_names(self.max_objects, name => {
          self.recover_model_evidence_file(rows, files, pending, name, fund)
        })
        .map_err(issue => Filesystem(issue))
        .bind(result => result)
      })
    })
    .map(_ => ())
  })
}

///|
fn Store::recover_model_evidence_file(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  files : @filesystem.Root,
  pending : @filesystem.Root,
  name : String,
  fund : (Int64) -> Bool,
  verify_readback~ : (@sqlite.NativeJournalValue, Bytes) -> Result[
    Unit,
    NativePublicationStoreIssue,
  ] = (_, _) => Ok(()),
) -> Result[Unit, NativePublicationStoreIssue] {
  guard @run_host.client_model_evidence_file_key(name) is Some(address) else {
    return Err(StateCollision)
  }
  let generation = match pending.inspect_file_generation(name) {
    Ok(Some(generation)) => generation
    Ok(None) => return Err(StateCollision)
    Err(issue) => return Err(Filesystem(issue))
  }
  let maximum = @run_host.CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64()
  match rows.read_with_body_limit(MODEL_EVIDENCE_CUSTODY, address, maximum) {
    Err(@sqlite.NotFound) =>
      // An absent name may be an earlier unlink whose fsync did not finish.
      // Make either observation durable before dropping the staging witness.
      match files.reclaim_file_generation(name, generation) {
        Ok(_) => ()
        Err(issue) => return Err(Filesystem(issue))
      }
    Err(issue) => return Err(Database(issue))
    Ok(row) => {
      let extent = if name.has_prefix("input-") {
        @publication.ModelInput
      } else {
        @publication.EvidenceLeaf
      }
      guard row.revision == 0L &&
        self.decode_single_model_evidence_reference(row.body, extent)
        is Some(reference) &&
        generation.size == reference.bytes.to_int64() else {
        return Err(StateCollision)
      }
      if !fund(reference.bytes.to_int64()) {
        return Err(Database(@sqlite.CapacityExceeded))
      }
      match
        self.read_model_evidence_pending_generation(
          files, pending, name, generation, reference,
        ) {
        Ok(envelope) =>
          match verify_readback(row, envelope) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
        Err(issue) => return Err(issue)
      }
    }
  }
  pending
  .reclaim_file_generation(name, generation)
  .map_err(issue => Filesystem(issue))
}

///|
fn Store::read_model_evidence_pending_generation(
  self : Store,
  files : @filesystem.Root,
  pending : @filesystem.Root,
  name : String,
  generation : @filesystem.NativeFileGeneration,
  reference : @run_host.ClientModelEvidenceFileReference,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let reader = match files.open_file_reader_with_custody(name, generation) {
    Ok(reader) => reader
    Err(failure) => {
      self.retain_model_evidence_close(
        files,
        pending,
        Some(() => failure.retry_cleanup()),
      )
      return Err(Filesystem(failure.issue()))
    }
  }
  self.retain_model_evidence_close(files, pending, Some(() => reader.close()))
  let observed = read_model_evidence_body(reader, reference)
  match reader.close() {
    Ok(_) => self.retain_model_evidence_close(files, pending, None)
    Err(issue) => return Err(Filesystem(issue))
  }
  observed
}

///|
fn Store::open_model_evidence_child(
  self : Store,
  root : @filesystem.Root,
  name : String,
  create : Bool,
  parent : @filesystem.Root?,
) -> Result[@filesystem.Root?, NativePublicationStoreIssue] {
  match root.inspect_directory(name) {
    Ok(None) if !create => return Ok(None)
    Ok(None) =>
      match root.create_directory(name) {
        Ok(_) => ()
        Err(issue) => return Err(Filesystem(issue))
      }
    Ok(Some(_)) => ()
    Err(issue) => return Err(Filesystem(issue))
  }
  match root.open_child_with_custody(name) {
    Ok(child) => {
      match parent {
        None => self.pending_payload_verification = Some(Child(child, None))
        Some(files) => self.retain_model_evidence_close(files, child, None)
      }
      Ok(Some(child))
    }
    Err(failure) => {
      self.pending_payload_verification = Some(
        match parent {
          None => RootOpen(failure)
          Some(files) => Child(files, Some(() => failure.retry_cleanup()))
        },
      )
      Err(Filesystem(failure.issue()))
    }
  }
}
