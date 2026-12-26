///|
fn native_project_directory_workspace() -> Int64 {
  // The recursive walk retains at most one Root/stream, current component and
  // prefix per level. The file reader reuses a single bounded chunk.
  33L * (3L * 4096L + 4096L) + 4L * 65536L
}

///|
priv struct NativeProjectDirectoryWalk {
  limits : @local_host.NativeLocalProjectDirectoryLimits
  content : Bool
  cleanup : Array[() -> Bool]
  mut read_bytes : Int64
}

///|
priv suberror NativeProjectDirectoryRefused {
  NativeProjectDirectoryRefused
}

///|
fn NativeProjectDirectoryWalk::retire_last(self : Self) -> Bool {
  guard self.cleanup.last() is Some(close) && close() else { return false }
  ignore(self.cleanup.pop())
  true
}

///|
fn open_native_project_directory(
  path : String,
  content : Bool,
  current : () -> Bool,
  limits : @local_host.NativeLocalProjectDirectoryLimits,
) -> @local_host.NativeLocalProjectDirectory {
  let cleanup = []
  let stopping = Ref(false)
  let entered = Ref(false)
  let walk : NativeProjectDirectoryWalk = {
    limits,
    content,
    cleanup,
    read_bytes: limits.read_bytes.to_int64(),
  }
  let close = () => {
    stopping.val = true
    while !cleanup.is_empty() {
      if !walk.retire_last() {
        return false
      }
    }
    true
  }
  {
    list: async fn(check_project, accept) noraise {
      guard !entered.val && !stopping.val && current() && check_project() else {
        return false
      }
      entered.val = true
      let start = local_monotonic_now()
      guard start >= 0L else { return false }
      let check = () => {
        let now = local_monotonic_now()
        !stopping.val &&
        current() &&
        now >= start &&
        now - start <= limits.duration_ms.to_int64()
      }
      let root = @local_filesystem.open_root_in_current_read_context_with_custody(
        path, 512,
      )
      try {
        @physical.walk_project_directory(
          walk.cursor(root, check, accept),
          {
            depth: limits.depth,
            path_bytes: limits.path_bytes,
            entries: limits.entries.to_int64(),
            files: limits.files.to_int64(),
            examined_bytes: limits.examined_bytes.to_int64(),
          },
          () => (),
          select_file=Some(limits.select_file),
        )
        check() && check_project()
      } catch {
        _ => false
      }
    },
    close: () => close(),
    retry_close: close,
  }
}

///|
fn NativeProjectDirectoryWalk::cursor(
  self : Self,
  opened : Result[
    @local_filesystem.Root,
    @local_filesystem.NativeRootOpenFailure,
  ],
  check : () -> Bool,
  accept : (String, String, Int64, Int64, Int32) -> Bool,
) -> @physical.ProjectDirectoryCursor raise NativeProjectDirectoryRefused {
  let root = match opened {
    Ok(root) => root
    Err(failure) => {
      self.cleanup.push(() => failure.retry_cleanup() is Ok(_))
      raise NativeProjectDirectoryRefused
    }
  }
  let return_stream : Ref[() -> Unit] = Ref(() => ())
  self.cleanup.push(() => {
    (return_stream.val)()
    root.close() is Ok(_)
  })
  guard check() &&
    root.observe_directory() is Ok(directory) &&
    root.open_file_name_cursor() is Ok(stream) else {
    raise NativeProjectDirectoryRefused
  }
  return_stream.val = () => ignore(stream.close())
  {
    next: () => {
      guard stream.next() is Ok(name) &&
        (name is None || (check() && directory.check_current() is Ok(_))) else {
        raise NativeProjectDirectoryRefused
      }
      name
    },
    kind: name => {
      match root.directory_entry_kind(name) {
        Ok(Some(Directory)) => @physical.Directory
        Ok(Some(File)) => @physical.File
        Ok(None) => @physical.Other
        Err(_) => raise NativeProjectDirectoryRefused
      }
    },
    child: name => {
      self.cursor(
        root.open_directory_component_with_custody(name),
        check,
        accept,
      )
    },
    file: (name, relative) => {
      guard self.observe(root, name, relative, check, accept) is Ok(_) else {
        raise NativeProjectDirectoryRefused
      }
    },
    abort: () => ignore(stream.close()),
    close: () => {
      guard stream.close() is Ok(_) &&
        check() &&
        directory.check_current() is Ok(_) &&
        self.retire_last() else {
        raise NativeProjectDirectoryRefused
      }
    },
  }
}

///|
fn NativeProjectDirectoryWalk::observe(
  self : Self,
  root : @local_filesystem.Root,
  name : String,
  relative : String,
  check : () -> Bool,
  accept : (String, String, Int64, Int64, Int32) -> Bool,
) -> Result[Unit, Unit] {
  guard root.observe_file_component(name) is Ok(observation) &&
    observation.generation() is Ok({ size, .. }) &&
    observation.modified() is Ok((seconds, nanos)) else {
    return Err(())
  }
  let reader = match observation.open_reader_with_custody() {
    Ok(reader) => {
      self.cleanup.push(() => reader.close() is Ok(_))
      reader
    }
    Err(failure) => {
      self.cleanup.push(() => failure.retry_cleanup() is Ok(_))
      return Err(())
    }
  }
  let version = if self.content {
    guard size >= 0L &&
      size <= self.limits.file_bytes.to_int64() &&
      size <= self.read_bytes else {
      return Err(())
    }
    self.read_bytes -= size
    native_project_directory_content_version(reader, size, check)
  } else {
    let wire = @physical.project_file_metadata_version_wire(
      size,
      seconds,
      nanos.to_int64(),
    )
    Some("sha256:" + @sha.hex(wire))
  }
  guard version is Some(version) &&
    check() &&
    observation.check_reader(reader) is Ok(_) &&
    observation.check_current() is Ok(_) &&
    accept(relative, version, size, seconds, nanos) &&
    self.retire_last() else {
    return Err(())
  }
  Ok(())
}

///|
fn native_project_directory_content_version(
  reader : @local_filesystem.Reader,
  size : Int64,
  current : () -> Bool,
) -> String? {
  let hasher = @sha.hasher()
  let mut remaining = size
  while current() {
    guard reader.next(65536) is Ok(chunk) else { return None }
    remaining -= chunk.bytes.length().to_int64()
    guard remaining >= 0L else { return None }
    @sha.update(hasher, chunk.bytes) catch {
      _ => return None
    }
    if chunk.eof {
      guard remaining == 0L else { return None }
      return Some("sha256:" + @sha.finish_hex(hasher)) catch { _ => None }
    }
  }
  None
}
