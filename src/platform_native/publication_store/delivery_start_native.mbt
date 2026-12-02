///|
/// One checked source packet destined for an actual Store, index and attempt.
struct NativePublicationFirstDeliveryEvidence {
  store : Store
  request_scope : String
  public_index_cid : String
  attempt_key : String
  authorization_cid : String
  ceiling_cid : String
  egress_cid : String
  maximum_scopes : Int64
  body : Bytes
}

///|
/// Bind the original client's evidence to this actual Store and selected
/// committed index. The caller still owns current Account/Run authorization.
pub fn Store::prepare_first_delivery_evidence(
  self : Store,
  request : @run_host.ClientRequestIdentity,
  public_index_cid : String,
  attempt_id : String,
  authorization : String,
  ceiling : String,
  egress : String,
  maximum_scopes : Int32,
) -> Result[NativePublicationFirstDeliveryEvidence, NativePublicationStoreIssue] {
  if !self.canonical_publication ||
    self.operation_original is None ||
    self.closed ||
    self.retiring ||
    attempt_id.is_empty() ||
    maximum_scopes <= 0 {
    return Err(InvalidConfiguration)
  }
  let request_wire = match
    @run_host.client_request_identity_record_wire(request) {
    Ok(wire) => wire
    Err(_) => return Err(StateCollision)
  }
  let body = match
    @run_host.encode_client_local_read_evidence_body(
      request_wire, authorization, ceiling, egress,
    ) {
    Ok(body) => body
    Err(@run_host.CapacityExceeded) => return Err(DeliveryLimit)
    Err(@run_host.Encoding) => return Err(StateCollision)
  }
  Ok({
    store: self,
    request_scope: @run_host.client_request_scope_cid(request),
    public_index_cid,
    attempt_key: @publication.delivery_attempt_storage_key(attempt_id),
    authorization_cid: "sha256:" + @sha.hex(@utf8.encode(authorization)),
    ceiling_cid: "sha256:" + @sha.hex(@utf8.encode(ceiling)),
    egress_cid: "sha256:" + @sha.hex(@utf8.encode(egress)),
    maximum_scopes: maximum_scopes.to_int64(),
    body,
  })
}

///|
fn Store::apply_first_delivery_metadata(
  self : Store,
  evidence : NativePublicationFirstDeliveryEvidence,
  grant : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  streaming : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Int64, NativePublicationStoreIssue] {
  let db = self.database
  let attempt_key = evidence.attempt_key
  let pointer = @publication.publication_store_contract_pointer(attempt)
  match
    db.read_with_body_limit(
      @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
      attempt_key,
      71L,
    ) {
    Ok(row) if row.revision == 0L && row.body == pointer =>
      return Err(ExistingDeliveryAttempt)
    Ok(_) => return Err(StateCollision)
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Database(issue))
  }
  let evidence_namespace = @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE
  match db.read_header(evidence_namespace, attempt_key) {
    Ok(_) => return Err(StateCollision)
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Database(issue))
  }
  let limits = @run_host.client_publication_read_evidence_limits()
  let reservation = match
    @run_host.prepare_client_publication_read_evidence_reservation(
      evidence.request_scope,
      evidence.maximum_scopes,
      evidence.body.length().to_int64(),
      (scope, limit) => {
        db
        .publication_read_evidence_scope_usage(
          scope,
          limit.rows,
          limit.body_bytes,
        )
        .map(usage => {
          let (rows, body_bytes) = usage
          @run_host.ClientJournalPhysicalInventory::{ rows, body_bytes, }
        })
      },
    ) {
    Ok(Some(value)) => value
    Ok(None) | Err(@sqlite.CapacityExceeded) => return Err(DeliveryLimit)
    Err(issue) => return Err(Database(issue))
  }
  match
    db.reserve_capacity_in_transaction(
      reservation.key.namespace_name,
      reservation.key.key,
      reservation.amount.reserved_bytes,
      reservation.amount.reserved_objects,
      reservation.maximum.reserved_bytes,
      reservation.maximum.reserved_objects,
    ) {
    Ok(fresh) if fresh == reservation.insert_required => ()
    Ok(_) => return Err(StateCollision)
    Err(@sqlite.CapacityExceeded) => return Err(DeliveryLimit)
    Err(issue) => return Err(Database(issue))
  }
  let usage_key = @publication.publication_contract_identity(grant)
  let (previous_revision, previous_wire) = match
    db.read_with_body_limit(
      @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
      usage_key,
      limits.body_bytes,
    ) {
    Ok(row) if row.revision >= 0L && row.revision < 9223372036854775807L => {
      let wire = @utf8.decode(row.body) catch {
        _ => return Err(StateCollision)
      }
      (Some(row.revision), Some(wire))
    }
    Ok(_) => return Err(StateCollision)
    Err(@sqlite.NotFound) => (None, None)
    Err(issue) => return Err(Database(issue))
  }
  let usage = match
    @publication.prepare_delivery_grant_usage_claim(
      grant, previous_wire, attempt, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(DeliveryGrantUsage(issue))
  }
  if !@publication.delivery_grant_usage_claim_is_new(usage) {
    return Err(DeliveryAttemptUnresolved)
  }
  for
    ordinal, (namespace_name, key, preceding, body) in @publication.publication_store_first_delivery_mutations(
      (attempt_key, evidence.body),
      grant,
      attempt,
      streaming,
      previous_revision,
      usage,
    ) {
    let written = match preceding {
      Some(previous) => db.compare_exchange(namespace_name, key, previous, body)
      None => db.insert(namespace_name, key, body)
    }
    let revision = @publication.publication_store_first_delivery_revision(
      ordinal, 0L, previous_revision,
    )
    match written {
      Ok(actual) if actual == revision => ()
      Ok(_) | Err(@sqlite.Collision) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  Ok(0L)
}

///|
fn Store::commit_first_delivery_metadata(
  self : Store,
  evidence : NativePublicationFirstDeliveryEvidence,
  index : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  attempt_id : String,
  attempt : @publication.PublicationContract,
  streaming : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Int64, NativePublicationStoreIssue] {
  if !self.canonical_publication ||
    !physical_equal(self, evidence.store) ||
    self.operation_original is None ||
    !self.operation_body_active ||
    evidence.attempt_key !=
    @publication.delivery_attempt_storage_key(attempt_id) ||
    evidence.public_index_cid !=
    @publication.publication_contract_identity(index) ||
    !@publication.result_read_grant_matches_evidence(
      grant,
      evidence.authorization_cid,
      evidence.ceiling_cid,
      evidence.egress_cid,
    ) {
    return Err(StateCollision)
  }
  match self.require_original_publication_database_file() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // The same bounded database admits every read and mutation. A new payload
  // reader cannot be acquired before this original COMMIT is acknowledged.
  let db = self.database
  match db.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Database(issue.issue))
  }
  self.invalidate_publication_read_generation()
  let applied = self
    .require_indexed_delivery_available(index)
    .bind(_ => {
      require_committed_publication(
        self, index, max_wire_bytes, max_nodes, max_depth,
      )
    })
    .bind(_ => {
      self.apply_first_delivery_metadata(
        evidence, grant, attempt, streaming, max_wire_bytes, max_nodes, max_depth,
      )
    })
  let revision = match applied {
    Ok(value) => value
    Err(primary) =>
      return match db.rollback_journal_write() {
        Ok(_) => Err(primary)
        Err(stop) =>
          Err(
            OperationCleanup(
              Some(primary),
              Database(native_payload_stop_issue(stop)),
            ),
          )
      }
  }
  db
  .commit_journal_write()
  .map(_ => revision)
  .map_err(issue => DeliveryStartCommit(issue))
}

///|
priv struct NativeDeliveryEvidenceFact {
  scope : String
  point : @run_host.ClientJournalPointFact
}

///|
fn Store::read_delivery_evidence_in_snapshot(
  self : Store,
  scope : String,
  key : String,
  maximum : Int64,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let namespace_name = @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE
  let limits = @run_host.client_publication_read_evidence_limits()
  match self.database.read_capacity(namespace_name, scope) {
    Ok(usage) if usage.reserved_bytes == limits.body_bytes &&
      usage.reserved_objects == 1L => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  match self.database.read_with_body_limit(namespace_name, key, maximum) {
    Ok(row) if row.revision == 0L && !row.body.is_empty() => Ok(row.body)
    Ok(_) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
/// Observe the exact original evidence and its reservation in one Read of
/// this Store. Historical File recovery still needs the original body itself.
pub fn Store::read_first_delivery_evidence(
  self : Store,
  request : @run_host.ClientRequestIdentity,
  attempt_id : String,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard self.canonical_publication &&
    self.operation_original is Some(_) &&
    !attempt_id.is_empty() else {
    return Err(InvalidConfiguration)
  }
  let scope = @run_host.client_request_scope_cid(request)
  let key = @publication.delivery_attempt_storage_key(attempt_id)
  let maximum = @run_host.client_publication_read_evidence_limits().body_bytes
  self.with_original_read(false, false, () => {
    self.with_canonical_publication_snapshot(() => {
      self.read_delivery_evidence_in_snapshot(scope, key, maximum)
    })
  })
}

///|
/// Confirm a current delivery's original evidence. Cached bytes are checked
/// only against the same scope, key and first physical mark of a new Read.
pub fn Store::confirm_first_delivery_evidence(
  self : Store,
  request : @run_host.ClientRequestIdentity,
  attempt_id : String,
  expected : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  let maximum = @run_host.client_publication_read_evidence_limits().body_bytes
  guard self.canonical_publication &&
    self.operation_original is Some(original) &&
    !attempt_id.is_empty() &&
    !expected.is_empty() &&
    expected.length().to_int64() <= maximum else {
    return Err(InvalidConfiguration)
  }
  let observed = self.with_original_read(false, false, () => {
    // Fund the point/key and first-mark/return carriers before constructing
    // them. This fixed working demand retains no additional body on a hit.
    let controls = @execution.preparation_representation_cost({
      record_headers: 17L,
      reference_slots: 36L,
      scalar_words: 24L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
    let block = @sqlite.publication_construction_block_bound(8, 0, 0)
    match
      original.prepare_publication_construction(
        controls,
        Int64::max(controls, block),
        block,
        false,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Database(issue))
    }
    self.with_canonical_publication_snapshot(() => {
      self.confirm_delivery_evidence_in_snapshot(
        original,
        @run_host.client_request_scope_cid(request),
        @publication.delivery_attempt_storage_key(attempt_id),
        expected,
      )
    })
  })
  match observed {
    Ok(fact) => {
      // Do not hand the point across a failed SQLite stop or Store return.
      self.delivery_evidence_fact = fact
      Ok(())
    }
    Err(issue) => {
      self.invalidate_publication_read_generation()
      Err(issue)
    }
  }
}

///|
fn Store::confirm_delivery_evidence_in_snapshot(
  self : Store,
  original : @sqlite.NativeStoreOperationOriginal,
  scope : String,
  attempt_key : String,
  expected : Bytes,
) -> Result[NativeDeliveryEvidenceFact?, NativePublicationStoreIssue] {
  let observed = match self.observe_publication_read_stamp() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key : @run_host.ClientJournalPhysicalKey = {
    namespace_name: @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
    key: attempt_key,
  }
  let extent = expected.length().to_int64()
  if observed is Some(stamp) &&
    self.delivery_evidence_fact is Some(prior) &&
    prior.scope == scope {
    let kept : Result[
      @run_host.ClientJournalPointFactLookup,
      NativePublicationStoreIssue,
    ] = prior.point.lookup(stamp, key, size => {
      if size == extent {
        Ok(())
      } else {
        Err(StateCollision)
      }
    })
    match kept {
      Ok(@run_host.PointObserved(Some(row))) if row.revision == 0L &&
        row.body == expected => return Ok(Some(prior))
      Ok(@run_host.PointUnobserved) => ()
      Ok(_) => return Err(StateCollision)
      Err(issue) => return Err(issue)
    }
  }
  self.delivery_evidence_fact = None
  // Allow at most one retained matched body per Store. A new generation can
  // reuse the already-funded slot. The physical copy and MoonBit copy overlap
  // only on a miss. The current expected packet supplies their exact ceiling.
  let retained = if observed is Some(_) {
    @execution.preparation_representation_cost({
      record_headers: 6L,
      reference_slots: 9L,
      scalar_words: 4L,
      owned_utf16_units: 0L,
      owned_wire_bytes: extent,
    }).unwrap()
  } else {
    0L
  }
  let extra = Int64::max(0L, retained - self.delivery_evidence_retained_bytes)
  let copy_peak = @execution.preparation_representation_cost({
    record_headers: 8L,
    reference_slots: 16L,
    scalar_words: 12L,
    owned_utf16_units: 0L,
    owned_wire_bytes: extent * 2L,
  }).unwrap()
  let block = @sqlite.publication_construction_block_bound(
    8,
    0,
    expected.length(),
  )
  match
    original.prepare_publication_construction(
      extra,
      Int64::max(extra + copy_peak, block),
      block,
      extra > 0L,
    ) {
    Ok(_) => self.delivery_evidence_retained_bytes += extra
    Err(issue) => return Err(Database(issue))
  }
  match self.read_delivery_evidence_in_snapshot(scope, attempt_key, extent) {
    Ok(body) if body == expected => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(issue)
  }
  guard observed is Some(stamp) else { return Ok(None) }
  let checked : Result[
    @run_host.ClientJournalPhysicalRow?,
    NativePublicationStoreIssue,
  ] = Ok(Some({ key: attempt_key, revision: 0L, body: expected, }))
  Ok(
    @run_host.retain_client_journal_point_fact(
      stamp,
      @run_host.ReadKey(key),
      checked,
    ).map(point => { scope, point, }),
  )
}
