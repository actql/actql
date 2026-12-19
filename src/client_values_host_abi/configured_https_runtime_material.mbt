///|
/// Borrow the digest's single working window from the installed Host. Return
/// that window before the installed Site constructor retains any material.
priv struct ConfiguredHttpsRuntimeMaterial {
  scope : @installed_arena.InstalledLocalRequestScope[Unit]
  mut capacity : @resources.PreparationCapacity[Unit, Unit]?
  mut entered : Bool
  mut physical_pending : Bool
  mut recover : (() -> @js_async.Promise[Bool])?
}

///|
pub struct ConfiguredHttpsRuntimeIo {
  begin : (Int64) -> Result[
    @resources.PreparationIo,
    @resources.PreparationCapacityIssue,
  ]
  charge : (@resources.PreparationIo, Int64) -> Result[
    Unit,
    @resources.PreparationCapacityIssue,
  ]
  uncertain : (@resources.PreparationIo) -> Result[
    Unit,
    @resources.PreparationCapacityIssue,
  ]
  finish : (@resources.PreparationIo) -> Result[
    Unit,
    @resources.PreparationCapacityIssue,
  ]
}

///|
pub(all) struct ConfiguredHttpsRuntimeObservation {
  cid : String
  returned : Bool
  recover : () -> @js_async.Promise[Bool]
}

///|
async fn ConfiguredHttpsRuntimeMaterial::close(self : Self) -> Bool noraise {
  if self.recover is Some(recover) {
    let stopped = recover().wait() catch { _ => false }
    guard stopped else { return false }
    self.recover = None
    self.physical_pending = false
  }
  guard !self.physical_pending else { return false }
  if self.capacity is Some(capacity) {
    guard @resources.abort_preparation_capacity_after_cleanup(capacity, ())
      is Ok(true) else {
      return false
    }
    self.capacity = None
  }
  if self.entered {
    guard self.scope.leave() is Ok(_) else { return false }
    self.entered = false
  }
  self.scope.close() is Ok(_)
}

///|
async fn InstalledLocalRuntime::observe_configured_https_runtime(
  self : Self,
  window : Int64,
  observe : (ConfiguredHttpsRuntimeIo) -> @js_async.Promise[
    ConfiguredHttpsRuntimeObservation,
  ],
) -> Result[String, String] noraise {
  let refused = "InstalledRuntimeIdentityUnavailable"
  let request_limits = self.request_limits
  guard window > 0L &&
    window <= request_limits.execution_bytes &&
    self.https_runtime_material is None &&
    self.read.prepare_local_request_scope(()) is Some(scope) else {
    return Err(refused)
  }
  let material = {
    scope,
    capacity: None,
    entered: false,
    physical_pending: false,
    recover: None,
  }
  self.https_runtime_material = Some(material)
  // Only one read buffer is live. The existing preparation IO tickets still
  // charge every attempt and observed transfer against the original limits.
  let limits = {
    ..request_limits,
    retained_bytes: 0L,
    execution_bytes: window,
  }
  let prepared = scope.acquire(window, limits, {
    bootstrap_retained: 1048576L,
    bootstrap_execution: 1048576L,
  })
  let observed = match prepared {
    Ok((_, admission)) =>
      match scope.enter() {
        Err(_) => Err(refused)
        Ok(_) => {
          material.entered = true
          let capacity : Result[
            @resources.PreparationCapacity[Unit, Unit],
            String,
          ] = @resources.start_backed_preparation_admission(admission, ())
            .map_err(_ => refused)
            .bind(ledger => {
              @resources.reserve_preparation_capacity(
                ledger,
                (),
                0L,
                window,
                max_borrowers=2,
              ).map_err(_ => refused)
            })
          match capacity {
            Err(issue) => Err(issue)
            Ok(capacity) => {
              material.capacity = Some(capacity)
              material.physical_pending = true
              let physical = observe({
                begin: bytes => {
                  @resources.begin_preparation_io(capacity, (), bytes)
                },
                charge: @resources.charge_preparation_io,
                uncertain: @resources.mark_preparation_io_transfer_uncertain,
                finish: @resources.finish_preparation_io_after_cleanup,
              }).wait() catch {
                _ => return Err(refused)
              }
              if !physical.returned {
                material.recover = Some(physical.recover)
                return Err(refused)
              }
              material.physical_pending = false
              if physical.cid.is_empty() {
                Err(refused)
              } else {
                Ok(physical.cid)
              }
            }
          }
        }
      }
    Err(_) => Err(refused)
  }
  guard material.close() else { return Err(refused) }
  self.https_runtime_material = None
  observed
}
