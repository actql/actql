///|
// Optional diagnostics only. The absence of a recorder does not supply any
// observation or participate in a currentness or durability decision.
priv struct HostTimingObserver {
  begin : (Int32) -> Unit
  end : (Int32) -> Unit
  count : (Int32) -> Unit
  amount : (Int32, Int64) -> Unit
  acceptance_enabled : () -> Bool
  acceptance_identity : (Int32, Int32, String) -> Unit
  acceptance_incomplete : () -> Unit
  counter : (Int32) -> Int64
  file_capacity : (@resources.Ledger, Int32, Int32, Int64, Int64, Int64, Int64) -> Unit
  file_work : (Int32) -> Unit
  file_compute_enabled : () -> Bool
  model_dependency_failure : (Int32, Int32) -> Unit
  model_confirmation : (Int32, String, Int32) -> Unit
  save_header_barrier : () -> Unit
}

///|
fn native_timing_begin(tag : Int32) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.begin)(tag)
  }
}

///|
fn native_timing_end(tag : Int32) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.end)(tag)
  }
}

///|
fn native_timing_count(tag : Int32) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.count)(tag)
  }
}

///|
fn native_timing_amount(tag : Int32, amount : Int64) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.amount)(tag, amount)
  }
}

///|
fn native_acceptance_enabled() -> Bool {
  host_timing_observer is Some(observer) && (observer.acceptance_enabled)()
}

///|
fn native_acceptance_identity(
  tag : Int32,
  ordinal : Int32,
  identity : String,
) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.acceptance_identity)(tag, ordinal, identity)
  }
}

///|
fn native_acceptance_incomplete() -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.acceptance_incomplete)()
  }
}

///|
fn native_timing_counter_value(tag : Int32) -> Int64 {
  guard host_timing_observer is Some(observer) else { return -1L }
  (observer.counter)(tag)
}

///|
fn native_file_capacity_observation(
  ledger : @resources.Ledger,
  kind : Int32,
  serial : Int32,
  requested : Int64,
  capacity : Int64,
  limit : Int64,
  reserved : Int64,
) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.file_capacity)(
      ledger, kind, serial, requested, capacity, limit, reserved,
    )
  }
}

///|
fn native_file_work_observe(stage : Int32) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.file_work)(stage)
  }
}

///|
fn native_file_compute_observation_enabled() -> Bool {
  host_timing_observer is Some(observer) && (observer.file_compute_enabled)()
}

///|
fn observe_whole_file_compute() -> Unit {
  native_file_work_observe(1)
}

///|
fn observe_whole_set_compute() -> Unit {
  native_file_work_observe(2)
}

///|
fn native_model_dependency_failure(stage : Int32, reason : Int32) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.model_dependency_failure)(stage, reason)
  }
}

///|
fn native_model_confirmation_observation(
  kind : Int32,
  wire : String,
  length : Int32,
) -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.model_confirmation)(kind, wire, length)
  }
}

///|
fn native_save_header_race_barrier() -> Unit {
  if host_timing_observer is Some(observer) {
    (observer.save_header_barrier)()
  }
}
