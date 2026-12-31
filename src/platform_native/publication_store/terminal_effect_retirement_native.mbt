///|
/// Under an already acknowledged terminal Run, reclaim exactly the private
/// generations in its authenticated capture. Reclaiming may remove files and
/// must run outside the terminal or ciphertext transaction.
pub fn Store::reclaim_terminal_effect_results_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  run : @publication.PublicationContract,
  request : @run_host.ClientRequestIdentity,
  checkpoint : @checkpoint.SealedCheckpoint,
  captured : @publication.PublicationContract,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_borrowed_journal_write(write, write => {
    self.reclaim_terminal_effect_results(
      write, run, request, checkpoint, captured,
    )
  })
}

///|
fn Store::reclaim_terminal_effect_results(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  run : @publication.PublicationContract,
  request : @run_host.ClientRequestIdentity,
  checkpoint : @checkpoint.SealedCheckpoint,
  captured : @publication.PublicationContract,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.database.transaction_state()
    is Ok(@sqlite.NoActiveSqliteTransaction) &&
    @publication.effect_computation_record_holding_cid(run, self.authority_cid)
    is Some(holding) &&
    @publication.captured_run_private_result_definitions(captured)
    is Some(definitions) else {
    return Err(StateCollision)
  }
  let run_cid = @publication.publication_contract_identity(run)
  let captured_cid = @publication.publication_contract_identity(captured)
  let exact_owner = (
    run_cid,
    @run_host.client_request_scope_cid(request),
    checkpoint.checkpoint_cid,
  )
  for definition in definitions {
    let generation = effect_result_payload_generation(
      holding, captured_cid, definition,
    )
    match
      reclaim_private_result_intent(
        self,
        write,
        generation,
        exact_owner=Some(exact_owner),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// Finish the exact encrypted children atomically after their physical Result
/// generations return. A receipt-backed failure can retire the Capture alone
/// while the original Review is still readable. Keep the Journal originals.
pub fn Store::retire_terminal_effect_ciphertext_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  checkpoint : @checkpoint.SealedCheckpoint,
  run : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  authoring : String,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
  preview_wire_cid : String,
  fund_review : (Int64) -> Bool,
  retain_review~ : Bool = false,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_borrowed_journal_write(write, write => {
    self.retire_terminal_effect_ciphertext(
      write,
      checkpoint,
      run,
      captured,
      authoring,
      crypto,
      key,
      fund,
      preview_wire_cid,
      fund_review,
      retain_review~,
    )
  })
}

///|
fn Store::retire_terminal_effect_ciphertext(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  checkpoint : @checkpoint.SealedCheckpoint,
  run : @publication.PublicationContract,
  captured : @publication.PublicationContract,
  authoring : String,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
  preview_wire_cid : String,
  fund_review : (Int64) -> Bool,
  retain_review~ : Bool = false,
) -> Result[Unit, NativePublicationStoreIssue] {
  let original = checkpoint.checkpoint
  guard self.database.transaction_state() is Ok(@sqlite.ActiveSqliteTransaction) &&
    original.run_definition_cid() is Some(run_cid) &&
    run_cid == @publication.publication_contract_identity(run) &&
    @publication.effect_computation_record_holding_cid(run, self.authority_cid)
    is Some(capture_holding) &&
    @publication.effect_preview_private_holding_cid_from_original(
      authoring,
      original.required_artifact_cid,
      run_cid,
      self.authority_cid,
    )
    is Some(preview_holding) else {
    return Err(StateCollision)
  }
  guard @publication.valid_contract_cid(preview_wire_cid) else {
    return Err(StateCollision)
  }
  let rows = [
    (
      "effect_capture_custody",
      capture_holding,
      "effect-capture",
      "effect_capture",
      @publication.publication_contract_identity(captured),
      @sha.hex(@utf8.encode(@publication.publication_contract_json(captured))),
    ),
    (
      "effect_preview_custody",
      preview_holding,
      "effect-preview",
      "effect_preview",
      original.required_artifact_cid,
      preview_wire_cid[7:].to_owned(),
    ),
  ]
  self.retire_terminal_effect_holdings(
    write, checkpoint, crypto, key, fund, fund_review, rows, retain_review,
  )
}

///|
/// A stopped preflight has no Effect Capture, Preview, or Result generation.
/// Retire its own Review, continuation and acquired Source prefix together.
pub fn Store::retire_terminal_read_checkpoint_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  checkpoint : @checkpoint.SealedCheckpoint,
  run : @publication.PublicationContract,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
  fund_review : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard checkpoint.checkpoint.kind == @checkpoint.ReadAccess &&
    @run_host.client_effect_run_checkpoint(checkpoint) &&
    checkpoint.checkpoint.run_definition_cid() ==
    Some(@publication.publication_contract_identity(run)) else {
    return Err(StateCollision)
  }
  self.with_borrowed_journal_write(write, write => {
    self.retire_terminal_effect_holdings(
      write,
      checkpoint,
      crypto,
      key,
      fund,
      fund_review,
      [],
      false,
    )
  })
}

///|
fn Store::retire_terminal_effect_holdings(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  checkpoint : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
  fund_review : (Int64) -> Bool,
  rows : Array[(String, String, String, String, String, String)],
  retain_review : Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  let original = checkpoint.checkpoint
  let cid = checkpoint.checkpoint_cid
  if !retain_review {
    match
      self.retire_checkpoint_review_holding(
        write, checkpoint, crypto, key, fund_review,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    rows.append([
      (
        "effect_checkpoint_custody",
        cid,
        "effect-checkpoint",
        "checkpoint",
        cid,
        @sha.hex(@utf8.encode(checkpoint.wire)),
      ),
      (
        "effect_continuation_custody",
        cid,
        "effect-continuation",
        "continuation_record",
        original.continuation_state_cid,
        original.continuation_state_cid[7:].to_owned(),
      ),
    ])
  }
  for (table, holding, prefix, role, semantic, digest) in rows {
    if retain_review && role != "effect_capture" {
      continue
    }
    let read = write.read_access()
    let header = match read.observe_body_extent(table, holding) {
      Ok(value) => value
      Err(issue) => return Err(Database(issue))
    }
    if role == "effect_capture" &&
      header.body_bytes == effect_capture_parts_reference_bytes.to_int64() {
      match
        self.retire_terminal_effect_capture_parts(
          write, holding, header, semantic, digest, crypto, key, fund,
        ) {
        Ok(_) => continue
        Err(issue) => return Err(issue)
      }
    }
    guard header.revision == 0L &&
      header.body_bytes <= self.max_record_bytes.to_int64() &&
      private_evidence_envelope_construction(
        header.body_bytes,
        self.private_record_evidence_extent(),
      )
      is Some(layout) &&
      fund(layout) else {
      return Err(RecoveryRequired)
    }
    let row = match read.read_exact_body_extent(table, holding, header) {
      Ok(value) => value
      Err(issue) => return Err(Database(issue))
    }
    let plain = match
      self.open_record_evidence(crypto, key, role, semantic, row.body) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard @sha.hex(plain) == digest else { return Err(StateCollision) }
    if role == "continuation_record" &&
      @run_host.client_effect_source_read_checkpoint(checkpoint) {
      let bytes = plain.length().to_int64()
      guard fund_review(6L * bytes) else { return Err(RecoveryRequired) }
      let wire = @utf8.decode(plain) catch { _ => return Err(StateCollision) }
      guard @run_host.read_client_effect_source_capture_prefix(checkpoint, wire)
        is Ok((captures, _)) else {
        return Err(StateCollision)
      }
      if self.remove_checkpoint_source_captures(
          write,
          checkpoint,
          captures[:],
          crypto,
          key,
          added => fund_review(6L * bytes + added),
          false,
          None,
          [],
        )
        is Err(issue) {
        return Err(issue)
      }
    }
    match
      remove_terminal_effect_ciphertext(
        write,
        table,
        holding,
        prefix + ":" + holding,
        row,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
fn Store::retire_terminal_effect_capture_parts(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  holding : String,
  header : @sqlite.NativeJournalHeader,
  semantic : String,
  digest : String,
  crypto : @signature.Library,
  key : Bytes,
  fund : (PrivateEvidenceCustodyConstruction) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  let read = write.read_access()
  let row = match
    read.read_exact_body_extent("effect_capture_custody", holding, header) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  guard row.revision == 0L &&
    self.decode_effect_capture_parts(row.body) is Ok(Some(parts)) &&
    private_evidence_envelope_construction(
      parts.reference.bytes.to_int64(),
      self.private_record_evidence_extent(),
    )
    is Some(layout) &&
    fund(effect_capture_parts_construction(layout, parts.reference.bytes)) else {
    return Err(RecoveryRequired)
  }
  parts
  .read(read, holding)
  .bind(envelope => {
    match
      self.open_record_evidence(
        crypto, key, "effect_capture", semantic, envelope,
      ) {
      Ok(plaintext) if @sha.hex(plaintext) == digest =>
        parts.retire_in_transaction(write, holding, row, envelope, None)
      Ok(_) => Err(StateCollision)
      Err(issue) => Err(issue)
    }
  })
}

///|
fn remove_terminal_effect_ciphertext(
  write : @sqlite.NativeStoreWrite,
  evidence_namespace : String,
  key : String,
  reservation_key : String,
  row : @sqlite.NativeJournalValue,
) -> Result[Unit, NativePublicationStoreIssue] {
  let reserved_bytes = row.body.length().to_int64()
  let capacity_namespace = "publication_payload"
  match write.read_access().read_capacity(capacity_namespace, reservation_key) {
    Ok(value) if value.reserved_bytes == reserved_bytes &&
      value.reserved_objects == 1L => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  match
    write.remove_exact_with_body_extent(
      evidence_namespace,
      key,
      row.revision,
      row.body,
      reserved_bytes,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Database(issue))
  }
  match
    write.release_capacity_in_transaction(
      capacity_namespace, reservation_key, reserved_bytes, 1L,
    ) {
    Ok(true) => Ok(())
    Ok(false) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}
