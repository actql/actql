///|
/// Admission against the selected observation limits. The transport retains
/// the actual queue, callback, correlation frame and return obligation.
pub(all) struct ObservationLocalBudget {
  nextSequence : () -> Double
  recordExtent : (Double) -> Double
  fitsRecord : (Double) -> Bool
  canQueue : (Double, Double, Double) -> Bool
  canRecordInSegment : (Double) -> Bool
  canRetainOperation : (Double) -> Bool
  canStartSegment : (Double) -> Bool
}

///|
fn observation_selected_limit(
  limits : FixedArray[ObservationLimit[Int32]],
  name : String,
) -> Double {
  for limit in limits {
    if limit.name == name {
      return limit.value.to_double()
    }
  }
  0.0
}

///|
fn observation_local_budget(
  settings : ObservationSettings,
) -> ObservationLocalBudget {
  let limits = settings.limits
  let record_bytes = observation_selected_limit(limits, "recordBytes")
  let queue_records = observation_selected_limit(limits, "queueRecords")
  let queue_bytes = observation_selected_limit(limits, "queueBytes")
  let request_records = observation_selected_limit(limits, "requestRecords")
  let segment_records = observation_selected_limit(limits, "segmentRecords")
  let active_segments = observation_selected_limit(limits, "activeSegments")
  let context_records = Double::min(request_records, segment_records)
  let mut sequence = 0.0
  {
    nextSequence: () => {
      let original = sequence
      sequence += 1.0
      original
    },
    // Both bounded correlation contexts can be restored after admission.
    recordExtent: bytes => bytes + 384.0,
    fitsRecord: bytes => bytes <= record_bytes,
    canQueue: (records, bytes, next) => {
      records < queue_records && bytes + next <= queue_bytes
    },
    canRecordInSegment: records => records < context_records,
    canRetainOperation: children => children < request_records,
    canStartSegment: active => active < active_segments,
  }
}
