///|
pub(all) struct NativeLocalStatusWatchOptions {
  watch : Bool
  final_only : Bool
  timeout_ms : Int64
}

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
  ProgressFailed
  WaitUnavailable
  Callback(Failure)
}

///|
pub(all) struct NativeLocalStatusWatchPorts[Failure] {
  read_original : async () -> Result[NativeLocalStatusWatchSample, Failure]
  current : () -> Bool
  now_ms : () -> Int64
  pause_ms : (Int32) -> Bool
  interrupted : () -> Bool
  progress : (NativeLocalStatusWatchSample) -> Result[Bool, Failure]
}

///|
fn watch_saved_status_object(wire : String) -> @decode.ObjectView? {
  guard @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: 65536,
      max_nodes: 8192,
      max_depth: 64,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 8192,
      max_depth: 64,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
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
  options : NativeLocalStatusWatchOptions,
  ports : NativeLocalStatusWatchPorts[Failure],
) -> Result[NativeLocalStatusWatchSample, NativeLocalStatusWatchIssue[Failure]] noraise {
  let start = (ports.now_ms)()
  if start < 0L {
    return Err(ClockUnavailable)
  }
  let mut last = start
  let mut prior_revision = None
  let mut prior_checkpoint = None
  let mut original_id = None
  let mut prior_cancellation = false
  let mut prior_journal_only = false
  let deadline = () => {
    if (ports.interrupted)() {
      return Err(Interrupted)
    }
    let now = (ports.now_ms)()
    if now < last {
      return Err(ClockUnavailable)
    }
    if now - start >= options.timeout_ms {
      return Err(TimedOut)
    }
    last = now
    Ok(())
  }
  let observe = async fn() {
    if deadline() is Err(issue) {
      return Err(issue)
    }
    if !(ports.current)() {
      return Err(AccessDenied)
    }
    let sample = match (ports.read_original)() {
      Err(issue) => return Err(Callback(issue))
      Ok(value) => value
    }
    if deadline() is Err(issue) {
      return Err(issue)
    }
    if !(ports.current)() {
      return Err(AccessDenied)
    }
    guard watch_saved_status_object(sample.wire) is Some(object) else {
      return Err(StateUnavailable)
    }
    let revision_field = @decode.lookup(object, "revision")
    let revision = revision_field.bind(value => {
      @decode.safe_integer(value).to_option()
    })
    let checkpoint = if options.watch &&
      sample.original_checkpoint &&
      revision_field is None {
      guard watch_saved_status_text(object, "status") is Some(status) &&
        !status.is_empty() &&
        status.length() <= 4096 else {
        return Err(CheckpointUnavailable)
      }
      if status == "waiting_checkpoint" {
        guard @decode.lookup(object, "checkpoint") is Some(value) &&
          @decode.open_object(value) is Ok(checkpoint) else {
          return Err(StateReferenceUnavailable)
        }
        guard watch_saved_checkpoint_key(checkpoint) is Some(key) else {
          return Err(CheckpointUnavailable)
        }
        Some(key)
      } else {
        None
      }
    } else {
      None
    }
    let ready = if checkpoint is Some(_) {
      if prior_revision is Some(_) {
        return Err(RevisionRegressed)
      }
      !options.final_only
    } else {
      guard revision is Some(_) &&
        @publication.run_wait_ready_until(
          sample.wire,
          None,
          if options.final_only {
            @publication.Final
          } else {
            @publication.Stable
          },
          65536,
          8192,
          64,
        )
        is Ok(ready) else {
        return Err(StateUnavailable)
      }
      ready
    }
    guard watch_saved_status_text(object, "run_id") is Some(id) else {
      return Err(StateReferenceUnavailable)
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
    if !options.watch || ready {
      return Ok((sample, true))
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
    Ok((sample, false))
  }
  @host.client_poll_run_until(observe, () => {
    deadline().bind(_ => {
      let quantum = Int64::min(
        @host.CLIENT_WAIT_OBSERVATION_INTERVAL_MS.to_int64(),
        options.timeout_ms - (last - start),
      )
      if (ports.pause_ms)(quantum.to_int()) {
        Ok(())
      } else {
        Err(WaitUnavailable)
      }
    })
  }) catch {
    _ => Err(WaitUnavailable)
  }
}
