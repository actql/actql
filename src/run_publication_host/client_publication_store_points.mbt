///|
/// Select from the adopted Run's original Publication Read. The caller
/// supplies the selected address before borrowing the SQLite rows.
pub(all) enum ClientPublicationReadPlan {
  ReadPublicationIndex(String)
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
    ReadPublicationIndex(key) =>
      (
        @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
        key,
        @publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES.to_int64(),
        Some(0L),
      )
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
  read({ key: { namespace_name, key, }, max_body_bytes, }).bind(row => {
    match row {
      None => Ok(None)
      Some(row) if row.key == key &&
        row.body.length().to_int64() <= max_body_bytes &&
        (revision is None || revision == Some(row.revision)) =>
        Ok(Some(row.body))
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
