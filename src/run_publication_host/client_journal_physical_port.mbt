///|
/// Namespace and exact key selected by the Common Journal.
#derive(Eq, Hash)
pub(all) struct ClientJournalPhysicalKey {
  namespace_name : String
  key : String
}

///|
/// A point request or the original strict next key in namespace order.
pub(all) enum ClientJournalPhysicalReadTarget {
  ReadKey(ClientJournalPhysicalKey)
  ReadAfter(ClientJournalPhysicalKey)
}

///|
/// One physical CAS row selected by the Common operation.
pub(all) struct ClientJournalPhysicalMutation {
  target : ClientJournalPhysicalKey
  expected_revision : Int64?
  body : Bytes
}

///|
/// Immutable contracts and response bodies can share exact saved bytes.
/// A conflicting insert may retain the original at revision zero.
pub fn ClientJournalPhysicalMutation::retains_exact_original(
  self : Self,
) -> Bool {
  self.expected_revision is None &&
  (
    self.target.namespace_name ==
    @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE ||
    self.target.namespace_name == "client_effect_response_bytes"
  )
}

///|
pub fn ClientJournalPhysicalMutation::successor_revision(self : Self) -> Int64 {
  self.expected_revision.unwrap_or(-1L) + 1L
}

///|
/// Stage the selected rows in the caller's existing Write. An insert conflict
/// can retain an immutable original only after the same Write confirms its
/// complete bytes. A physical refusal never triggers that observation.
pub fn[E] stage_client_journal_mutations(
  mutations : FixedArray[ClientJournalPhysicalMutation],
  stage : (ClientJournalPhysicalMutation) -> Result[Bool, E],
  match_exact : (ClientJournalPhysicalExactRow) -> Result[Bool, E],
  conflict : E,
) -> Result[Unit, E] {
  for mutation in mutations {
    match stage(mutation) {
      Ok(true) => ()
      Ok(false) if mutation.retains_exact_original() => {
        let original : ClientJournalPhysicalExactRow = {
          namespace_name: mutation.target.namespace_name,
          row: { key: mutation.target.key, revision: 0L, body: mutation.body, },
        }
        match match_exact(original) {
          Ok(true) => ()
          Ok(false) => return Err(conflict)
          Err(issue) => return Err(issue)
        }
      }
      Ok(false) => return Err(conflict)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// Physical application of the original offered mutation. A retained row
/// means the physical owner observed exact bytes and left them unchanged.
/// Neither result is a COMMIT acknowledgement.
pub(all) enum ClientJournalPhysicalStagedMutation {
  AppliedMutation(Int64)
  RetainedExactMutation(Int64)
}

///|
/// Header-only observation. The key is material for a later exact copy.
#derive(Eq)
pub(all) struct ClientJournalPhysicalHeader {
  key : String
  revision : Int64
  body_bytes : Int64
}

///|
pub(all) struct ClientJournalPhysicalBodyTarget {
  key : ClientJournalPhysicalKey
  max_body_bytes : Int64
}

///|
/// Exact raw comparison selected from an earlier original observation.
pub(all) struct ClientJournalPhysicalExactRow {
  namespace_name : String
  row : ClientJournalPhysicalRow
}

///|
/// A counted row advances to the revision selected by its operation.
pub(all) struct ClientJournalPhysicalExactReplacement {
  original : ClientJournalPhysicalExactRow
  revision : Int64
  body : Bytes
}

///|
/// The exact guards and changes offered in one original Journal write.
/// Describing a plan supplies neither a transaction nor a commit observation.
pub(all) struct ClientJournalPhysicalWritePlan {
  guards : FixedArray[ClientJournalPhysicalExactRow]
  mutations : FixedArray[ClientJournalPhysicalMutation]
  exact_replacement : ClientJournalPhysicalExactReplacement?
}

///|
/// Apply the selected guards and rows inside the backend's single Write.
/// The backend owns the original transaction and reports its outcome.
pub fn[E] ClientJournalPhysicalWritePlan::stage(
  self : Self,
  check_guards : (FixedArray[ClientJournalPhysicalExactRow]) -> Result[Unit, E],
  replace : (ClientJournalPhysicalExactReplacement) -> Result[Unit, E],
  mutate : (ClientJournalPhysicalMutation) -> Result[Bool, E],
  match_exact : (ClientJournalPhysicalExactRow) -> Result[Bool, E],
  conflict : E,
) -> Result[Unit, E] {
  check_guards(self.guards)
  .bind(_ => {
    match self.exact_replacement {
      Some(replacement) => replace(replacement)
      None => Ok(())
    }
  })
  .bind(_ => {
    stage_client_journal_mutations(
      self.mutations,
      mutate,
      match_exact,
      conflict,
    )
  })
}

///|
/// Confirm the exact successor of a staged Write inside its same-attempt Read.
pub fn ClientJournalPhysicalWritePlan::matches_successor(
  self : Self,
  matches : (String, String, Int64, Bytes) -> Bool,
) -> Bool {
  match self.exact_replacement {
    Some({ original, revision, body, }) =>
      if !matches(original.namespace_name, original.row.key, revision, body) {
        return false
      }
    None => if self.mutations.is_empty() { return false }
  }
  self.mutations.all(mutation => {
    matches(
      mutation.target.namespace_name,
      mutation.target.key,
      mutation.successor_revision(),
      mutation.body,
    )
  })
}

///|
/// Confirm the committed successor and the guards that the Write left intact.
/// A guard advanced by its own exact replacement or CAS is checked at the
/// successor revision. Stage still checks every original guard before writing.
pub fn ClientJournalPhysicalWritePlan::matches_committed_state(
  self : Self,
  matches : (String, String, Int64, Bytes) -> Bool,
) -> Bool {
  self.guards.all(guard_row => {
    let { namespace_name, row, } = guard_row
    if self.exact_replacement is Some(change) &&
      change.original.namespace_name == namespace_name &&
      change.original.row.key == row.key &&
      change.original.row.revision == row.revision &&
      change.original.row.body == row.body {
      return true
    }
    self.mutations.any(change => {
      change.target.namespace_name == namespace_name &&
      change.target.key == row.key &&
      change.expected_revision == Some(row.revision)
    }) ||
    matches(namespace_name, row.key, row.revision, row.body)
  }) &&
  self.matches_successor(matches)
}

///|
/// One ordered group of mutually known targets in the same original read.
/// Guards, if present, compare complete original bytes and revision before
/// any target body is returned. The byte cap includes the response envelope.
pub(all) struct ClientJournalPhysicalBodyBatch {
  exact : FixedArray[ClientJournalPhysicalExactRow]
  targets : FixedArray[ClientJournalPhysicalBodyTarget]
  max_response_bytes : Int64
}

///|
/// The successful observations and an optional first row refusal form one
/// prefix in target order. No suffix is returned after that refusal. A full
/// successful response includes every target, including each confirmed miss.
/// An outer failure has no certified ordered observation. On a short
/// response or changed guard, only the separately funded control returns.
pub(all) enum ClientJournalPhysicalBodyBatchResult[E] {
  BodyRows(FixedArray[Result[ClientJournalPhysicalRow?, E]])
  ResponseTooSmall(Int64)
  ExactRowsChanged
  BodyWindowUnfunded
}

///|
/// A prepaid transfer may lend each body as part of its first point
/// observation. The provider must also have room in the original Read.
pub(all) enum ClientJournalPhysicalBodyTransfer {
  ObserveBodyGeometry
  PrepaidBodyWindow
}

///|
/// Select a prepaid pair only when the complete upper bound fits. A
/// provider can decline prepayment before observing any target if the
/// remaining physical Read budget is smaller.
pub fn[E] read_client_journal_physical_body_window(
  batch : ClientJournalPhysicalBodyBatch,
  read : (ClientJournalPhysicalBodyBatch, ClientJournalPhysicalBodyTransfer) -> Result[
    ClientJournalPhysicalBodyBatchResult[E],
    E,
  ],
) -> Result[ClientJournalPhysicalBodyBatchResult[E], E] {
  if batch.exact.is_empty() && batch.targets is [first, second] {
    let first_bytes = first.max_body_bytes
    let second_bytes = second.max_body_bytes
    let key_bytes = @utf8.encode(first.key.key).length().to_int64() +
      @utf8.encode(second.key.key).length().to_int64()
    if first_bytes >= 0L &&
      second_bytes >= 0L &&
      second_bytes <= 9223372036854775807L - first_bytes &&
      client_journal_physical_body_response_extent(
        2,
        key_bytes,
        first_bytes + second_bytes,
      )
      is Some(required) &&
      required <= batch.max_response_bytes {
      match read(batch, PrepaidBodyWindow) {
        Ok(BodyWindowUnfunded) => ()
        observed => return observed
      }
    }
  }
  read(batch, ObserveBodyGeometry)
}

///|
/// These fields select existing installed physical schema images.
pub(all) enum ClientJournalPhysicalSchema {
  SubmittedNameSchema
  RunDefinitionSchema
  ReadEvidenceSchema
}

///|
#derive(Eq)
pub(all) struct ClientJournalPhysicalCapacity {
  reserved_bytes : Int64
  reserved_objects : Int64
}

///|
/// A bounded census of material already present in one physical namespace.
#derive(Eq)
pub(all) struct ClientJournalPhysicalInventory {
  rows : Int64
  body_bytes : Int64
}

///|
pub(all) enum ClientJournalPhysicalCapacityScope {
  SharedNamespace
  PerKey
}

///|
#derive(Eq)
pub(all) enum ClientJournalPhysicalTransactionStep {
  BeginDeferred
  BeginImmediate
  Commit
  Rollback
}

///|
#derive(Eq)
pub(all) enum ClientJournalPhysicalTransactionState {
  ActiveTransaction
  NoActiveTransaction
}

///|
/// Physical reply to the actual SQL step before returning to its caller.
/// Confirmed can coexist with a failed scope return. Lost supplies no code.
#derive(Eq)
pub(all) enum ClientJournalPhysicalTransactionReply {
  StepNotIssued
  StepRejected(Int32, Int32) // physical primary and extended result codes
  StepReplyLost
  StepConfirmed
}

///|
pub(all) struct ClientJournalPhysicalTransactionFailure[E] {
  reply : ClientJournalPhysicalTransactionReply
  cause : E
}

///|
/// Connection state is sampled on the same physical step entry when reached.
pub(all) struct ClientJournalPhysicalTransactionObservation[E] {
  result : Result[Unit, ClientJournalPhysicalTransactionFailure[E]]
  state : Result[ClientJournalPhysicalTransactionState, E]?
}

///|
pub(all) enum ClientJournalPhysicalClock {
  UnixMilliseconds
  MonotonicMilliseconds
}

///|
/// Module-retained physical operations. Each function takes the existing
/// adapter handle explicitly. The adapter runs under the original physical
/// scope and owns actual stop/return; Common selects each key, bound and
/// transition. None in a read result means observed absence. A missing
/// batch supplier grants no fallback.
pub(all) struct ClientJournalPhysicalPort[Store, Mark, E] {
  observe_read_stamp : (Store) -> Result[Mark, E]
  read_row : (Store, ClientJournalPhysicalReadTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ]
  observe_header : (Store, ClientJournalPhysicalReadTarget) -> Result[
    ClientJournalPhysicalHeader?,
    E,
  ]
  read_exact_body : (
    Store,
    ClientJournalPhysicalReadTarget,
    ClientJournalPhysicalHeader,
  ) -> Result[ClientJournalPhysicalRow, E]
  read_body_batch : ((Store, ClientJournalPhysicalBodyBatch) -> Result[
    ClientJournalPhysicalBodyBatchResult[E],
    E,
  ])?
  match_exact_rows : ((Store, FixedArray[ClientJournalPhysicalExactRow]) -> Result[
    Bool,
    E,
  ])?
  insert : (Store, ClientJournalPhysicalKey, Bytes) -> Result[Int64, E]
  compare_exchange : (Store, ClientJournalPhysicalKey, Int64, Bytes) -> Result[
    Int64,
    E,
  ]
  remove_exact : (Store, ClientJournalPhysicalKey, Int64, Bytes) -> Result[
    Unit,
    E,
  ]
  capacity_usage : (Store, String) -> Result[ClientJournalPhysicalCapacity, E]
  read_capacity : (Store, ClientJournalPhysicalKey) -> Result[
    ClientJournalPhysicalCapacity,
    E,
  ]
  reserve_capacity : (
    Store,
    ClientJournalPhysicalKey,
    ClientJournalPhysicalCapacity,
    ClientJournalPhysicalCapacity,
  ) -> Result[Bool, E]
  release_exact_capacity : (
    Store,
    ClientJournalPhysicalKey,
    ClientJournalPhysicalCapacity,
  ) -> Result[Bool, E]
  grow_capacity : (
    Store,
    ClientJournalPhysicalCapacityScope,
    ClientJournalPhysicalKey,
    ClientJournalPhysicalCapacity,
    ClientJournalPhysicalCapacity,
    ClientJournalPhysicalCapacity,
  ) -> Result[Unit, E]
  transaction_step : (Store, ClientJournalPhysicalTransactionStep) -> ClientJournalPhysicalTransactionObservation[
    E,
  ]
  transaction_fenced : (Store) -> Result[Bool, E]
  fence_transactions : (Store) -> Unit
  find_run_definition_key : (Store, String) -> Result[String?, E]
  observe_evidence_usage : (Store, String, ClientJournalPhysicalInventory) -> Result[
    ClientJournalPhysicalInventory,
    E,
  ]
  read_schema : (Store, ClientJournalPhysicalSchema) -> Result[Int32, E]
  install_schema : (Store, ClientJournalPhysicalSchema, Int64) -> Result[
    Unit,
    E,
  ]
  clock : (Store, ClientJournalPhysicalClock) -> Result[Int64, E]
  random_bytes : (Store, Int32) -> Result[Bytes, E]
}

///|
/// The Node transport uses two unsigned 32-bit words, low word first. Signed
/// fields use the same two's-complement bits as Native and Wasm i64.
#derive(Eq, Debug)
pub(all) struct ClientJournalPhysicalWord64 {
  low : UInt32
  high : UInt32
}

///|
pub fn client_journal_physical_split_word64(
  bits : UInt64,
) -> ClientJournalPhysicalWord64 {
  { low: bits.to_uint(), high: (bits >> 32).to_uint(), }
}

///|
pub fn client_journal_physical_join_word64(
  words : ClientJournalPhysicalWord64,
) -> UInt64 {
  words.low.to_uint64() | (words.high.to_uint64() << 32)
}

///|
/// Byte widths of the fixed response control and one positional slot.
/// Adapters use the same geometry for pre-copy admission.
pub fn client_journal_physical_body_response_layout() -> (Int64, Int64) {
  (16L, 32L)
}

///|
/// Extent of one exact physical body response. The fixed control has a tag,
/// returned count and extent. Each observed position has ordinal, status,
/// revision, key extent and body extent. Present rows append their UTF-8 key
/// and original BLOB; absence and refusal contribute the fixed slot only.
pub fn client_journal_physical_body_response_extent(
  positions : Int32,
  key_bytes : Int64,
  body_bytes : Int64,
) -> Int64? {
  if positions < 0 ||
    key_bytes < 0L ||
    body_bytes < 0L ||
    (positions == 0 && (key_bytes != 0L || body_bytes != 0L)) {
    return None
  }
  let (control, position) = client_journal_physical_body_response_layout()
  let fixed = control + position * positions.to_int64()
  let remaining = 9223372036854775807L - fixed
  if key_bytes > remaining || body_bytes > remaining - key_bytes {
    None
  } else {
    Some(fixed + key_bytes + body_bytes)
  }
}
