///|
extern "js" fn read_monotonic_nanoseconds() -> Int64 = "() => process.hrtime.bigint()"

///|
fn read_physical_clock(monotonic : Bool) -> Result[PhysicalClockReading, Int32] {
  if monotonic {
    Ok({
      seconds: 0L,
      ticks: read_monotonic_nanoseconds(),
      ticks_per_second: 1_000_000_000L,
    })
  } else {
    Ok({
      seconds: 0L,
      ticks: @env.now().reinterpret_as_int64(),
      ticks_per_second: 1000L,
    })
  }
}
