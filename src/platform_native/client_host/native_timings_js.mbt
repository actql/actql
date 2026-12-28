///|
// The JavaScript Host has no native timing recorder.
fn native_timing_begin(_tag : Int32) -> Unit {
  ()
}

///|
fn native_timing_end(_tag : Int32) -> Unit {
  ()
}

///|
fn native_timing_count(_tag : Int32) -> Unit {
  ()
}

///|
fn native_timing_amount(_tag : Int32, _amount : Int64) -> Unit {
  ()
}

///|
fn native_acceptance_enabled() -> Bool {
  false
}

///|
fn native_acceptance_identity(
  _tag : Int32,
  _ordinal : Int32,
  _identity : String,
) -> Unit {
  ()
}

///|
fn native_acceptance_incomplete() -> Unit {
  ()
}

///|
fn native_timing_counter_value(_tag : Int32) -> Int64 {
  -1L
}

///|
fn native_file_capacity_observation(
  _ledger : @resources.Ledger,
  _kind : Int32,
  _serial : Int32,
  _requested : Int64,
  _capacity : Int64,
  _limit : Int64,
  _reserved : Int64,
) -> Unit {
  ()
}

///|
fn native_file_work_observe(_stage : Int32) -> Unit {
  ()
}

///|
fn native_file_compute_observation_enabled() -> Bool {
  false
}

///|
fn native_model_dependency_failure(_stage : Int32, _reason : Int32) -> Unit {
  ()
}

///|
fn native_model_confirmation_observation(
  _kind : Int32,
  _wire : String,
  _length : Int32,
) -> Unit {
  ()
}

///|
fn native_save_header_race_barrier() -> Unit {
  ()
}

///|
extern "js" fn project_file_source_failure_enabled() -> Bool =
  #| () => typeof projectFileSourceFailure === "function"

///|
extern "js" fn emit_project_file_source_failure(wire : String) -> Unit =
  #| wire => { if (typeof projectFileSourceFailure === "function") projectFileSourceFailure(wire); }
