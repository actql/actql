///|
/// A live buffer uses an observed or estimated count and size for its own
/// representation. Missing data stays unknown until that buffer is empty.
pub(all) struct EstimatedResourceBuffer {
  count : Int64?
  bytes_per_item : Int64?
}

///|
/// Each phase lists only the buffers that can be live together. The driver
/// supplies the overlap from the candidate's execution and storage strategy.
pub(all) struct TaskResourcePhase {
  memory : Array[EstimatedResourceBuffer]
  temporary_disk : Array[EstimatedResourceBuffer]
}

///|
/// Planner estimates in bytes. Existing admission and reservation remain
/// responsible for the actual resources.
#derive(Eq, Debug)
pub(all) struct TaskResourcePeaks {
  memory_bytes : Int64?
  temporary_disk_bytes : Int64?
}

///|
fn estimate_live_resource_bytes(
  buffers : Array[EstimatedResourceBuffer],
) -> Int64? {
  let mut total = 0L
  for buffer in buffers {
    match (buffer.count, buffer.bytes_per_item) {
      (Some(0L), None) => ()
      (Some(count), Some(width)) if count >= 0L && width >= 0L => {
        if width != 0L && count > (9223372036854775807L - total) / width {
          return None
        }
        total += count * width
      }
      _ => return None
    }
  }
  Some(total)
}

///|
fn combine_resource_peak(peak : Int64?, phase : Int64?) -> Int64? {
  match (peak, phase) {
    (Some(previous), Some(current)) => Some(Int64::max(previous, current))
    _ => None
  }
}

///|
/// Take the peak of the phase totals independently for memory and temporary
/// disk. Unknown or overflowing input in one dimension leaves the other intact.
pub fn estimate_task_resource_peaks(
  phases : Array[TaskResourcePhase],
) -> TaskResourcePeaks {
  if phases.is_empty() {
    return { memory_bytes: None, temporary_disk_bytes: None, }
  }
  let mut memory = Some(0L)
  let mut temporary_disk = Some(0L)
  for phase in phases {
    memory = combine_resource_peak(
      memory,
      estimate_live_resource_bytes(phase.memory),
    )
    temporary_disk = combine_resource_peak(
      temporary_disk,
      estimate_live_resource_bytes(phase.temporary_disk),
    )
  }
  { memory_bytes: memory, temporary_disk_bytes: temporary_disk, }
}
