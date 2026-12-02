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
  mut exit : NativeExecutorSlotExit?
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
  let child = { pid, exit: None, }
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
  if self.exit is Some(exit) {
    return Ok(Some(exit))
  }
  let status = slot_wait_ffi(self.pid, if block { 1 } else { 0 })
  let exit = if status == -2 {
    return Ok(None)
  } else if status >= 0 && status < 256 {
    Exited(status)
  } else if status >= 256 {
    Signaled(status - 256)
  } else {
    return Err(WaitFailed)
  }
  self.exit = Some(exit)
  Ok(Some(exit))
}

///|
/// Ask the holder to stop (SIGTERM). This does not prove that it stopped;
/// only the slot lock does.
pub fn NativeExecutorSlotChild::terminate(
  self : NativeExecutorSlotChild,
) -> Bool {
  self.exit is None && slot_signal_ffi(self.pid, 15) == 0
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
extern "C" fn install_termination_ffi() -> Int32 = "actql_executor_slot_install_termination"

///|
extern "C" fn termination_requested_ffi() -> Int32 = "actql_executor_slot_termination_requested"

///|
extern "C" fn sleep_ms_ffi(milliseconds : Int32) = "actql_executor_slot_sleep_ms"

///|
/// Record SIGTERM and SIGINT instead of exiting at once, so a resident loop
/// can stop taking work while its running work finishes or is settled.
pub fn install_native_termination_request() -> Bool {
  install_termination_ffi() == 0
}

///|
pub fn native_termination_requested() -> Bool {
  termination_requested_ffi() != 0
}

///|
/// Wait, returning early when termination is requested.
pub fn native_wait_milliseconds(milliseconds : Int32) -> Unit {
  sleep_ms_ffi(milliseconds)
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
#borrow(line)
extern "C" fn write_stdout_line_ffi(line : Bytes, length : Int32) -> Int32 = "actql_executor_slot_write_stdout_line"

///|
/// Write one progress line to standard output without buffering. The line
/// and its newline go out in one write, so lines from the control process and
/// its holder sharing the output never interleave.
pub fn native_write_progress_line(line : String) -> Bool {
  let encoded = @utf8.encode(line + "\n")
  write_stdout_line_ffi(encoded, encoded.length()) == 0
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
extern "C" fn channel_write_ffi(
  descriptor : Int32,
  inspection_descriptor : Int32,
  line : Bytes,
  length : Int32,
  offset : Int32,
) -> Int32 = "actql_executor_slot_channel_write"

///|
extern "C" fn read_input_line_ffi(max_bytes : Int32) -> Bytes = "actql_executor_slot_read_input_line"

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
  let written = channel_write_ffi(
    self.descriptor,
    self.inspection_descriptor,
    encoded,
    encoded.length(),
    self.offset,
  )
  if written == -2 {
    self.pending_frame = Some((original, encoded))
    return false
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
  let bytes = read_input_line_ffi(max_bytes)
  if bytes.length() < 1 {
    return InputInvalid
  }
  match bytes[0] {
    b'L' => {
      let line = Bytes::from_array(
        Array::makei(bytes.length() - 1, index => bytes[index + 1]),
      )
      InputLine(@utf8.decode_lossy(line))
    }
    b'E' => InputEnded
    _ => InputInvalid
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
