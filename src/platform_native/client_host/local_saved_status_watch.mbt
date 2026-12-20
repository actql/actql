///|
pub(all) struct NativeLocalStatusWatchSample {
  wire : String
  original_checkpoint : Bool
  cancellation_requested : Bool
  journal_only : Bool
}

///|
pub(all) enum NativeLocalStatusWatchIssue[Failure] {
  ClockUnavailable
  TimedOut
  Interrupted
  AccessDenied
  StateUnavailable
  CheckpointUnavailable
  StateReferenceUnavailable
  ReferenceChanged
  RevisionRegressed
  InvalidSince
  ProgressFailed
  WaitUnavailable
  Callback(Failure)
}

///|
pub(all) struct NativeLocalStatusWatchPorts[Failure] {
  read_original : async () -> Result[NativeLocalStatusWatchSample?, Failure]
  current : () -> Bool
  pause_ms : async (Int32) -> Result[Unit, NativeLocalStatusWatchIssue[Failure]]
  interrupted : () -> NativeLocalStatusWatchIssue[Failure]?
  progress : (NativeLocalStatusWatchSample) -> Result[Bool, Failure]
}

///|
fn watch_saved_status_object(
  wire : String,
  limits : @publication.CommittedPublicationLimits,
) -> @decode.ObjectView? {
  guard @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: limits.wire_bytes,
      max_nodes: limits.nodes,
      max_depth: limits.depth,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: limits.nodes,
      max_depth: limits.depth,
      max_string_bytes: limits.wire_bytes,
      max_total_string_bytes: limits.wire_bytes,
    })
    is Ok(cursor) else {
    return None
  }
  @decode.open_object(cursor).to_option()
}

///|
fn watch_saved_status_text(
  object : @decode.ObjectView,
  name : String,
) -> String? {
  @decode.lookup(object, name).bind(value => @decode.text(value).to_option())
}

///|
fn watch_saved_checkpoint_key(
  checkpoint : @decode.ObjectView,
) -> (String, String)? {
  guard watch_saved_status_text(checkpoint, "checkpoint_id") is Some(id) &&
    !id.is_empty() &&
    id.length() <= 4096 &&
    watch_saved_status_text(checkpoint, "checkpoint_cid") is Some(cid) &&
    !cid.is_empty() &&
    cid.length() <= 4096 else {
    return None
  }
  Some((id, cid))
}

///|
/// Follow the admitted Run and any original pre-observation Checkpoint.
/// A provisional Checkpoint supplies its own identity without a revision.
pub async fn[Failure] watch_original_local_run_status(
  ports : NativeLocalStatusWatchPorts[Failure],
  until : @publication.RunWaitUntil,
  watch~ : Bool = true,
  since~ : Int64? = None,
  timing~ : (() -> Int64, Int64)? = None,
  limits~ : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 8192,
    depth: 64,
  },
) -> Result[NativeLocalStatusWatchSample, NativeLocalStatusWatchIssue[Failure]] noraise {
  let start = match timing {
    Some((now_ms, _)) => {
      let start = now_ms()
      if start < 0L {
        return Err(ClockUnavailable)
      }
      start
    }
    None => 0L
  }
  let mut last = start
  let mut prior_revision = None
  let mut prior_checkpoint = None
  let mut original_id = None
  let mut prior_cancellation = false
  let mut prior_journal_only = false
  let deadline = () => {
    if (ports.interrupted)() is Some(issue) {
      return Err(issue)
    }
    if timing is Some((now_ms, timeout_ms)) {
      let now = now_ms()
      if now < last {
        return Err(ClockUnavailable)
      }
      if now - start >= timeout_ms {
        return Err(TimedOut)
      }
      last = now
    }
    Ok(())
  }
  let current = () => {
    deadline().bind(_ => {
      if (ports.current)() {
        Ok(())
      } else {
        Err(AccessDenied)
      }
    })
  }
  let ready = fn(
    sample : NativeLocalStatusWatchSample,
  ) -> Result[Bool, NativeLocalStatusWatchIssue[Failure]] {
    let (id, revision, checkpoint, ready) = match
      @publication.decode_run_wait_state(
        sample.wire,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      ) {
      Ok(state) => {
        let { id: RunId(id), revision: RunRevision(revision), .. } = state.order()
        let ready = match state.wait_ready(since, until) {
          Ok(ready) => ready
          Err(InvalidSince) => return Err(InvalidSince)
          Err(InvalidState) => return Err(StateUnavailable)
        }
        (id, Some(revision), None, ready)
      }
      Err(_) => {
        guard watch &&
          sample.original_checkpoint &&
          watch_saved_status_object(sample.wire, limits) is Some(object) &&
          @decode.lookup(object, "revision") is None else {
          return Err(StateUnavailable)
        }
        guard watch_saved_status_text(object, "status") is Some(status) &&
          !status.is_empty() &&
          status.length() <= 4096 else {
          return Err(CheckpointUnavailable)
        }
        guard status == "waiting_checkpoint" else {
          return Err(StateUnavailable)
        }
        guard @decode.lookup(object, "checkpoint") is Some(value) &&
          @decode.open_object(value) is Ok(checkpoint) else {
          return Err(StateReferenceUnavailable)
        }
        guard watch_saved_checkpoint_key(checkpoint) is Some(key) else {
          return Err(CheckpointUnavailable)
        }
        guard watch_saved_status_text(object, "run_id") is Some(id) else {
          return Err(StateReferenceUnavailable)
        }
        if prior_revision is Some(_) {
          return Err(RevisionRegressed)
        }
        (id, None, Some(key), until is Stable)
      }
    }
    if original_id is Some(expected) && id != expected {
      return Err(ReferenceChanged)
    }
    if prior_revision is Some(prior) &&
      revision is Some(actual) &&
      actual < prior {
      return Err(RevisionRegressed)
    }
    original_id = Some(id)
    if !watch || ready {
      return Ok(true)
    }
    let changed = match checkpoint {
      Some(_) => checkpoint != prior_checkpoint
      None => revision != prior_revision
    }
    if changed ||
      sample.cancellation_requested != prior_cancellation ||
      sample.journal_only != prior_journal_only {
      match (ports.progress)(sample) {
        Err(issue) => return Err(Callback(issue))
        Ok(false) => return Err(ProgressFailed)
        Ok(true) => ()
      }
      if !(ports.current)() {
        return Err(AccessDenied)
      }
    }
    prior_cancellation = sample.cancellation_requested
    prior_journal_only = sample.journal_only
    if checkpoint is Some(_) {
      prior_checkpoint = checkpoint
    } else {
      prior_revision = revision
    }
    Ok(false)
  }
  @host.client_poll_run_until(
    () => (ports.read_original)().map_err(issue => Callback(issue)),
    ready,
    () => {
      if deadline() is Err(issue) {
        return Err(issue)
      }
      let interval = @host.CLIENT_WAIT_OBSERVATION_INTERVAL_MS
      let quantum = match timing {
        Some((_, timeout_ms)) =>
          Int64::min(interval.to_int64(), timeout_ms - (last - start)).to_int()
        None => interval
      }
      (ports.pause_ms)(quantum)
    },
    current,
  ) catch {
    _ => Err(WaitUnavailable)
  }
}
