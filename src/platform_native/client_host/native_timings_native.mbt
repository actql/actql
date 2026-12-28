///|
// Diagnostics remain separate from currentness, physical return and durable
// acknowledgment. Counts describe these selected Native call sites only.
extern "C" fn native_timing_begin(tag : Int32) -> Unit = "actql_native_timing_begin"

///|
extern "C" fn native_timing_end(tag : Int32) -> Unit = "actql_native_timing_end"

///|
extern "C" fn native_timing_count(tag : Int32) -> Unit = "actql_native_timing_count"

///|
extern "C" fn native_timing_amount(tag : Int32, amount : Int64) -> Unit = "actql_native_timing_amount"

///|
extern "C" fn native_acceptance_enabled() -> Bool = "actql_native_acceptance_enabled"

///|
#borrow(identity)
extern "C" fn native_acceptance_identity_raw(
  tag : Int32,
  ordinal : Int32,
  identity : String,
  length : Int32,
) -> Unit = "actql_native_acceptance_identity"

///|
extern "C" fn native_acceptance_incomplete() -> Unit = "actql_native_acceptance_incomplete"

///|
// Read-only diagnostic snapshot; -1 is unavailable, never zero work or current.
extern "C" fn native_timing_counter_value(tag : Int32) -> Int64 = "actql_native_timing_counter_value"

///|
// Lexical original File Work scope. This borrowed identity never leaves the
// private recorder, never becomes a root, and is cleared by the caller defer.
#borrow(ledger)
extern "C" fn native_file_capacity_observation(
  ledger : @resources.Ledger,
  kind : Int32,
  serial : Int32,
  requested : Int64,
  capacity : Int64,
  limit : Int64,
  reserved : Int64,
) -> Unit = "actql_resource_capacity_observation"

///|
// Installed acceptance synchronization for the actual Work and bridge.
// No condition or ACK from this recorder participates in the decision.
extern "C" fn native_file_work_observe(stage : Int32) -> Unit = "actql_native_file_work_observe"

///|
extern "C" fn native_file_compute_observation_enabled() -> Bool = "actql_native_file_compute_observation_enabled"

///|
fn native_acceptance_identity(
  tag : Int32,
  ordinal : Int32,
  identity : String,
) -> Unit {
  native_acceptance_identity_raw(tag, ordinal, identity, identity.length())
}

///|
extern "C" fn native_model_dependency_failure(
  stage : Int32,
  reason : Int32,
) -> Unit = "actql_native_model_dependency_failure"

///|
#borrow(wire)
extern "C" fn native_model_confirmation_observation(
  kind : Int32,
  wire : String,
  length : Int32,
) -> Unit = "actql_native_model_confirmation_observation"

///|
extern "C" fn native_save_header_race_barrier() -> Unit = "actql_native_save_header_race_barrier"

///|
extern "C" fn project_file_source_failure_enabled() -> Bool = "actql_project_file_source_failure_enabled"

///|
#borrow(wire)
extern "C" fn emit_project_file_source_failure_bytes(
  wire : Bytes,
  size : Int32,
) -> Unit = "actql_project_file_source_failure_emit"

///|
fn emit_project_file_source_failure(wire : String) -> Unit {
  let bytes = @utf8.encode(wire)
  emit_project_file_source_failure_bytes(bytes, bytes.length())
}
