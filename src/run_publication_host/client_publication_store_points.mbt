///|
/// Select from the adopted Run's original Publication Read. The caller
/// supplies the selected address before borrowing the SQLite rows.
pub(all) enum ClientPublicationReadPlan {
  ReadPublicationHead(String, Int64)
  ReadPublicationContract(String, Int64, Int64?)
  ReadPublicationSchema(String, Int64, Int64?)
  ReadPublicationAttemptPointer(String)
}

///|
/// The physical owner executes the point and returns its original custody.
/// Common selects the namespace, byte ceiling and required row revision.
pub fn[E] read_client_publication_store_body(
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  plan : ClientPublicationReadPlan,
  changed : E,
) -> Result[Bytes?, E] {
  let (namespace_name, key, max_body_bytes, revision) = match plan {
    ReadPublicationHead(key, limit) =>
      (@publication.PUBLICATION_STORE_INDEX_NAMESPACE, key, limit, Some(0L))
    ReadPublicationContract(key, limit, revision) =>
      (@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, key, limit, revision)
    ReadPublicationSchema(key, limit, revision) =>
      (@publication.PUBLICATION_STORE_SCHEMA_NAMESPACE, key, limit, revision)
    ReadPublicationAttemptPointer(attempt_id) =>
      (
        @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
        @publication.delivery_attempt_storage_key(attempt_id),
        @publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES.to_int64(),
        Some(0L),
      )
  }
  read_client_publication_store_row(
    read,
    { key: { namespace_name, key, }, max_body_bytes, },
    revision,
    changed,
  ).map(row => row.map(row => row.body))
}

///|
pub fn[E] read_client_publication_store_row(
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  target : ClientJournalPhysicalBodyTarget,
  revision : Int64?,
  changed : E,
) -> Result[ClientJournalPhysicalRow?, E] {
  read(target).bind(row => {
    match row {
      None => Ok(None)
      Some(row) if row.key == target.key.key &&
        row.body.length().to_int64() <= target.max_body_bytes &&
        (revision is None || revision == Some(row.revision)) => Ok(Some(row))
      Some(_) => Err(changed)
    }
  })
}

///|
/// Historical lookup follows the original attempt pointer, without issuing
/// a grant or assuming that a missing pointer can start a new attempt.
pub fn[E] read_client_publication_attempt_pointer(
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  attempt_id : String,
  changed : E,
) -> Result[String?, E] {
  read_client_publication_store_body(
    read,
    ReadPublicationAttemptPointer(attempt_id),
    changed,
  ).bind(body => {
    match body {
      None => Ok(None)
      Some(bytes) =>
        match @publication.admit_publication_store_contract_pointer(bytes) {
          Some(cid) => Ok(Some(cid))
          None => Err(changed)
        }
    }
  })
}

///|
pub fn[E] read_client_publication_store_wire(
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  plan : ClientPublicationReadPlan,
  changed : E,
) -> Result[String?, E] {
  read_client_publication_store_body(read, plan, changed).bind(body => {
    match body {
      None => Ok(None)
      Some(body) =>
        try @utf8.decode(body) catch {
          _ => Err(changed)
        } noraise {
          wire => Ok(Some(wire))
        }
    }
  })
}

///|
/// The cancellation writer observes the same committed index in its Journal
/// transaction. The point port is already bound to that Journal, so the
/// observation does not acquire the payload Store or accept candidate rows.
pub fn[E] observe_client_combined_publication_commit(
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  limits : @publication.CommittedPublicationLimits,
  max_record_bytes : Int32,
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  changed : E,
) -> Result[Bool, E] {
  guard @publication.publication_index_scope_storage_key(
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(key) else {
    return Err(changed)
  }
  read_client_publication_store_body(
    read,
    ReadPublicationHead(
      key,
      Int32::min(limits.wire_bytes, max_record_bytes).to_int64(),
    ),
    changed,
  ).bind(body => {
    guard body is Some(bytes) else { return Ok(false) }
    guard @publication.decode_committed_publication_head(bytes, limits)
      is Ok(head) else {
      return Err(changed)
    }
    let identity = head.index_cid()
    read_client_publication_store_wire(
      read,
      ReadPublicationContract(identity, max_record_bytes.to_int64(), None),
      changed,
    ).bind(wire => {
      guard wire is Some(wire) &&
        @publication.admit_stored_publication_contract(
          "public_index_entry", identity, wire, max_record_bytes, max_record_bytes,
          64,
        )
        is Ok(Some(index)) &&
        @publication.publication_index_storage_key(
          index,
          limits.wire_bytes,
          limits.nodes,
          limits.depth,
        )
        is Ok(actual) &&
        actual == key else {
        return Err(changed)
      }
      Ok(true)
    })
  })
}
