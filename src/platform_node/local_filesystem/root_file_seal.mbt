///|
#external
pub type NodePayloadFileLoan

///|
extern "js" fn NodePayloadFileLoan::descriptor_stat(
  self : Self,
) -> NodeBorrowedFileStat = "self => self.descriptorStat()"

///|
extern "js" fn NodePayloadFileLoan::staging_stat(
  self : Self,
) -> NodeBorrowedFileStat = "self => self.stagingStat()"

///|
extern "js" fn NodePayloadFileLoan::final_stat(
  self : Self,
) -> NodeBorrowedFileStat = "self => self.finalStat()"

///|
extern "js" fn NodePayloadFileLoan::stop_stat(
  self : Self,
) -> NodeBorrowedFileStat = "self => self.stopStat()"

///|
extern "js" fn NodePayloadFileLoan::written(self : Self) -> Int64 = "self => self.written"

///|
extern "js" fn NodePayloadFileLoan::sync_file(self : Self) -> Int32 = "self => self.syncFile()"

///|
extern "js" fn NodePayloadFileLoan::sync_source(self : Self) -> Int32 = "self => self.syncSource()"

///|
extern "js" fn NodePayloadFileLoan::sync_target(self : Self) -> Int32 = "self => self.syncTarget()"

///|
extern "js" fn NodePayloadFileLoan::link(self : Self) -> Int32 = "self => self.linkOnce()"

///|
extern "js" fn NodePayloadFileLoan::unlink(self : Self) -> Int32 = "self => self.unlinkOnce()"

///|
extern "js" fn NodePayloadFileLoan::record_attempt(self : Self) -> Unit = "self => self.recordAttempt()"

///|
extern "js" fn NodePayloadFileLoan::record_stage_name(self : Self) -> Unit = "self => self.recordStageName()"

///|
extern "js" fn NodePayloadFileLoan::record_staged(self : Self) -> Unit = "self => self.recordStaged()"

///|
extern "js" fn NodePayloadFileLoan::record_stop(self : Self) -> Unit = "self => self.recordStop()"

///|
extern "js" fn NodePayloadFileLoan::recheck(self : Self) -> Int32 = "self => self.recheck()"

///|
extern "js" fn NodeBorrowedFileStat::permissions(self : Self) -> Int32 = "self => self.permissions"

///|
extern "js" fn NodeBorrowedFileStat::owner(self : Self) -> UInt32 = "self => self.owner"

///|
extern "js" fn node_effective_uid() -> UInt32 = "() => process.geteuid()"

///|
extern "js" fn NodeBorrowedFileStat::modified_seconds(self : Self) -> Int64 = "self => self.modifiedSeconds"

///|
extern "js" fn NodeBorrowedFileStat::modified_nanos(self : Self) -> Int64 = "self => self.modifiedNanos"

///|
extern "js" fn NodeBorrowedFileStat::changed_seconds(self : Self) -> Int64 = "self => self.changedSeconds"

///|
extern "js" fn NodeBorrowedFileStat::changed_nanos(self : Self) -> Int64 = "self => self.changedNanos"

///|
fn node_payload_matches(
  expected : NodeBorrowedFileStat,
  current : NodeBorrowedFileStat,
  check_ctime~ : Bool = false,
) -> Bool {
  guard node_stat_generation(expected) is Ok(original) &&
    node_stat_generation(current) is Ok(observed) else {
    return false
  }
  current.mode() == 0x8000 &&
  expected.mode() == current.mode() &&
  current.linked() &&
  current.owner() == node_effective_uid() &&
  (current.permissions() & 0x3f) == 0 &&
  original == observed &&
  current.modified_seconds() == expected.modified_seconds() &&
  current.modified_nanos() == expected.modified_nanos() &&
  (
    !check_ctime ||
    (
      current.changed_seconds() == expected.changed_seconds() &&
      current.changed_nanos() == expected.changed_nanos()
    )
  )
}

///|
fn node_payload_link(loan : NodePayloadFileLoan) -> Result[Unit, String] {
  let errno = loan.link()
  if errno == 0 {
    Ok(())
  } else if errno == node_filesystem_errno("EEXIST") {
    Err("LocalFileDestinationExists")
  } else {
    Err("LocalFilePublishFailed")
  }
}

///|
fn node_payload_step(confirmed : Bool) -> Result[Unit, String] {
  if confirmed {
    Ok(())
  } else {
    Err("LocalFilePublishDurabilityUnknown")
  }
}

///|
fn node_payload_result(result : Result[Unit, String]) -> String {
  match result {
    Ok(_) => ""
    Err(code) => code
  }
}

///|
#export_name("clientStageNodePayloadFile")
pub fn client_stage_node_payload_file(loan : NodePayloadFileLoan) -> String {
  let initial = loan.descriptor_stat()
  guard node_stat_generation(initial) is Ok(physical) && physical.size == 0L else {
    return "LocalFileOriginalChanged"
  }
  loan.record_attempt()
  node_payload_result(
    @file_seal.adopt_staging_name(
      () => node_payload_link(loan),
      () => {
        node_payload_step(
          node_payload_matches(initial, loan.final_stat()) &&
          node_payload_matches(initial, loan.staging_stat()) &&
          loan.sync_target() == 0 &&
          loan.sync_source() == 0,
        )
      },
      () => {
        node_payload_step(
          node_payload_matches(initial, loan.staging_stat()) &&
          loan.unlink() == 0,
        ).map(_ => loan.record_stage_name())
      },
      // The admitted Node owner retains the attempted name for its original
      // cleanup. A refusal does not supply a new unlink acknowledgement.
      () => (),
      () => {
        node_payload_step(loan.sync_source() == 0 && loan.recheck() == 0).map(_ => {
          loan.record_staged()
        })
      },
    ),
  )
}

///|
#export_name("clientStopNodePayloadFile")
pub fn client_stop_node_payload_file(loan : NodePayloadFileLoan) -> String {
  if loan.sync_file() != 0 {
    return "LocalFileSyncFailed"
  }
  if loan.recheck() != 0 {
    return "LocalFileOriginalChanged"
  }
  let stopped = loan.descriptor_stat()
  guard node_stat_generation(stopped) is Ok(observation) &&
    observation.size >= 0L &&
    observation.size == loan.written() else {
    return "LocalFileOriginalChanged"
  }
  loan.record_stop()
  ""
}

///|
#export_name("clientSealNodePayloadFile")
pub fn client_seal_node_payload_file(loan : NodePayloadFileLoan) -> String {
  let stopped = loan.stop_stat()
  guard node_payload_matches(stopped, loan.staging_stat(), check_ctime=true) else {
    return "LocalFileOriginalChanged"
  }
  loan.record_attempt()
  node_payload_result(
    @file_seal.finish_file_seal(
      true,
      false,
      () => "LocalFileOriginalChanged",
      () => node_payload_link(loan),
      () => {
        node_payload_step(
          node_payload_matches(stopped, loan.final_stat()) &&
          loan.sync_target() == 0,
        )
      },
      () => {
        node_payload_step(
          node_payload_matches(stopped, loan.staging_stat()) &&
          loan.unlink() == 0,
        )
      },
      () => node_payload_step(loan.sync_target() == 0),
      () => node_payload_step(node_payload_matches(stopped, loan.final_stat())),
    ),
  )
}

///|
#export_name("clientRunNodePayloadFileOperation")
pub fn client_run_node_payload_file_operation(
  operate : (NodePayloadFileLoan) -> String,
  borrow : ((NodePayloadFileLoan) -> String) -> String,
) -> Unit {
  let refusal = borrow(operate)
  if refusal != "" {
    node_file_operation_failure(refusal)
  }
}
