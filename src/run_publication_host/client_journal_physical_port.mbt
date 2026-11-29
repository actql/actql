///|
/// Namespace and exact key selected by the Common Journal.
pub(all) struct ClientJournalPhysicalKey {
  namespace_name : String
  key : String
} derive(Eq)

///|
/// A point request or the original strict next key in namespace order.
pub(all) enum ClientJournalPhysicalReadTarget {
  ReadKey(ClientJournalPhysicalKey)
  ReadAfter(ClientJournalPhysicalKey)
}

///|
/// Header-only observation. The key is material for a later exact copy.
pub(all) struct ClientJournalPhysicalHeader {
  key : String
  revision : Int64
  body_bytes : Int64
} derive(Eq)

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
/// One ordered group of mutually known targets in the same original read.
/// Guards, if present, compare complete original bytes and revision before
/// any target body is returned. The byte cap includes the response envelope.
pub(all) struct ClientJournalPhysicalBodyBatch {
  exact : Array[ClientJournalPhysicalExactRow]
  targets : Array[ClientJournalPhysicalBodyTarget]
  max_response_bytes : Int64
}

///|
/// Per-target outcomes are positional. An outer failure has no certified
/// ordered observation. An insufficient response contains geometry alone.
pub(all) enum ClientJournalPhysicalBodyBatchResult[E] {
  BodyRows(Array[Result[ClientJournalPhysicalRow?, E]])
  ResponseTooSmall(Int64)
  ExactRowsChanged
}

///|
/// These fields select existing installed physical schema images.
pub(all) enum ClientJournalPhysicalSchema {
  SubmittedNameSchema
  RunDefinitionSchema
  ReadEvidenceSchema
}

///|
pub(all) struct ClientJournalPhysicalCapacity {
  reserved_bytes : Int64
  reserved_objects : Int64
} derive(Eq)

///|
/// A bounded census of material already present in one physical namespace.
pub(all) struct ClientJournalPhysicalInventory {
  rows : Int64
  body_bytes : Int64
} derive(Eq)

///|
pub(all) enum ClientJournalPhysicalCapacityScope {
  SharedNamespace
  PerKey
}

///|
pub(all) enum ClientJournalPhysicalTransactionStep {
  BeginDeferred
  BeginImmediate
  Commit
  Rollback
} derive(Eq)

///|
pub(all) enum ClientJournalPhysicalTransactionState {
  ActiveTransaction
  NoActiveTransaction
} derive(Eq)

///|
/// Physical reply to the actual SQL step before returning to its caller.
/// Confirmed can coexist with a failed scope return. Lost supplies no code.
pub(all) enum ClientJournalPhysicalTransactionReply {
  StepNotIssued
  StepRejected(Int, Int) // physical primary and extended result codes
  StepReplyLost
  StepConfirmed
} derive(Eq)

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
pub(all) struct ClientJournalPhysicalPort[Store, E] {
  observe_read_stamp : (Store) -> Result[ClientJournalPhysicalReadStamp, E]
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
  match_exact_rows : ((Store, Array[ClientJournalPhysicalExactRow]) -> Result[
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
  read_schema : (Store, ClientJournalPhysicalSchema) -> Result[Int, E]
  install_schema : (Store, ClientJournalPhysicalSchema, Int64) -> Result[
    Unit,
    E,
  ]
  clock : (Store, ClientJournalPhysicalClock) -> Result[Int64, E]
  random_bytes : (Store, Int) -> Result[Bytes, E]
}

///|
/// The Node transport uses two unsigned 32-bit words, low word first. Signed
/// fields use the same two's-complement bits as Native and Wasm i64.
pub(all) struct ClientJournalPhysicalWord64 {
  low : UInt
  high : UInt
} derive(Eq, Debug)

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
