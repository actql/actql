///|
#external
pub type NodeProcessExit

///|
#export_name("processLifetime")
pub fn process_lifetime() -> @physical.ProcessLifetime[NodeProcessExit] {
  @physical.ProcessLifetime::new()
}

///|
#export_name("processBeginStop")
pub fn process_begin_stop(
  lifetime : @physical.ProcessLifetime[NodeProcessExit],
) -> Bool {
  lifetime.begin_stop()
}

///|
#export_name("processStopping")
pub fn process_stopping(
  lifetime : @physical.ProcessLifetime[NodeProcessExit],
) -> Bool {
  lifetime.stopping()
}

///|
#export_name("processAcknowledgeExit")
pub fn process_acknowledge_exit(
  lifetime : @physical.ProcessLifetime[NodeProcessExit],
  exit : NodeProcessExit,
) -> Bool {
  lifetime.acknowledge_exit(exit)
}

///|
extern "js" fn process_exit_unobserved() -> NodeProcessExit = "() => undefined"

///|
#export_name("processObservedExit")
pub fn process_observed_exit(
  lifetime : @physical.ProcessLifetime[NodeProcessExit],
) -> NodeProcessExit {
  lifetime.observed_exit().unwrap_or_else(process_exit_unobserved)
}

///|
#export_name("processSignal")
pub fn process_signal(
  lifetime : @physical.ProcessLifetime[NodeProcessExit],
  send : () -> Bool,
) -> Bool {
  lifetime.signal(send)
}

///|
/// The transport has one independently bounded sequence per direction.
struct ProcessRequestSequence {
  limit : Double
  mut issued : Double
}

///|
#export_name("processRequestSequence")
pub fn process_request_sequence(limit : Double) -> ProcessRequestSequence {
  { limit, issued: 0.0, }
}

///|
#export_name("processRequestCurrent")
pub fn process_request_current(count : ProcessRequestSequence) -> Double {
  count.issued
}

///|
/// A failed prepare or an interrupted request consumes no sequence.
#export_name("processRequestNext")
pub fn process_request_next(count : ProcessRequestSequence) -> Double {
  if count.issued >= count.limit {
    0.0
  } else {
    count.issued + 1.0
  }
}

///|
#export_name("processRecordRequest")
pub fn process_record_request(
  count : ProcessRequestSequence,
  number : Double,
) -> Bool {
  if number == 0.0 || number != process_request_next(count) {
    return false
  }
  count.issued = number
  true
}

///|
#external
pub type NodeSpawnedProcess

///|
/// The pre-spawn debit can itself synchronously notify cancellation. Its
/// return is neither a physical launch nor authority to ignore that change.
#export_name("processLaunchOnce")
pub fn process_launch_once(
  current : () -> Unit,
  record_attempt : () -> Unit,
  launch : () -> NodeSpawnedProcess,
) -> NodeSpawnedProcess {
  current()
  record_attempt()
  current()
  launch()
}
