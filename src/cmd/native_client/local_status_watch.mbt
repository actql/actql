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
  if optional(child, "run") is None && optional(child, "run-id") is None {
    stop("LocalStatusWatchRequiresRunId")
  }
  Some({
    watch,
    final_only: until is Some(_),
    timeout_ms: local_status_duration(timeout.unwrap_or("30s")),
  })
}

///|
priv struct LocalStatusWatchSample {
  wire : String
  original_checkpoint : Bool
  cancellation_requested : Bool
  journal_only : Bool
}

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
fn local_status_watch_deadline(
  operations : LocalStatusWatchOperations,
  start : Int64,
  last : Int64,
  timeout : Int64,
) -> Int64 raise ClientStop {
  if (operations.interrupted)() {
    stop("WaitAborted")
  }
  let now = (operations.now_ms)()
  if now < 0L || now < last || now < start {
    stop("LocalStatusClockUnavailable")
  }
  if now - start >= timeout {
    stop("WaitTimeout")
  }
  now
}

///|
async fn local_status_watch_loop(
  options : LocalStatusWatchOptions,
  operations : LocalStatusWatchOperations,
) -> String raise ClientStop {
  let start = (operations.now_ms)()
  if start < 0L {
    stop("LocalStatusClockUnavailable")
  }
  let mut last = start
  let mut prior_revision : Int64? = None
  let mut prior_checkpoint : (String, String)? = None
  let mut original_id : String? = None
  let mut prior_cancellation = false
  let mut prior_journal_only = false
  while true {
    last = local_status_watch_deadline(
      operations,
      start,
      last,
      options.timeout_ms,
    )
    if !(operations.current)() {
      stop("LocalRunStateReadAuthorizationDenied")
    }
    let { wire, original_checkpoint, cancellation_requested, journal_only, } = (operations.read_original)()
    last = local_status_watch_deadline(
      operations,
      start,
      last,
      options.timeout_ms,
    )
    if !(operations.current)() {
      stop("LocalRunStateReadAuthorizationDenied")
    }
    let object = local_run_display_object(local_input_cursor(wire)) catch {
      _ => stop("LocalOriginalRunStateUnavailable")
    }
    let revision = @decode.lookup(object, "revision").bind(value => {
      @decode.safe_integer(value).to_option()
    })
    // The original pre-observation Checkpoint already passed the saved
    // owner's typed restore. Follow it without inventing a public revision.
    let checkpoint = if options.watch &&
      original_checkpoint &&
      @decode.lookup(object, "revision") is None &&
      run_text(object, "status") == "waiting_checkpoint" {
      let original = local_run_display_object(
        local_run_display_field(object, "checkpoint"),
      )
      Some(
        (
          run_text(original, "checkpoint_id"),
          run_text(original, "checkpoint_cid"),
        ),
      )
    } else {
      None
    }
    let ready = if checkpoint is Some(_) {
      if prior_revision is Some(_) {
        stop("LocalRunStateRevisionRegressed")
      }
      !options.final_only
    } else {
      if revision is None {
        stop("LocalOriginalRunStateUnavailable")
      }
      @publication.run_wait_ready_until(
        wire,
        None,
        if options.final_only {
          @publication.Final
        } else {
          @publication.Stable
        },
        65536,
        8192,
        64,
      ).unwrap_or_else(() => stop("LocalOriginalRunStateUnavailable"))
    }
    let id = local_run_display_text(local_run_display_field(object, "run_id"))
    if original_id is Some(expected) && id != expected {
      stop("LocalOriginalRunReferenceMismatch")
    }
    if prior_revision is Some(prior) &&
      revision is Some(actual) &&
      actual < prior {
      stop("LocalRunStateRevisionRegressed")
    }
    original_id = Some(id)
    if !options.watch || ready {
      return local_status_cancellation_json(
        wire,
        cancellation_requested,
        journal_only~,
      )
    }
    let changed = match checkpoint {
      Some(_) => checkpoint != prior_checkpoint
      None => prior_revision != revision
    }
    if changed ||
      cancellation_requested != prior_cancellation ||
      journal_only != prior_journal_only {
      let sample = local_status_cancellation_json(
        wire,
        cancellation_requested,
        journal_only~,
      )
      if !(operations.progress)(sample) {
        stop("LocalStatusProgressWriteFailed")
      }
      if !(operations.current)() {
        stop("LocalRunStateReadAuthorizationDenied")
      }
    }
    prior_cancellation = cancellation_requested
    prior_journal_only = journal_only
    if checkpoint is Some(_) {
      prior_checkpoint = checkpoint
    } else {
      prior_revision = revision
    }
    last = local_status_watch_deadline(
      operations,
      start,
      last,
      options.timeout_ms,
    )
    let remaining = options.timeout_ms - (last - start)
    let quantum = if remaining < 100L { remaining.to_int() } else { 100 }
    if !(operations.pause_ms)(quantum) {
      stop("LocalStatusWaitUnavailable")
    }
  }
  abort("unreachable status watch loop")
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
fn local_status_watch_now() -> Int64 {
  match @clock.read(true) {
    Ok(time) => time.milliseconds().unwrap_or(-1L)
    Err(_) => -1L
  }
}

///|
fn local_status_watch_pause(milliseconds : Int32) -> Bool {
  milliseconds <= 100 &&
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
) -> String raise ClientStop {
  if !local_status_watch_begin() {
    if !local_status_watch_end() {
      stop("LocalStatusWatchCleanupPending original=LocalStatusWaitUnavailable")
    }
    stop("LocalStatusWaitUnavailable")
  }
  let wire = local_status_watch_loop(options, {
    read_original,
    current,
    now_ms: local_status_watch_now,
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
  }) catch {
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
  if child.flags.get("json").unwrap_or(false) {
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
