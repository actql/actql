///|
extern "C" fn interrupted_ffi() -> Int32 = "actql_native_clock_interrupted_errno"

///|
#borrow(remaining)
extern "C" fn sleep_once_ffi(
  seconds : Int64,
  nanoseconds : Int32,
  remaining : FixedArray[Int64],
) -> Int32 = "actql_native_clock_wait_once"

///|
#borrow(result)
extern "C" fn clock_read_ffi(
  monotonic : Bool,
  result : FixedArray[Int64],
) -> Int32 = "actql_native_clock_read"

///|
fn read_physical_clock(monotonic : Bool) -> Result[PhysicalClockReading, Int32] {
  let words = FixedArray::make(2, 0L)
  let status = clock_read_ffi(monotonic, words)
  if status < 0 {
    Err(-status)
  } else {
    Ok({ seconds: words[0], ticks: words[1], ticks_per_second: 1_000_000_000L, })
  }
}

///|
/// Complete the wait or return early when the caller observes interruption.
/// Scheduling failure remains distinct from either successful outcome.
pub fn pause(milliseconds : Int32, stopped : () -> Bool) -> Bool {
  if milliseconds <= 0 {
    return false
  }
  let remaining = FixedArray::make(2, 0L)
  let interrupted = interrupted_ffi()
  let observation = @physical.wait_with_remaining(
    {
      seconds: (milliseconds / 1000).to_int64(),
      nanoseconds: milliseconds % 1000 * 1000000,
    },
    duration => {
      let status = sleep_once_ffi(
        duration.seconds,
        duration.nanoseconds,
        remaining,
      )
      {
        error: if status < 0 {
          Some(-status)
        } else {
          None
        },
        remaining: if status == -interrupted {
          Some({ seconds: remaining[0], nanoseconds: remaining[1].to_int(), })
        } else {
          None
        },
      }
    },
    error => error == interrupted,
    stopped,
  )
  observation.error is None || observation.error == Some(interrupted)
}
