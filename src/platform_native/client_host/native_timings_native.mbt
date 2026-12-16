///|
// Diagnostics remain separate from currentness, physical return and durable
// acknowledgment. Counts describe these selected Native call sites only.
extern "C" fn native_timing_begin_ffi(tag : Int32) -> Unit = "actql_native_timing_begin"

///|
extern "C" fn native_timing_end_ffi(tag : Int32) -> Unit = "actql_native_timing_end"

///|
extern "C" fn native_timing_count_ffi(tag : Int32) -> Unit = "actql_native_timing_count"

///|
extern "C" fn native_timing_amount_ffi(tag : Int32, amount : Int64) -> Unit = "actql_native_timing_amount"

///|
extern "C" fn native_acceptance_enabled_ffi() -> Bool = "actql_native_acceptance_enabled"

///|
#borrow(identity)
extern "C" fn native_acceptance_identity_raw(
  tag : Int32,
  ordinal : Int32,
  identity : String,
  length : Int32,
) -> Unit = "actql_native_acceptance_identity"

///|
extern "C" fn native_acceptance_incomplete_ffi() -> Unit = "actql_native_acceptance_incomplete"

///|
// Read-only diagnostic snapshot; -1 is unavailable, never zero work or current.
extern "C" fn native_timing_counter_value_ffi(tag : Int32) -> Int64 = "actql_native_timing_counter_value"

///|
// Lexical original File Work scope. This borrowed identity never leaves the
// private recorder, never becomes a root, and is cleared by the caller defer.
#borrow(ledger)
extern "C" fn native_file_capacity_observation_ffi(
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
extern "C" fn native_file_work_observe_ffi(stage : Int32) -> Unit = "actql_native_file_work_observe"

///|
extern "C" fn native_file_compute_observation_enabled_ffi() -> Bool = "actql_native_file_compute_observation_enabled"

///|
let host_timing_observer : HostTimingObserver? = Some({
  begin: native_timing_begin_ffi,
  end: native_timing_end_ffi,
  count: native_timing_count_ffi,
  amount: native_timing_amount_ffi,
  acceptance_enabled: native_acceptance_enabled_ffi,
  acceptance_identity: (tag, ordinal, identity) => {
    native_acceptance_identity_raw(tag, ordinal, identity, identity.length())
  },
  acceptance_incomplete: native_acceptance_incomplete_ffi,
  counter: native_timing_counter_value_ffi,
  file_capacity: native_file_capacity_observation_ffi,
  file_work: native_file_work_observe_ffi,
  file_compute_enabled: native_file_compute_observation_enabled_ffi,
  model_dependency_failure: native_model_dependency_failure_ffi,
  model_confirmation: native_model_confirmation_observation_ffi,
  save_header_barrier: native_save_header_race_barrier_ffi,
})

///|
extern "C" fn native_model_dependency_failure_ffi(
  stage : Int32,
  reason : Int32,
) -> Unit = "actql_native_model_dependency_failure"

///|
#borrow(wire)
extern "C" fn native_model_confirmation_observation_ffi(
  kind : Int32,
  wire : String,
  length : Int32,
) -> Unit = "actql_native_model_confirmation_observation"

///|
extern "C" fn native_save_header_race_barrier_ffi() -> Unit = "actql_native_save_header_race_barrier"
