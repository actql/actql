///|
#borrow(path)
extern "C" fn slot_open_ffi(path : Bytes, length : Int32) -> Int32 = "actql_executor_slot_open"

///|
extern "C" fn slot_try_lock_ffi(descriptor : Int32) -> Int32 = "actql_executor_slot_try_lock"

///|
#borrow(path)
extern "C" fn slot_verify_ffi(
  descriptor : Int32,
  path : Bytes,
  length : Int32,
) -> Int32 = "actql_executor_slot_verify"

///|
extern "C" fn slot_close_ffi(descriptor : Int32) -> Int32 = "actql_executor_slot_close"

///|
#borrow(executable, arguments)
extern "C" fn slot_spawn_ffi(
  executable : Bytes,
  executable_length : Int32,
  arguments : Bytes,
  arguments_length : Int32,
  descriptor : Int32,
  target_descriptor : Int32,
  input_descriptor : Int32,
) -> Int32 = "actql_executor_slot_spawn"

///|
#borrow(executable, arguments)
extern "C" fn slot_spawn_duplex_ffi(
  executable : Bytes,
  executable_length : Int32,
  arguments : Bytes,
  arguments_length : Int32,
  descriptor : Int32,
  target_descriptor : Int32,
  input_descriptor : Int32,
  output_descriptor : Int32,
) -> Int32 = "actql_executor_slot_spawn_duplex"

///|
extern "C" fn slot_wait_ffi(pid : Int32, block : Int32) -> Int32 = "actql_executor_slot_wait"

///|
extern "C" fn slot_interrupted_errno_ffi() -> Int32 = "actql_executor_slot_interrupted_errno"

///|
extern "C" fn slot_signal_ffi(pid : Int32, signal_number : Int32) -> Int32 = "actql_executor_slot_signal"

///|
extern "C" fn current_executable_ffi() -> Bytes = "actql_executor_slot_current_executable"

///|
/// One Site executor slot: a private lock file that is never unlinked or
/// recreated while a Site runs. Every parent of the Site opens the same path.
struct NativeExecutorSlot {
  path : String
  mut descriptor : Int32
  mut acquired : Bool
}

///|
/// A process started as the slot holder. It holds the slot lock, and so do
/// its descendants, until the last of them exits.
struct NativeExecutorSlotChild {
  pid : Int32
  lifetime : @physical.ProcessLifetime[NativeExecutorSlotExit]
}

///|
fn valid_path(path : String) -> Bool {
  !path.is_empty() && path.length() <= 4096 && !path.contains("\u{0}")
}

///|
pub fn open_native_executor_slot(
  path : String,
) -> Result[NativeExecutorSlot, NativeExecutorSlotIssue] {
  if !valid_path(path) {
    return Err(InvalidConfiguration)
  }
  let encoded = @utf8.encode(path)
  let descriptor = slot_open_ffi(encoded, encoded.length())
  if descriptor < 0 {
    return Err(OpenFailed)
  }
  Ok({ path, descriptor, acquired: false, })
}

///|
/// Try to take the slot without waiting. `false` means another process (or a
/// descendant of an earlier holder) still holds it.
pub fn NativeExecutorSlot::try_acquire(
  self : NativeExecutorSlot,
) -> Result[Bool, NativeExecutorSlotIssue] {
  if self.descriptor < 0 {
    return Err(Closed)
  }
  match slot_try_lock_ffi(self.descriptor) {
    0 => {
      self.acquired = true
      Ok(true)
    }
    1 => Ok(false)
    _ => Err(LockFailed)
  }
}

///|
/// Start `executable` as the slot holder. The caller must hold the slot. The
/// lock passes to the child through the inherited descriptor, and this
/// process then closes its own copy, so the slot is held without a gap by the
/// child and its descendants only. On a spawn failure the caller keeps the
/// slot and nothing was started.
pub fn NativeExecutorSlot::spawn_holder(
  self : NativeExecutorSlot,
  executable : String,
  arguments : Array[String],
) -> Result[NativeExecutorSlotChild, NativeExecutorSlotIssue] {
  self.spawn_holder_reading(executable, arguments, -1)
}

///|
/// Start a holder whose standard input is the read end of a new channel.
/// This process retains the read end for queue inspection only; it never
/// consumes holder input. Both descriptors remain owned by the channel.
pub fn NativeExecutorSlot::spawn_holder_with_channel(
  self : NativeExecutorSlot,
  executable : String,
  arguments : Array[String],
) -> Result[
  (NativeExecutorSlotChild, NativeHolderChannel),
  NativeExecutorSlotIssue,
] {
  let ends = open_channel_ffi()
  if ends < 0 {
    return Err(SpawnFailed)
  }
  let read_end = ends >> 16
  let write_end = ends & 0xFFFF
  let spawned = self.spawn_holder_reading(executable, arguments, read_end)
  match spawned {
    Ok(child) =>
      Ok(
        (
          child,
          {
            descriptor: write_end,
            inspection_descriptor: read_end,
            child,
            pending_frame: None,
            offset: 0,
            close_unknown: false,
          },
        ),
      )
    Err(issue) => {
      ignore(slot_close_ffi(read_end))
      ignore(slot_close_ffi(write_end))
      Err(issue)
    }
  }
}

///|
fn NativeExecutorSlot::spawn_holder_reading(
  self : NativeExecutorSlot,
  executable : String,
  arguments : Array[String],
  input : Int32,
  scoped~ : NativeScopedExecutorHolder? = None,
  output~ : Int32 = -1,
) -> Result[NativeExecutorSlotChild, NativeExecutorSlotIssue] {
  if self.descriptor < 0 {
    return Err(Closed)
  }
  if !valid_path(executable) || arguments.length() > 255 {
    return Err(InvalidConfiguration)
  }
  match
    slot_verify_ffi(
      self.descriptor,
      @utf8.encode(self.path),
      @utf8.encode(self.path).length(),
    ) {
    0 => ()
    1 => return Err(Busy)
    2 => return Err(Replaced)
    _ => return Err(LockFailed)
  }
  let block : Array[Byte] = []
  for argument in [executable, ..arguments] {
    if argument.contains("\u{0}") {
      return Err(InvalidConfiguration)
    }
    for byte in @utf8.encode(argument) {
      block.push(byte)
    }
    block.push((0 : Byte))
  }
  let encoded_executable = @utf8.encode(executable)
  let encoded_arguments = Bytes::from_array(block)
  let pid = if output < 0 {
    slot_spawn_ffi(
      encoded_executable,
      encoded_executable.length(),
      encoded_arguments,
      encoded_arguments.length(),
      self.descriptor,
      NATIVE_EXECUTOR_SLOT_INHERITED_FD,
      input,
    )
  } else {
    slot_spawn_duplex_ffi(
      encoded_executable,
      encoded_executable.length(),
      encoded_arguments,
      encoded_arguments.length(),
      self.descriptor,
      NATIVE_EXECUTOR_SLOT_INHERITED_FD,
      input,
      output,
    )
  }
  self.record_spawn_result(pid, scoped)
}

///|
// One bookkeeping boundary for both original and selected physical launch.
fn NativeExecutorSlot::record_spawn_result(
  self : NativeExecutorSlot,
  pid : Int32,
  scoped : NativeScopedExecutorHolder?,
) -> Result[NativeExecutorSlotChild, NativeExecutorSlotIssue] {
  if pid <= 0 {
    return Err(SpawnFailed)
  }
  let close_status = slot_close_ffi(self.descriptor)
  self.descriptor = -1
  self.acquired = false
  let child = { pid, lifetime: @physical.ProcessLifetime::new(), }
  if scoped is Some(original) {
    original.child = Some(child)
    original.parent_close_unknown = close_status != 0
  }
  Ok(child)
}

///|
/// In a started holder: confirm that the inherited descriptor is the current
/// slot file named by `path` and that this process holds its lock. A holder
/// that cannot confirm this must not claim or start execution.
pub fn inherited_native_executor_slot(
  path : String,
) -> Result[NativeExecutorSlot, NativeExecutorSlotIssue] {
  if !valid_path(path) {
    return Err(InvalidConfiguration)
  }
  let encoded = @utf8.encode(path)
  match
    slot_verify_ffi(
      NATIVE_EXECUTOR_SLOT_INHERITED_FD,
      encoded,
      encoded.length(),
    ) {
    0 =>
      Ok({
        path,
        descriptor: NATIVE_EXECUTOR_SLOT_INHERITED_FD,
        acquired: true,
      })
    1 => Err(NotHeld)
    2 => Err(Replaced)
    _ => Err(NotHeld)
  }
}

///|
/// Release this process's hold on the slot. Descendants that inherited the
/// same description keep holding it until they exit.
pub fn NativeExecutorSlot::close(self : NativeExecutorSlot) -> Bool {
  if self.descriptor < 0 {
    return false
  }
  let closed = slot_close_ffi(self.descriptor) == 0
  self.descriptor = -1
  self.acquired = false
  closed
}

///|
/// Recheck an already-acquired/inherited description against the current
/// named private file. A fresh opener cannot acquire through this observer.
pub fn NativeExecutorSlot::verify_current_hold(
  self : NativeExecutorSlot,
) -> Result[Unit, NativeExecutorSlotIssue] {
  if self.descriptor < 0 {
    return Err(Closed)
  }
  if !self.acquired {
    return Err(NotHeld)
  }
  let encoded = @utf8.encode(self.path)
  match slot_verify_ffi(self.descriptor, encoded, encoded.length()) {
    0 => Ok(())
    1 => Err(NotHeld)
    2 => Err(Replaced)
    _ => Err(LockFailed)
  }
}

///|
pub fn NativeExecutorSlotChild::pid(self : NativeExecutorSlotChild) -> Int32 {
  self.pid
}

///|
/// Wait for the holder to end. With `block` false, `None` means it is still
/// running.
pub fn NativeExecutorSlotChild::wait(
  self : NativeExecutorSlotChild,
  block : Bool,
) -> Result[NativeExecutorSlotExit?, NativeExecutorSlotIssue] {
  self.lifetime
  .wait(
    () => {
      let status = slot_wait_ffi(self.pid, if block { 1 } else { 0 })
      if status < 0 {
        Err(-status)
      } else if status == 512 {
        Ok(None)
      } else if status < 256 {
        Ok(Some(Exited(status)))
      } else {
        Ok(Some(Signaled(status - 256)))
      }
    },
    error => error == slot_interrupted_errno_ffi(),
  )
  .map_err(_ => WaitFailed)
}

///|
/// Ask the holder to stop (SIGTERM). This does not prove that it stopped;
/// only the slot lock does.
pub fn NativeExecutorSlotChild::terminate(
  self : NativeExecutorSlotChild,
) -> Bool {
  self.lifetime.signal(() => slot_signal_ffi(self.pid, term_signal_ffi()) == 0)
}

///|
pub fn native_current_executable() -> Result[String, NativeExecutorSlotIssue] {
  let path = @utf8.decode_lossy(current_executable_ffi())
  if path.is_empty() {
    Err(InvalidConfiguration)
  } else {
    Ok(path)
  }
}

///|
extern "C" fn ignore_sigpipe_ffi() -> Unit = "actql_executor_slot_ignore_sigpipe"

///|
extern "C" fn term_signal_ffi() -> Int32 = "actql_executor_slot_term_signal"

///|
extern "C" fn int_signal_ffi() -> Int32 = "actql_executor_slot_int_signal"

///|
extern "C" fn register_termination_signal_ffi(signal : Int32) -> Int32 = "actql_executor_slot_register_termination_signal"

///|
extern "C" fn termination_requested_ffi() -> Int32 = "actql_executor_slot_termination_requested"

///|
/// Record SIGTERM and SIGINT instead of exiting at once, so a resident loop
/// can stop taking work while its running work finishes or is settled.
pub fn install_native_termination_request() -> Bool {
  ignore_sigpipe_ffi()
  register_termination_signal_ffi(term_signal_ffi()) == 0 &&
  register_termination_signal_ffi(int_signal_ffi()) == 0
}

///|
pub fn native_termination_requested() -> Bool {
  termination_requested_ffi() != 0
}

///|
/// Wait, returning early when termination is requested.
pub fn native_wait_milliseconds(milliseconds : Int32) -> Unit {
  ignore(@blocking_clock.pause(milliseconds, native_termination_requested))
}

///|
#borrow(path, line)
extern "C" fn append_line_ffi(
  path : Bytes,
  path_length : Int32,
  line : Bytes,
  line_length : Int32,
) -> Int32 = "actql_executor_slot_append_line"

///|
/// Append `line` and a newline to `path` and sync it before returning.
pub fn native_append_evidence_line(path : String, line : String) -> Bool {
  if !valid_path(path) || line.contains("\n") {
    return false
  }
  let encoded_path = @utf8.encode(path)
  let encoded_line = @utf8.encode(line)
  append_line_ffi(
    encoded_path,
    encoded_path.length(),
    encoded_line,
    encoded_line.length(),
  ) ==
  0
}

///|
/// Write a progress line without buffering. The first call includes the
/// newline, preserving atomic writes for a line that fits in PIPE_BUF.
pub fn native_write_progress_line(line : String) -> Bool {
  let encoded = @utf8.encode(line + "\n")
  let interrupted = slot_interrupted_errno_ffi()
  @physical.write_all_with_progress(
    1,
    encoded[:],
    (descriptor, bytes, offset, length) => {
      let count = channel_write_once_ffi(
        descriptor,
        bytes,
        offset + length,
        offset,
      )
      if count < 0 {
        Err(-count)
      } else {
        Ok(count)
      }
    },
    interrupted=Some(error => error == interrupted),
  )
  is Ok(_)
}

///|
/// False once this process handed the slot to a holder or closed it.
pub fn NativeExecutorSlot::is_open(self : NativeExecutorSlot) -> Bool {
  self.descriptor >= 0
}

///|
extern "C" fn open_channel_ffi() -> Int32 = "actql_executor_slot_open_channel"

///|
#borrow(line)
extern "C" fn channel_write_once_ffi(
  descriptor : Int32,
  line : Bytes,
  length : Int32,
  offset : Int32,
) -> Int32 = "actql_executor_slot_channel_write"

///|
extern "C" fn channel_unread_ffi(descriptor : Int32) -> Int32 = "actql_executor_slot_channel_unread"

///|
extern "C" fn channel_again_errno_ffi() -> Int32 = "actql_executor_slot_again_errno"

///|
extern "C" fn channel_would_block_errno_ffi() -> Int32 = "actql_executor_slot_would_block_errno"

///|
fn write_channel_suffix(
  descriptor : Int32,
  inspection : Int32,
  frame : Bytes,
  length : Int32,
  offset : Int32,
) -> Int32 {
  if descriptor < 0 || inspection < 0 || offset < 0 || offset >= length {
    return -1
  }
  if offset == 0 && channel_unread_ffi(inspection) != 0 {
    return -2
  }
  let interrupted = slot_interrupted_errno_ffi()
  match
    @physical.retry_interrupted(
      () => {
        let count = channel_write_once_ffi(descriptor, frame, length, offset)
        if count <= 0 {
          Err(-count)
        } else {
          Ok(count)
        }
      },
      error => error == interrupted,
    ) {
    Ok(count) => count
    Err(error) if error == channel_again_errno_ffi() ||
      error == channel_would_block_errno_ffi() => -2
    Err(_) => -1
  }
}

///|
#external
priv type NativeHolderSignalMask

///|
extern "C" fn begin_input_ffi() -> NativeHolderSignalMask = "actql_executor_slot_begin_input"

///|
extern "C" fn has_input_mask_ffi(mask : NativeHolderSignalMask) -> Bool = "actql_executor_slot_has_input_mask"

///|
extern "C" fn wait_input_ffi(mask : NativeHolderSignalMask) -> Int32 = "actql_executor_slot_wait_input"

///|
extern "C" fn read_input_byte_ffi() -> Int32 = "actql_executor_slot_read_input_byte"

///|
extern "C" fn end_input_ffi(mask : NativeHolderSignalMask) -> Int32 = "actql_executor_slot_end_input"

///|
extern "C" fn take_cleanup_wake_ffi() -> Bool = "actql_executor_slot_take_cleanup_wake"

///|
extern "C" fn suspend_for_cleanup_ffi(mask : NativeHolderSignalMask) -> Int32 = "actql_executor_slot_suspend_for_cleanup"

///|
/// Consume an observed transport wake while watched signals are blocked.
/// The physical suspend atomically enables their delivery while waiting.
pub fn wait_native_cleanup_signal() -> Bool {
  let mask = begin_input_ffi()
  if !has_input_mask_ffi(mask) {
    return false
  }
  let interrupted = -slot_interrupted_errno_ffi()
  let observed = for ;; {
    if take_cleanup_wake_ffi() {
      break true
    }
    if suspend_for_cleanup_ffi(mask) != interrupted {
      break false
    }
  }
  let restored = end_input_ffi(mask) == 0
  observed && restored
}

///|
/// The control process's end of a channel to one holder.
struct NativeHolderChannel {
  mut descriptor : Int32
  mut inspection_descriptor : Int32
  child : NativeExecutorSlotChild
  mut pending_frame : (String, Bytes)?
  mut offset : Int32
  mut close_unknown : Bool
}

///|
/// Send one line when no prior frame is unread and the child is observed live.
/// The selected frame survives busy/partial writes without interleaving a new
/// frame, including backpressure before its first byte was written.
/// False means no confirmed relay (busy/unavailable/invalid), never stop or
/// cleanup evidence. Remote responsibility remains with its existing Owner.
pub fn NativeHolderChannel::send(
  self : NativeHolderChannel,
  line : String,
) -> Bool {
  if self.descriptor < 0 || line.contains("\n") {
    return false
  }
  match self.child.wait(false) {
    Ok(None) => ()
    _ => return false
  }
  let (original, encoded) = match self.pending_frame {
    Some(frame) => frame
    None => (line, @utf8.encode(line + "\n"))
  }
  let written = write_channel_suffix(
    self.descriptor,
    self.inspection_descriptor,
    encoded,
    encoded.length(),
    self.offset,
  )
  if written == -2 {
    self.pending_frame = Some((original, encoded))
  }
  if written < 0 {
    return false
  }
  self.offset += written
  if self.offset == encoded.length() {
    self.pending_frame = None
    self.offset = 0
    original == line
  } else {
    self.pending_frame = Some((original, encoded))
    false
  }
}

///|
/// Acknowledges only these descriptors, not child/descendant stop, report ACK
/// or retirement of the retained frame/Channel aliases. A consumed close with
/// missing confirmation remains Unknown; never close a reused raw FD again.
pub fn NativeHolderChannel::close(self : NativeHolderChannel) -> Bool {
  if self.descriptor >= 0 {
    let original = self.descriptor
    self.descriptor = -1
    if slot_close_ffi(original) != 0 {
      self.close_unknown = true
    }
  }
  if self.inspection_descriptor >= 0 {
    let original = self.inspection_descriptor
    self.inspection_descriptor = -1
    if slot_close_ffi(original) != 0 {
      self.close_unknown = true
    }
  }
  !self.close_unknown
}

///|
/// One line a holder read from its channel.
pub(all) enum NativeHolderInput {
  InputLine(String)
  InputEnded
  InputInvalid
}

///|
/// In a holder: block until the next line from the control process.
pub fn native_read_holder_input(max_bytes : Int32) -> NativeHolderInput {
  let mask = begin_input_ffi()
  if !has_input_mask_ffi(mask) {
    return InputInvalid
  }
  let interrupted = slot_interrupted_errno_ffi()
  let frame = @physical.read_delimited_process_frame(
    () => {
      @physical.retry_interrupted(
        () => {
          if native_termination_requested() {
            return Err(0)
          }
          let ready = wait_input_ffi(mask)
          if ready <= 0 {
            return Err(-ready)
          }
          if native_termination_requested() {
            return Err(0)
          }
          let byte = read_input_byte_ffi()
          if byte < 0 {
            Err(-byte)
          } else if byte == 256 {
            Ok(None)
          } else {
            Ok(Some(byte.to_byte()))
          }
        },
        error => error == interrupted,
      )
    },
    max_bytes.max(1),
    b'\n',
  )
  if end_input_ffi(mask) != 0 {
    return InputInvalid
  }
  match frame {
    ProcessFrame(bytes) => InputLine(@utf8.decode_lossy(bytes))
    ProcessEnd => InputEnded
    ProcessFrameTooLarge | ProcessReadFailed(_) => InputInvalid
  }
}

///|
extern "C" fn kill_self_ffi() -> Int32 = "actql_executor_slot_kill_self"

///|
/// Acceptance evidence only: end this process at once with SIGKILL, running
/// no cleanup.
pub fn native_kill_self() -> Unit {
  ignore(kill_self_ffi())
}
