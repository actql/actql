///|
priv struct PhysicalClockReading {
  seconds : Int64
  ticks : Int64
  ticks_per_second : Int64
}

///|
/// Observe the backend clock and construct the same typed time on either host.
pub fn read(monotonic : Bool) -> Result[@physical.PhysicalTime, Int32] {
  read_physical_clock(monotonic).map(reading => {
    let seconds = reading.seconds + reading.ticks / reading.ticks_per_second
    let fraction = reading.ticks % reading.ticks_per_second
    let (whole, positive_fraction) = if fraction < 0L {
      (seconds - 1L, fraction + reading.ticks_per_second)
    } else {
      (seconds, fraction)
    }
    {
      seconds: whole,
      nanoseconds: (positive_fraction *
      (1_000_000_000L / reading.ticks_per_second)).to_int(),
    }
  })
}
