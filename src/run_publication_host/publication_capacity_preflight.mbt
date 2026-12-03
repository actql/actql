///|
/// Check the retained and reserved occupancy against a proposed publication.
/// The two reservation checks keep the intermediate sum inside Int64.
pub fn publication_capacity_preflight_fits(values : FixedArray[Int64]) -> Bool {
  guard values.length() == 10 else { return false }
  let stored = (values[0], values[1])
  let reserved = (values[2], values[3])
  let requested = (values[4], values[5])
  let maximum = (values[6], values[7])
  @journal_capacity.journal_reservation_fits(stored, reserved, maximum) &&
  @journal_capacity.journal_reservation_fits(
    (stored.0 + reserved.0, stored.1 + reserved.1),
    requested,
    maximum,
  ) &&
  @journal_capacity.journal_reservation_fits(
    (0L, 0L),
    (values[8], 0L),
    (values[9], 0L),
  )
}
