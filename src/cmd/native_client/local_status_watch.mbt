///|
// Observation-only command options. These durations issue no resource budget,
// execution permission, cancellation, progress or cleanup acknowledgement.
priv struct LocalStatusWatchOptions {
  watch : Bool
  final_only : Bool
  timeout_ms : Int64
}

///|
fn local_status_duration(text : String) -> Int64 raise ClientStop {
  let (body, factor) = if text.has_suffix("ms") {
    (text[:text.length() - 2].to_owned(), 1L)
  } else if text.has_suffix("s") {
    (text[:text.length() - 1].to_owned(), 1000L)
  } else if text.has_suffix("m") {
    (text[:text.length() - 1].to_owned(), 60000L)
  } else if text.has_suffix("h") {
    (text[:text.length() - 1].to_owned(), 3600000L)
  } else {
    (text, 1000L)
  }
  let mut whole = 0L
  let mut fraction = 0L
  let mut scale = 1L
  let mut decimal = false
  let mut whole_digits = 0
  let mut fraction_digits = 0
  for ch in body {
    if ch == '.' && !decimal {
      decimal = true
    } else if ch >= '0' && ch <= '9' {
      let digit = (ch.to_int() - '0'.to_int()).to_int64()
      if decimal {
        if fraction_digits >= 9 {
          stop("InvalidLocalStatusTimeout")
        }
        fraction = fraction * 10L + digit
        scale *= 10L
        fraction_digits += 1
      } else {
        if whole > (9223372036854775807L - digit) / 10L {
          stop("InvalidLocalStatusTimeout")
        }
        whole = whole * 10L + digit
        whole_digits += 1
      }
    } else {
      stop("InvalidLocalStatusTimeout")
    }
  }
  if whole_digits == 0 ||
    (decimal && fraction_digits == 0) ||
    whole > 9223372036854775807L / factor {
    stop("InvalidLocalStatusTimeout")
  }
  let scaled_fraction = fraction * factor
  if scaled_fraction % scale != 0L {
    stop("InvalidLocalStatusTimeout")
  }
  let tail = scaled_fraction / scale
  let head = whole * factor
  if head > 9223372036854775807L - tail || head + tail <= 0L {
    stop("InvalidLocalStatusTimeout")
  }
  head + tail
}

///|
fn local_status_watch_options(
  child : @argparse.Matches,
  remote~ : Bool = false,
) -> LocalStatusWatchOptions? raise ClientStop {
  let watch = child.flags.get("watch").unwrap_or(false)
  let until = optional(child, "until")
  let timeout = optional(child, "timeout")
  if !watch && until is None && timeout is None {
    return None
  }
  if until is Some(_) && !watch {
    stop("LocalStatusUntilRequiresWatch")
  }
  if until is Some(value) && value != "final" {
    stop("InvalidLocalStatusUntil")
  }
  if remote {
    ignore(required(child, "ref-file"))
  } else if optional(child, "run") is None && optional(child, "run-id") is None {
    stop("LocalStatusWatchRequiresRunId")
  }
  Some({
    watch,
    final_only: until is Some(_),
    timeout_ms: local_status_duration(timeout.unwrap_or("30s")),
  })
}

///|
type LocalStatusWatchSample = @local_host.NativeLocalStatusWatchSample

///|
// The existing Host supplies actual saved originals/current. Private test
// callbacks exercise polling/output failures; no callback issues a Run state.
priv struct LocalStatusWatchOperations {
  read_original : async () -> LocalStatusWatchSample raise ClientStop
  current : () -> Bool
  now_ms : () -> Int64
  pause_ms : (Int32) -> Bool
  interrupted : () -> Bool
  progress : (String) -> Bool raise ClientStop
}

///|
fn local_status_watch_sample_json(
  sample : LocalStatusWatchSample,
) -> String raise ClientStop {
  local_status_cancellation_json(
    sample.wire,
    sample.cancellation_requested,
    journal_only=sample.journal_only,
  )
}

///|
async fn local_status_watch_loop(
  options : LocalStatusWatchOptions,
  operations : LocalStatusWatchOperations,
  since~ : Int64? = None,
  wait_reply~ : Bool = false,
) -> String raise ClientStop {
  let sampled = @local_host.watch_original_local_run_status(
    {
      read_original: () => {
        let sample = (operations.read_original)() catch {
          ClientStop(_) as issue => return Err(issue)
        }
        Ok(
          Some({
            ..sample,
            original_checkpoint: !wait_reply && sample.original_checkpoint,
          }),
        )
      },
      current: operations.current,
      pause_ms: milliseconds => {
        if (operations.pause_ms)(milliseconds) {
          Ok(())
        } else {
          Err(WaitUnavailable)
        }
      },
      interrupted: () => {
        if (operations.interrupted)() {
          Some(Interrupted)
        } else {
          None
        }
      },
      progress: sample => {
        if wait_reply {
          return Ok(true)
        }
        Ok((operations.progress)(local_status_watch_sample_json(sample))) catch {
          ClientStop(_) as issue => Err(issue)
        }
      },
    },
    if options.final_only {
      @publication.Final
    } else {
      @publication.Stable
    },
    watch=options.watch,
    since~,
    limits=if wait_reply {
      { wire_bytes: 100000, nodes: 10000, depth: 64, }
    } else {
      { wire_bytes: 65536, nodes: 8192, depth: 64, }
    },
    timing=Some((operations.now_ms, options.timeout_ms)),
  )
  match sampled {
    Ok(sample) =>
      if wait_reply {
        sample.wire
      } else {
        local_status_watch_sample_json(sample)
      }
    Err(ClockUnavailable) => stop("LocalStatusClockUnavailable")
    Err(TimedOut) => stop("WaitTimeout")
    Err(Interrupted) => stop("WaitAborted")
    Err(AccessDenied) => stop("LocalRunStateReadAuthorizationDenied")
    Err(InvalidSince) if wait_reply => stop("InvalidWaitRevision")
    Err(
      StateUnavailable
      | CheckpointUnavailable
      | StateReferenceUnavailable
      | ReferenceChanged
      | RevisionRegressed,
    ) if wait_reply => stop("InvalidRunWaitState")
    Err(StateUnavailable) => stop("LocalOriginalRunStateUnavailable")
    Err(CheckpointUnavailable) => stop("InvalidLocalRunInstallation")
    Err(StateReferenceUnavailable) => stop("LocalRunStateDisplayUnavailable")
    Err(ReferenceChanged) => stop("LocalOriginalRunReferenceMismatch")
    Err(RevisionRegressed | InvalidSince) =>
      stop("LocalRunStateRevisionRegressed")
    Err(ProgressFailed) => stop("LocalStatusProgressWriteFailed")
    Err(WaitUnavailable) => stop("LocalStatusWaitUnavailable")
    Err(Callback(issue)) => raise issue
  }
}

///|
let local_status_watch_signals : @physical.SignalPair = @physical.SignalPair::new()

///|
extern "C" fn local_status_watch_save_ffi(termination : Bool) -> Bool = "actql_native_client_status_watch_save"

///|
extern "C" fn local_status_watch_reset_ffi() -> Unit = "actql_native_client_status_watch_reset"

///|
extern "C" fn local_status_watch_install_ffi(termination : Bool) -> Bool = "actql_native_client_status_watch_install"

///|
extern "C" fn local_status_watch_restore_ffi(termination : Bool) -> Bool = "actql_native_client_status_watch_restore"

///|
fn local_status_watch_begin() -> Bool {
  local_status_watch_signals.install(
    local_status_watch_save_ffi, local_status_watch_reset_ffi, local_status_watch_install_ffi,
  )
}

///|
fn local_status_watch_end() -> Bool {
  local_status_watch_signals.restore(local_status_watch_restore_ffi)
}

///|
extern "C" fn local_status_watch_interrupted_ffi() -> Bool = "actql_native_client_status_watch_interrupted"

///|
fn local_monotonic_now() -> Int64 {
  match @clock.read(true) {
    Ok(time) => time.milliseconds().unwrap_or(-1L)
    Err(_) => -1L
  }
}

///|
fn local_status_watch_pause(milliseconds : Int32) -> Bool {
  milliseconds <= @run_host.CLIENT_WAIT_OBSERVATION_INTERVAL_MS &&
  @blocking_clock.pause(milliseconds, local_status_watch_interrupted_ffi)
}

///|
#borrow(bytes)
extern "C" fn local_status_watch_progress_ffi(
  bytes : Bytes,
  length : Int32,
) -> Bool = "actql_native_client_status_watch_progress"

///|
async fn local_watch_saved_run_status(
  child : @argparse.Matches,
  options : LocalStatusWatchOptions,
  read_original : async () -> LocalStatusWatchSample raise ClientStop,
  current : () -> Bool,
  human_display : (String) -> String raise ClientStop,
  wait_reply~ : Bool = false,
  since~ : Int64? = None,
) -> String raise ClientStop {
  if !local_status_watch_begin() {
    if !local_status_watch_end() {
      stop("LocalStatusWatchCleanupPending original=LocalStatusWaitUnavailable")
    }
    stop("LocalStatusWaitUnavailable")
  }
  let wire = local_status_watch_loop(
    options,
    {
      read_original,
      current,
      now_ms: local_monotonic_now,
      pause_ms: local_status_watch_pause,
      interrupted: local_status_watch_interrupted_ffi,
      progress: wire => {
        let text = if child.flags.get("json").unwrap_or(false) {
          wire
        } else {
          local_status_watch_display(wire, human_display)
        }
        let bytes = @utf8.encode(text + "\n")
        local_status_watch_progress_ffi(bytes, bytes.length())
      },
    },
    since~,
    wait_reply~,
  ) catch {
    ClientStop(original) => {
      if !local_status_watch_end() {
        stop("LocalStatusWatchCleanupPending original=" + original)
      }
      stop(original)
    }
  }
  if !local_status_watch_end() {
    stop("LocalStatusWatchCleanupPending")
  }
  if wait_reply || child.flags.get("json").unwrap_or(false) {
    wire
  } else {
    local_status_watch_display(wire, human_display)
  }
}

///|
fn local_status_watch_display(
  wire : String,
  display : (String) -> String raise ClientStop,
) -> String raise ClientStop {
  let object = local_run_display_object(local_input_cursor(wire))
  let text = display(wire)
  let text = if @decode.lookup(object, "cancellation_requested") is Some(_) {
    text + "\nCancellation accepted."
  } else {
    text
  }
  if @decode.lookup(object, "status_observation") is Some(_) {
    text + "\nStatus observation: journal_only"
  } else {
    text
  }
}

///|
fn native_wait_revision(child : @argparse.Matches) -> Int64? raise ClientStop {
  match optional(child, "since") {
    None => None
    Some(value) => {
      let revision : Int64 = @string.from_str(value) catch {
        _ => stop("InvalidWaitRevision")
      }
      if revision < 0L || revision > 9007199254740991L {
        stop("InvalidWaitRevision")
      }
      Some(revision)
    }
  }
}
