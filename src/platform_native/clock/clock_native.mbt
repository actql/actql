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
