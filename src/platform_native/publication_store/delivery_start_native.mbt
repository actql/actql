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
fn apply_first_delivery_metadata(
  store_write : @sqlite.NativeStoreWrite,
  evidence : NativePublicationFirstDeliveryEvidence,
  grant : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  streaming : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Int64, NativePublicationStoreIssue] {
  let attempt_key = evidence.attempt_key
  let pointer = @publication.publication_store_contract_pointer(attempt)
  let retained = match
    store_write
    .read_access()
    .read_with_body_limit(
      @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
      attempt_key,
      71L,
    ) {
    Ok(row) => Some(row)
    Err(@sqlite.NotFound) => None
    Err(issue) => return Err(Database(issue))
  }
  match
    @publication.select_delivery_start(@publication.ReadStart(retained), row => {
      row.revision == 0L && row.body == pointer
    }) {
    @publication.FreshStart => ()
    @publication.ExistingStart => return Err(ExistingDeliveryAttempt)
    @publication.ConflictingStart => return Err(StateCollision)
  }
  let evidence_namespace = @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE
  match store_write.read_access().read_header(evidence_namespace, attempt_key) {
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
        store_write
        .read_access()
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
    store_write.reserve_capacity_in_transaction(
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
  let previous = match
    store_write
    .read_access()
    .read_with_body_limit(
      @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
      usage_key,
      limits.body_bytes,
    ) {
    Ok(row) => Some((row.revision, row.body))
    Err(@sqlite.NotFound) => None
    Err(issue) => return Err(Database(issue))
  }
  let (previous_revision, usage) = match
    @publication.prepare_first_delivery_grant_use(
      grant, attempt, previous, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(
      @publication.InvalidGrantUseRevision
      | @publication.InvalidGrantUseEncoding,
    ) => return Err(StateCollision)
    Err(@publication.PreviouslyClaimedGrantUse) =>
      return Err(DeliveryAttemptUnresolved)
    Err(@publication.GrantUseRefused(issue)) =>
      return Err(DeliveryGrantUsage(issue))
  }
  @publication.stage_publication_store_first_delivery(
    (attempt_key, evidence.body),
    grant,
    attempt,
    streaming,
    (previous_revision, usage),
    (table, key, preceding, body) => {
      let written = match preceding {
        Some(previous) =>
          store_write.compare_exchange(table, key, previous, body)
        None => store_write.insert(table, key, body)
      }
      written.map_err(issue => {
        match issue {
          @sqlite.Collision => StateCollision
          _ => Database(issue)
        }
      })
    },
    StateCollision,
  ).map(_ => 0L)
}

///|
fn Store::commit_first_delivery_metadata(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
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
    .require_indexed_delivery_available(store_write.read_access(), index)
    .bind(_ => {
      require_committed_publication(
        store_write.read_access(),
        self,
        index,
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
    })
    .bind(_ => {
      apply_first_delivery_metadata(
        store_write, evidence, grant, attempt, streaming, max_wire_bytes, max_nodes,
        max_depth,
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
fn read_delivery_evidence_in_snapshot(
  store_read : @sqlite.NativeStoreRead,
  scope : String,
  key : String,
  maximum : Int64,
) -> Result[Bytes, NativePublicationStoreIssue] {
  let namespace_name = @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE
  let limits = @run_host.client_publication_read_evidence_limits()
  match store_read.read_capacity(namespace_name, scope) {
    Ok(usage) if usage.reserved_bytes == limits.body_bytes &&
      usage.reserved_objects == 1L => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  match store_read.read_with_body_limit(namespace_name, key, maximum) {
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
  self.with_read(store_read => {
    self.with_canonical_publication_snapshot(() => {
      read_delivery_evidence_in_snapshot(store_read, scope, key, maximum)
    })
  })
}
