///|
const OBSERVATION_WIRE_DEPTH : Int32 = 20

///|
priv enum ObservationReferences[T] {
  Counted(Int64)
  Original(Array[T])
}

///|
fn[T] ObservationReferences::count(self : ObservationReferences[T]) -> Int64 {
  match self {
    Counted(count) => count
    Original(values) => values.length().to_int64()
  }
}

///|
fn measure_observation_cids(
  writer : @encode.Writer,
  count : Int64,
) -> Unit raise @encode.EncodeFailure {
  let cid_bytes = "sha256:".length().to_int64() + 64L + 2L
  guard count >= 0L && count <= (2147483647L - 2L) / (cid_bytes + 1L) else {
    raise @encode.OutputLimit
  }
  let bytes = 2L + count * cid_bytes + (count - 1L).max(0L)
  @encode.emit_measurement(writer, (bytes.to_int(), count.to_int() + 1, 1))
}

///|
fn[T] emit_observation_references(
  writer : @encode.Writer,
  references : ObservationReferences[T],
  identity : (T) -> String?,
) -> Bool raise @encode.EncodeFailure {
  match references {
    Counted(count) => measure_observation_cids(writer, count)
    Original(values) => {
      @encode.begin_array(writer)
      for value in values {
        guard identity(value) is Some(cid) else { return false }
        @encode.string_value(writer, cid)
      }
      @encode.end_array(writer)
    }
  }
  true
}

///|
/// The same checked field sequence serves both original issuance and its
/// text-free quote. Only the reference vectors change their backing.
fn emit_observation_prefix(
  writer : @encode.Writer,
  template_cid : String,
  policy_cid : String,
  artifacts : ObservationReferences[@publication.RunEvidenceValue],
  sources : ObservationReferences[@publication.ModelSourceObservation],
  interval : (String, String)?,
  generations : ObservationReferences[@publication.BoundContentGeneration],
) -> Bool raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for
    (name, value) in [
      ("version", "actql-observation-set/0.1"),
      ("invocation_template_cid", template_cid),
      ("data_policy_cid", policy_cid),
      (
        "consistency",
        if sources.count() == 0L {
          "no_external_sources"
        } else {
          "independent_snapshots"
        },
      ),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, value)
  }
  @encode.key(writer, "captured_input_artifact_cids")
  if !emit_observation_references(writer, artifacts, value => {
      Some(@publication.run_evidence_value_identity(value))
    }) {
    return false
  }
  @encode.key(writer, "source_evidence_cids")
  if !emit_observation_references(writer, sources, source => {
      Some(@publication.run_evidence_value_identity(source.source))
    }) {
    return false
  }
  for (index, name) in [(0, "capture_started_at"), (1, "capture_completed_at")] {
    @encode.key(writer, name)
    match interval {
      None => @encode.null_value(writer)
      Some((started, completed)) =>
        @encode.string_value(
          writer,
          if index == 0 {
            started
          } else {
            completed
          },
        )
    }
  }
  @encode.key(writer, "replayability")
  @encode.begin_object(writer)
  let has_content = generations.count() > 0L
  @encode.key(writer, "materialized")
  @encode.bool_value(writer, has_content)
  @encode.key(writer, "availability_evidence_cids")
  if !emit_observation_references(
      writer, generations, @publication.bound_content_generation_availability,
    ) {
    return false
  }
  @encode.end_object(writer)
  if has_content {
    @encode.key(writer, "content_generation_cids")
    if !emit_observation_references(writer, generations, generation => {
        @publication.bound_content_generation_value(generation).map(
          @publication.run_evidence_value_identity,
        )
      }) {
      return false
    }
  }
  @encode.key(writer, "model_slot_capture_cids")
  true
}

///|
priv struct ObservationSourceInventory {
  references : Int64
  interval : (String, String)?
}

///|
/// Source references can deduplicate at issuance. Their admitted times still
/// bound the same interval, since a duplicate with different times is refused.
fn original_observation_sources(
  owners : Array[Execution],
) -> ObservationSourceInventory {
  let mut references = 0L
  let mut interval = None
  for active in owners {
    let scope = active.call_scope.unwrap()
    let count = observation_scope_source_count(scope)
    references += count.to_int64()
    for index in 0..<count {
      let source = match scope.source {
        Some(value) => value
        None => scope.sources[index]
      }
      let (_, started, completed) = @publication.model_source_observation_fields(
        source,
      )
      let (earliest, latest) = interval.unwrap_or((started, completed))
      interval = Some(
        (
          if started < earliest {
            started
          } else {
            earliest
          },
          if completed > latest {
            completed
          } else {
            latest
          },
        ),
      )
    }
  }
  { references, interval, }
}

///|
fn original_observation_wire_geometry(
  template_cid : String,
  policy_cid : String,
  slots : Int32,
  artifacts : Int32,
  sources : ObservationSourceInventory,
  generations : Int32,
) -> (Int32, Int32)? {
  try {
    let writer = @encode.measuring_writer(
      2147483647,
      2147483647,
      OBSERVATION_WIRE_DEPTH,
    )
    defer @encode.cancel_writer(writer)
    guard emit_observation_prefix(
      writer,
      template_cid,
      policy_cid,
      Counted(artifacts.to_int64()),
      Counted(sources.references),
      sources.interval,
      Counted(generations.to_int64()),
    ) else {
      return None
    }
    measure_observation_cids(writer, slots.to_int64())
    guard @publication.measure_run_evidence_identity(writer, "observation_set") else {
      return None
    }
    @encode.end_object(writer)
    let (bytes, nodes, _) = @encode.finish_measurement_usage(writer)
    Some((bytes, nodes))
  } catch {
    _ => None
  }
}
