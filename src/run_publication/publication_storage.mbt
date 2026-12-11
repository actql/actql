///|
pub const PUBLICATION_STORE_SCHEMA_NAMESPACE : String = "result_schema"

///|
pub const PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE : String = "delivery_attempt"

///|
pub const PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE : String = "delivery_record_head"

///|
pub const PUBLICATION_STORE_GRANT_USAGE_NAMESPACE : String = "result_read_grant_usage"

///|
pub const PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE : String = "client_local_read_evidence"

///|
/// Exact Store pointer from an already admitted contract. The contract
/// itself is stored under its CID in the publication contract namespace.
pub fn publication_store_contract_pointer(
  contract : PublicationContract,
) -> Bytes {
  @utf8.encode(contract.identity)
}

///|
/// The original no-overwrite index entry, encoded exactly as the existing
/// scoped point and its admitted index contract's CID pointer.
pub fn publication_store_index_row(
  index : PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(String, Bytes), PublicationCommitIssuanceIssue] {
  publication_index_storage_key(index, max_wire_bytes, max_nodes, max_depth).map(key => {
      (key, publication_store_contract_pointer(index))
    },
  )
}

///|
pub fn admit_publication_store_contract_pointer(body : Bytes) -> String? {
  if body.length() != PUBLICATION_STORE_CONTRACT_POINTER_BYTES {
    return None
  }
  let identity = @utf8.decode(body) catch { _ => return None }
  if valid_contract_cid(identity) {
    Some(identity)
  } else {
    None
  }
}

///|
/// The shared format uses the same point key derivation for attempt
/// membership and the immutable evidence in that attempt's write group.
/// The issued egress and Grant CIDs retain their own preimages.
pub fn delivery_attempt_storage_key(attempt_id : String) -> String {
  @sha.hex(@utf8.encode(attempt_id))
}

///|
/// Project the exact first-delivery inserts and grant-use CAS in write order.
/// The caller retains the original evidence and grant-use observation.
/// These rows supply data only, before a physical write or ACK.
pub fn publication_store_first_delivery_mutations(
  evidence : (String, Bytes),
  grant : PublicationContract,
  attempt : PublicationContract,
  streaming : PublicationContract,
  usage_predecessor : Int64?,
  usage : DeliveryGrantUsageClaim,
) -> Array[(String, String, Int64?, Bytes)] {
  let (attempt_key, evidence_body) = evidence
  let attempt_cid = publication_contract_identity(attempt)
  let grant_cid = publication_contract_identity(grant)
  let streaming_body = @utf8.encode(publication_contract_json(streaming))
  [
    (
      PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      attempt_key,
      None,
      evidence_body,
    ),
    (
      PUBLICATION_STORE_CONTRACT_NAMESPACE,
      grant_cid,
      None,
      @utf8.encode(publication_contract_json(grant)),
    ),
    (
      PUBLICATION_STORE_CONTRACT_NAMESPACE,
      attempt_cid,
      None,
      @utf8.encode(publication_contract_json(attempt)),
    ),
    (
      PUBLICATION_STORE_CONTRACT_NAMESPACE,
      publication_contract_identity(streaming),
      None,
      streaming_body,
    ),
    (
      PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
      attempt_key,
      None,
      publication_store_contract_pointer(attempt),
    ),
    (
      PUBLICATION_STORE_GRANT_USAGE_NAMESPACE,
      grant_cid,
      usage_predecessor,
      @utf8.encode(delivery_grant_usage_claim_wire(usage)),
    ),
    (
      PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
      attempt_cid,
      None,
      streaming_body,
    ),
  ]
}

///|
/// Expected stored generations in the seven-row first-delivery group. The
/// evidence may be an exact retained row. The admitted grant-use predecessor
/// already excludes overflow. Observers still check the actual body and ACK.
pub fn publication_store_first_delivery_revision(
  position : Int32,
  evidence_revision : Int64,
  usage_predecessor : Int64?,
) -> Int64 {
  match position {
    0 => evidence_revision
    5 => usage_predecessor.map(revision => revision + 1L).unwrap_or(0L)
    _ => 0L
  }
}

///|
/// Stage one fresh delivery on the already-entered Write. Only the physical
/// outcome after this offer can acknowledge the delivery.
pub fn[E] stage_publication_store_first_delivery(
  evidence : (String, Bytes),
  grant : PublicationContract,
  attempt : PublicationContract,
  streaming : PublicationContract,
  usage : (Int64?, DeliveryGrantUsageClaim),
  write : (String, String, Int64?, Bytes) -> Result[Int64, E],
  changed : E,
) -> Result[Unit, E] {
  let (preceding, claim) = usage
  for
    ordinal, (table, key, revision, body) in publication_store_first_delivery_mutations(
      evidence, grant, attempt, streaming, preceding, claim,
    ) {
    match write(table, key, revision, body) {
      Ok(actual) if actual ==
        publication_store_first_delivery_revision(ordinal, 0L, preceding) => ()
      Ok(_) => return Err(changed)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// Exact terminal offer for one original streaming Attempt. The handles are
/// retained across a lost response. Only a physical commit or an independent
/// observation can establish that the offer reached durable storage.
pub struct PublicationStoreTerminalProposal {
  head_key : String
  priv streaming : PublicationContract
  record : PublicationContract
  receipt : PublicationContract?
}

///|
pub fn publication_store_terminal_proposal(
  attempt : PublicationContract,
  streaming : PublicationContract,
  record : PublicationContract,
  receipt : PublicationContract?,
) -> PublicationStoreTerminalProposal {
  { head_key: attempt.identity, streaming, record, receipt, }
}

///|
pub fn PublicationStoreTerminalProposal::streaming_head(
  self : PublicationStoreTerminalProposal,
) -> (String, Int64, Bytes) {
  (self.head_key, 0L, @utf8.encode(publication_contract_json(self.streaming)))
}

///|
/// Use the already measured canonical wire for the point-read byte bound.
pub fn PublicationStoreTerminalProposal::streaming_head_bytes(
  self : PublicationStoreTerminalProposal,
) -> Int32 {
  match self.streaming.wire_usage {
    Some((bytes, _, _)) => bytes
    None => @utf8.encode(publication_contract_json(self.streaming)).length()
  }
}

///|
fn PublicationStoreTerminalProposal::contracts(
  self : PublicationStoreTerminalProposal,
) -> Array[PublicationContract] {
  match self.receipt {
    Some(receipt) => [receipt, self.record]
    None => [self.record]
  }
}

///|
pub fn PublicationStoreTerminalProposal::contract_keys(
  self : PublicationStoreTerminalProposal,
) -> Array[String] {
  self.contracts().map(contract => contract.identity)
}

///|
fn publication_store_same_terminal_contract(
  expected : PublicationContract,
  actual : PublicationContract,
) -> Bool {
  expected.identity == actual.identity && expected.wire == actual.wire
}

///|
pub fn PublicationStoreTerminalProposal::matches(
  self : PublicationStoreTerminalProposal,
  record : PublicationContract,
  receipt : PublicationContract?,
) -> Bool {
  publication_store_same_terminal_contract(self.record, record) &&
  (match (self.receipt, receipt) {
    (None, None) => true
    (Some(expected), Some(actual)) =>
      publication_store_same_terminal_contract(expected, actual)
    _ => false
  })
}

///|
/// Immutable contract inserts precede the exact head CAS. Both the immutable
/// terminal record and the new head use the same canonical body.
pub fn PublicationStoreTerminalProposal::mutations(
  self : PublicationStoreTerminalProposal,
) -> Array[(String, String, Int64?, Bytes)] {
  let rows = self
    .contracts()
    .map(contract => {
      (
        PUBLICATION_STORE_CONTRACT_NAMESPACE,
        contract.identity,
        (None : Int64?),
        @utf8.encode(publication_contract_json(contract)),
      )
    })
  let (_, _, _, body) = rows[rows.length() - 1]
  rows.push(
    (PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE, self.head_key, Some(0L), body),
  )
  rows
}

///|
pub(all) enum PublicationTerminalStorageMismatch {
  MissingHead
  ChangedHead
  MissingContract
  ChangedContract
}

///|
/// Confirm the exact successor and immutable receipt/record in one original
/// read. A head already observed in that same read can be reused.
pub fn[E] PublicationStoreTerminalProposal::observe_successor(
  self : Self,
  read : (String, String, Int64) -> Result[(Int64, Bytes)?, E],
  refusal : (PublicationTerminalStorageMismatch) -> E,
  observed_head~ : (Int64, Bytes)? = None,
) -> Result[Int64, E] {
  let rows = self.mutations()
  let (namespace_name, key, previous, body) = rows.pop().unwrap()
  let successor = previous.unwrap() + 1L
  let head = match observed_head {
    Some(_) => observed_head
    None =>
      match read(namespace_name, key, body.length().to_int64()) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  match head {
    Some((revision, saved)) if revision == successor && saved == body => ()
    Some(_) => return Err(refusal(ChangedHead))
    None => return Err(refusal(MissingHead))
  }
  for (namespace_name, key, _, body) in rows {
    match read(namespace_name, key, body.length().to_int64()) {
      Ok(Some((0L, saved))) if saved == body => ()
      Ok(Some(_)) => return Err(refusal(ChangedContract))
      Ok(None) => return Err(refusal(MissingContract))
      Err(issue) => return Err(issue)
    }
  }
  Ok(successor)
}

///|
/// Original publication material selected for a single ordered physical write.
/// The host consumes key and wire without reconstructing a contract.
pub(all) enum PublicationStoreWindowKind {
  ContractWire
  ResultSchemaWire
  ScopeIndexPointer
}

///|
pub fn PublicationStoreWindowKind::namespace_name(self : Self) -> String {
  match self {
    ContractWire => PUBLICATION_STORE_CONTRACT_NAMESPACE
    ResultSchemaWire => PUBLICATION_STORE_SCHEMA_NAMESPACE
    ScopeIndexPointer => PUBLICATION_STORE_INDEX_NAMESPACE
  }
}

///|
pub(all) struct PublicationStoreWindowRow {
  kind : PublicationStoreWindowKind
  key : String
  wire : String
  wire_bytes : Int32
}

///|
pub const PUBLICATION_STORE_WINDOW_TARGET_BYTES : Int32 = 65536

///|
pub const PUBLICATION_STORE_MAX_WINDOW_BYTES : Int32 = 1048704

///|
/// Measure the exact UTF-8 extent before a transfer loan can copy a row.
pub fn publication_store_window_row(
  kind : PublicationStoreWindowKind,
  key : String,
  wire : String,
) -> PublicationStoreWindowRow? {
  let key_bytes = if kind is ScopeIndexPointer { 64 } else { 71 }
  guard @scalar.utf8_length_within(key, key_bytes) is Some(key_bytes_actual) &&
    key_bytes_actual == key_bytes &&
    @scalar.utf8_length_within(wire, 1048576) is Some(wire_bytes) &&
    wire_bytes > 0 else {
    return None
  }
  Some({ kind, key, wire, wire_bytes, })
}

///|
pub fn publication_store_window_row_extent(
  row : PublicationStoreWindowRow,
) -> Int32 {
  12 + (if row.kind is ScopeIndexPointer { 64 } else { 71 }) + row.wire_bytes
}

///|
/// Borrow a bounded prefix in publication order from the same finished view.
/// An individually large row is the only member of its window. If a suffix
/// material cannot be measured, the earlier prefix still reaches the writer
/// first and the next advance reports the original refusal.
pub fn PublicationCommitPreparation::view_store_contract_window(
  owner : PublicationCommitPreparation,
  view : PublicationCommitReadView,
  start : Int32,
  max_rows : Int32,
) -> Result[(Array[PublicationStoreWindowRow], Int32), PublicationCommitIssue] {
  let count = match owner.view_count(view) {
    Ok(count) => count
    Err(issue) => return Err(issue)
  }
  guard start >= 0 && start < count && max_rows >= 1 && max_rows <= 16 else {
    return Err(CommitEncoding)
  }
  let rows : Array[PublicationStoreWindowRow] = []
  let mut extent = 8
  for ordinal in start..<(start + Int32::min(count - start, max_rows)) {
    let entry = match owner.view_contract(view, ordinal) {
      Ok(entry) => entry
      Err(issue) => return Err(issue)
    }
    guard publication_store_window_row(
        ContractWire,
        entry.identity,
        publication_contract_json(entry),
      )
      is Some(row) else {
      if rows.is_empty() {
        return Err(CommitEncoding)
      }
      break
    }
    let bytes = publication_store_window_row_extent(row)
    if !rows.is_empty() &&
      bytes > PUBLICATION_STORE_WINDOW_TARGET_BYTES - extent {
      break
    }
    rows.push(row)
    extent += bytes
  }
  Ok((rows, extent))
}
