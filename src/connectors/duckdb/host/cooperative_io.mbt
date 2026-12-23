///|
/// One physical operation on the connection installed by the Source. The
/// receiver admits fields even when a command has no rows.
pub type CooperativeSourceCommand = async (
  NativeSourceStatement,
  (String) -> Bool,
  (Int32, String) -> Bool,
) -> Bool noraise

///|
pub(all) enum CooperativeSourceOutcome[Issue] {
  Completed
  Declined
  Failed(Issue)
}

///|
/// The outcome and close observation belong to the same physical read.
pub(all) struct CooperativeSourceSettlement[Issue] {
  outcome : CooperativeSourceOutcome[Issue]
  closed : () -> Bool
}

///|
/// Created from the selected receiver limits, before the physical adapter
/// opens a session. This carries no authority or grant.
pub(all) struct CooperativePhysicalBounds {
  result : @duckdb.PhysicalResultLimits
  max_parameters : Int32
  max_sql_bytes : Int32
  transfer_bytes : Int64
}

///|
/// Meter the physical read against the original caller's reservation.
pub(all) struct CooperativeSourceAccounting {
  start : () -> Bool
  charge : (Int64) -> Bool
}

///|
/// After resolving the installed path, the physical driver checks the
/// supplied current authority immediately before opening the database.
pub type CooperativeSourceReader[Issue] = async (
  String,
  Int64,
  @duckdb.TransportColumnLimits,
  CooperativePhysicalBounds,
  async (CooperativeSourceCommand) -> Bool noraise,
  () -> Bool,
  CooperativeSourceAccounting,
) -> CooperativeSourceSettlement[Issue] noraise

///|
pub(all) enum CooperativeSourceTransportFailure {
  Observed(String?)
  ReplyUnavailable
}

///|
pub type CooperativeSourceRead = CooperativeSourceReader[
  CooperativeSourceTransportFailure,
]

///|
pub(all) struct CooperativeComputeObservation {
  completed : Bool
  stopped : Bool
  release : () -> Bool
  primary : String?
  rollback : String?
  cleanup : String?
}

///|
pub type CooperativeComputeCommand = async (
  String,
  Array[@duckdb.PhysicalParameter],
  Bool,
  (String) -> Bool,
  (Int32, String) -> Bool,
) -> Bool noraise

///|
pub type CooperativeComputeTransaction = async (
  async () -> Bool noraise,
  CooperativeComputeCommand,
  async () -> Bool noraise,
) -> Bool noraise

///|
/// One physical connection with its own stop observation. Only the common
/// task can admit the physical start, supply statements or admit their output.
pub type CooperativeCompute = async (
  Int64,
  @duckdb.TransportColumnLimits,
  CooperativePhysicalBounds,
  (Int64) -> Bool,
  CooperativeComputeTransaction,
  () -> Bool,
  () -> Bool,
) -> CooperativeComputeObservation noraise
