///|
/// The prototype has one caller-facing operation envelope. C owns the slots,
/// file descriptors and copies used to get the envelope into and out of MoonBit.
extern "C" fn ingress() -> @types.Fd = "actql_embed_ingress"

///|
extern "C" fn next_operation() -> Int32 = "actql_embed_next"

///|
extern "C" fn operation_name(slot : Int32) -> Bytes = "actql_embed_name"

///|
extern "C" fn sqlite_submit(slot : Int32) -> @types.Fd = "actql_embed_sqlite_submit"

///|
#borrow(fd)
extern "C" fn fd_valid(fd : @types.Fd) -> Bool = "actql_embed_fd_valid"

///|
extern "C" fn sqlite_code(slot : Int32) -> Int32 = "actql_embed_sqlite_code"

///|
extern "C" fn sqlite_bytes(slot : Int32) -> Bytes = "actql_embed_sqlite_bytes"

///|
extern "C" fn block_runtime_signals() -> Bool = "actql_embed_block_runtime_signals"

///|
#borrow(body)
extern "C" fn complete(
  slot : Int32,
  kind : Int32,
  body : Bytes,
  length : Int32,
) -> Unit = "actql_embed_complete"

///|
async fn invoke(name : Bytes, slot : Int32) -> (Int32, Bytes) {
  if name != b"embed-probe" {
    return (3, b"{\"code\":\"unknown_operation\"}")
  }
  // The worker loans a readiness FD for the duration of this operation.
  let fd = sqlite_submit(slot)
  if !fd_valid(fd) {
    return (3, b"{\"code\":\"sqlite_preparation_failed\"}")
  }
  let reader = @fd.RawFd(fd)
  defer reader.close()
  let byte : FixedArray[Byte] = [0]
  try {
    guard reader.read_into_once(byte.mut_view()) == 1 else {
      return (3, b"{\"code\":\"sqlite_completion_lost\"}")
    }
  } catch {
    _ => return (3, b"{\"code\":\"sqlite_completion_lost\"}")
  }
  if sqlite_code(slot) != 0 {
    return (3, b"{\"code\":\"sqlite_operation_failed\"}")
  }
  let body = sqlite_bytes(slot)
  if body.length() == 0 {
    (1, b"{\"ok\":true}")
  } else {
    (2, body)
  }
}

///|
async fn serve() -> Unit {
  let reader = @fd.RawFd(ingress())
  defer reader.close()
  let buffer : FixedArray[Byte] = FixedArray::make(64, 0)
  @async.with_task_group(group => {
    while reader.read_into_once(buffer.mut_view()) > 0 {
      while true {
        let slot = next_operation()
        if slot < 0 {
          return
        }
        if slot == 0 {
          break
        }
        group.spawn_bg(() => {
          let (kind, body) = invoke(operation_name(slot), slot)
          complete(slot, kind, body, body.length())
        })
      }
    }
  })
}

///|
/// This pinned RC1 hook lets the owner report an error without exiting Python.
#warnings("-alert_internal")
#export_name("actql_embed_owner_loop")
pub fn owner_loop() -> Int32 {
  @signal.set_global_cancellation_signals([])
  guard block_runtime_signals() else { return -1 }
  try {
    @host.with_event_loop(serve, max_worker_count=2)
    0
  } catch {
    _ => -1
  }
}
