///|
pub fn[Issue] Store::observe_original_result_status(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  namespace_id : String,
  scope : String,
  run_definition_cid : String,
  name : String,
  at : String,
  limits : @publication.CommittedPublicationLimits,
  admit : (NativeCommittedResult) -> Result[Unit, Issue],
) -> Result[
  Result[(@publication.PublicationContract, String, String)?, Issue],
  NativePublicationStoreIssue,
] {
  self.with_borrowed_journal_write(write, write => {
    let read = write.read_access()
    let resolved = match
      self
      .prepare_combined_result_construction()
      .bind(_ => {
        self.with_canonical_publication_snapshot(() => {
          self.resolve_committed_result_in_scope(
            read,
            namespace_id,
            scope,
            run_definition_cid,
            name,
            limits.wire_bytes,
            limits.nodes,
            limits.depth,
          )
        })
      }) {
      Err(issue) => return Err(issue)
      Ok(None) => return Ok(Ok(None))
      Ok(Some(value)) => value
    }
    if admit(resolved) is Err(issue) {
      return Ok(Err(issue))
    }
    let schema = self.read_result_schema_in_scope(
      read,
      resolved.read.result_schema_cid,
    )
    schema
    .bind(schema => {
      if confirm_reclaimed_result_status(read, resolved, name, at) {
        return Ok(())
      }
      self.observe_publication_payload_facts_in_scope(
        read,
        [resolved.binding],
        [schema],
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
    })
    .bind(_ => {
      @publication.result_retention_clock_contract_cid(resolved.retention).map_err(issue => {
          DeliveryIssuance(issue)
        },
      )
    })
    .bind(clock => {
      self
      .observe_trusted_clock_in_scope(write, clock, at)
      .map(trusted_at => Ok(Some((resolved.retention, clock, trusted_at))))
    })
  })
}

///|
fn confirm_reclaimed_result_status(
  read : @sqlite.NativeStoreRead,
  original : NativeCommittedResult,
  name : String,
  at : String,
) -> Bool {
  // Keep the existing physical checks for live, missing or unresolved files.
  // Only the durably reclaimed original can now be described without a file.
  guard @publication.result_read_availability(
      original.result_manifest,
      name,
      original.retention,
      at,
    )
    is Ok("delete_due") &&
    @publication.project_public_index_read(original.public_index_entry)
    is Ok(index) &&
    load_record(read, original.read.material_generation_cid) is Ok(record) &&
    @payload.publication_payload_record_state(record) is Reclaimed else {
    return false
  }
  @run_host.committed_result_matches_payload_original(
    original.read,
    index.publication_attempt_cid,
    record,
  )
}

///|
/// Reobserve the same Store's original sealed generations and all binding
/// facts. This opens no payload stream, creates no attempt and grants no read
/// authority. Physical/capacity/cleanup responsibility stays with this Store.
/// No caller-selected authority CID can replace the Store's original authority.
pub fn Store::observe_publication_payload_facts(
  self : Store,
  bindings : Array[@publication.PublicationContract],
  binding_schema_wires : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.observe_publication_payload_facts_in_scope(
      store_read, bindings, binding_schema_wires, max_wire_bytes, max_nodes, max_depth,
    )
  })
}

///|
fn Store::observe_publication_payload_facts_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  bindings : Array[@publication.PublicationContract],
  binding_schema_wires : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  expected_attempt~ : String? = None,
  lease_current~ : (() -> Bool)? = None,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if bindings.length() != binding_schema_wires.length() {
    return Err(InvalidConfiguration)
  }
  for index, binding in bindings {
    let projected = match
      delivery_issuance(
        @publication.project_durable_result_binding_read(binding),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let info = match
      self.inspect_payload_in_scope(
        store_read,
        projected.material_generation_cid,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if expected_attempt is Some(attempt) {
      if info.publication_attempt_cid != attempt {
        return Err(StateCollision)
      }
      guard lease_current is Some(current) && current() else {
        return Err(RecoveryRequired)
      }
      match self.verify_recovered_payload_digest_in_scope(info, current) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    if !info.physical_digest.has_prefix("sha256:") {
      return Err(DigestMismatch)
    }
    let facts : @publication.DeliveryPayloadFacts = {
      store_authority_cid: self.authority_cid,
      material_generation_cid: info.material_generation_cid,
      logical_result_cid: info.logical_relation_cid,
      result_schema_cid: info.result_schema_cid,
      ordering_evidence_cid: info.ordering_evidence_cid,
      codec_contract_cid: info.durable_codec_cid,
      result_fields: projected.result_fields,
      result_schema_wire: binding_schema_wires[index],
      row_count: info.row_count,
      byte_count: info.generation.size,
      physical_sha256: info.physical_digest[7:].to_owned(),
    }
    match
      delivery_issuance(
        @publication.validate_durable_result_binding_facts(
          binding, facts, max_wire_bytes, max_nodes, max_depth,
        ),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
// Read the original sealed file without opening a Result delivery. Keep only
// one bounded chunk plus the hash, and preserve the exact child on refusal.
fn Store::verify_recovered_payload_digest_in_scope(
  self : Store,
  info : NativePublicationPayloadInfo,
  current : () -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  let reader = match
    self.root.open_reader_with_custody(info.object_name, info.generation) {
    Ok(value) => value
    Err(failure) =>
      return self.fail_payload_verification(
        Open(failure),
        Filesystem(failure.issue()),
      )
  }
  let hash = @sha.hasher()
  let chunk_bytes = Int64::min(16384L, Int64::max(1L, info.generation.size)).to_int()
  let mut consumed = 0L
  while true {
    if !current() {
      return self.fail_payload_verification(Reader(reader), RecoveryRequired)
    }
    let chunk = match reader.next(chunk_bytes) {
      Ok(value) => value
      Err(issue) =>
        return self.fail_payload_verification(Reader(reader), Filesystem(issue))
    }
    consumed += chunk.bytes.length().to_int64()
    if consumed > info.generation.size ||
      (!chunk.eof && chunk.bytes.length() == 0) {
      return self.fail_payload_verification(Reader(reader), DigestMismatch)
    }
    @sha.update(hash, chunk.bytes) catch {
      _ => return self.fail_payload_verification(Reader(reader), StateCollision)
    }
    if chunk.eof {
      break
    }
  }
  match reader.finish() {
    Ok(_) => ()
    Err(issue) =>
      return self.fail_payload_verification(Reader(reader), Filesystem(issue))
  }
  let digest = @sha.finish_hex(hash) catch { _ => return Err(StateCollision) }
  if consumed != info.generation.size ||
    info.physical_digest != "sha256:" + digest {
    return Err(DigestMismatch)
  }
  Ok(())
}

///|
fn Store::fail_payload_verification(
  self : Store,
  cleanup : NativePayloadVerificationCleanup,
  primary : NativePublicationStoreIssue,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.pending_payload_verification = Some(cleanup)
  match self.finish_payload_verification_cleanup() {
    Ok(_) => Err(primary)
    Err(issue) => Err(OperationCleanup(Some(primary), issue))
  }
}

///|
fn Store::finish_payload_verification_cleanup(
  self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  let result = match self.pending_payload_verification {
    None => return Ok(())
    Some(Open(failure)) => failure.retry_cleanup()
    Some(Reader(reader)) => reader.close()
  }
  match result {
    Ok(_) => {
      self.pending_payload_verification = None
      Ok(())
    }
    Err(issue) => Err(Filesystem(issue))
  }
}
