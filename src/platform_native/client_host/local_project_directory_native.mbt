///|
#cfg(target="native")
pub fn NativeLocalFileRun::prepare_native_project_directory(
  self : Self,
  journal : NativeLocalJournalCapture,
  environment : @checked.CheckEnvironment,
  principal : String,
  scope : String,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  )?,
  NativeLocalFilePreparationIssue,
] {
  guard journal.opening is JournalAcquired(host) else {
    return Err(Environment)
  }
  if host.session.retained_product.bind(product => product.operator_source)
    is Some(_) {
    return Ok(None)
  }
  let visible = (connection, resource) => {
    journal.authorize_in_original_read({
      principal,
      connection,
      resource,
      operation: "read",
    })
    is Ok(@authorization.Allow(_))
  }
  journal
  .prepare_project_listings(
    open_native_project_directory,
    environment,
    principal,
    scope,
    visible,
    physical_workspace=native_project_directory_workspace(),
  )
  .map_err(_ => Environment)
  .map(result => {
    result.map(prepared => {
      self.project_site = Some(prepared.site)
      (
        prepared.check.environment,
        prepared.check.prepared,
        prepared.check.publication,
      )
    })
  })
}

///|
#cfg(target="native")
fn native_project_directory_workspace() -> Int64 {
  // The recursive walk retains at most one Root/stream, current component and
  // prefix per level. The file reader reuses a single bounded chunk.
  33L * (3L * 4096L + 4096L) + 4L * 65536L
}

///|
#cfg(target="native")
priv struct NativeProjectDirectoryWalk {
  limits : NativeLocalProjectDirectoryLimits
  content : Bool
  cleanup : Array[() -> Bool]
  mut entries : Int64
  mut names_bytes : Int32
  mut files : Int32
  mut read_bytes : Int64
}

///|
#cfg(target="native")
fn NativeProjectDirectoryWalk::retire_last(self : Self) -> Bool {
  guard self.cleanup.last() is Some(close) && close() else { return false }
  ignore(self.cleanup.pop())
  true
}

///|
#cfg(target="native")
fn open_native_project_directory(
  path : String,
  content : Bool,
  current : () -> Bool,
  limits : NativeLocalProjectDirectoryLimits,
) -> NativeLocalProjectDirectory {
  let cleanup = []
  let stopping = Ref(false)
  let entered = Ref(false)
  let walk : NativeProjectDirectoryWalk = {
    limits,
    content,
    cleanup,
    entries: limits.entries.to_int64(),
    names_bytes: limits.examined_bytes,
    files: limits.files,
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
    list: fn(check_project, accept) {
      guard !entered.val && !stopping.val && current() && check_project() else {
        return false
      }
      entered.val = true
      let start = native_file_monotonic_now()
      guard start >= 0L else { return false }
      let check = () => {
        let now = native_file_monotonic_now()
        !stopping.val &&
        current() &&
        now >= start &&
        now - start <= limits.duration_ms.to_int64()
      }
      let root = match
        @filesystem.open_root_in_current_read_context_with_custody(path, 512) {
        Ok(root) => {
          cleanup.push(() => root.close() is Ok(_))
          root
        }
        Err(failure) => {
          cleanup.push(() => failure.retry_cleanup() is Ok(_))
          return false
        }
      }
      walk.visit(root, "", 0, check, accept) is Ok(_) &&
      check() &&
      check_project()
    },
    close: () => close(),
    retry_close: close,
  }
}

///|
#cfg(target="native")
fn NativeProjectDirectoryWalk::visit(
  self : Self,
  root : @filesystem.Root,
  prefix : String,
  depth : Int32,
  check : () -> Bool,
  accept : (String, String, Int64, Int64, Int32, String) -> Bool,
) -> Result[Unit, Unit] {
  guard depth <= self.limits.depth &&
    check() &&
    root.observe_directory() is Ok(directory) else {
    return Err(())
  }
  let scanned = root.scan_file_names(self.entries, name => {
    guard check() && directory.check_current() is Ok(_) else { return Err(()) }
    let relative = prefix + name
    let name_bytes = @utf8.encode(name).length()
    self.entries -= 1L
    guard self.entries >= 0L &&
      name_bytes <= self.names_bytes &&
      @utf8.encode(relative).length() <= self.limits.path_bytes else {
      return Err(())
    }
    self.names_bytes -= name_bytes
    let folded = name.to_lower()
    if folded == ".actql-publication-owner.sqlite3" ||
      folded == ".actql-publication-owner.sqlite3-journal" {
      return Ok(())
    }
    match root.directory_entry_kind(name) {
      Ok(Some(Directory)) => {
        guard depth < self.limits.depth else { return Err(()) }
        let child = match root.open_directory_component_with_custody(name) {
          Ok(root) => {
            self.cleanup.push(() => root.close() is Ok(_))
            root
          }
          Err(failure) => {
            self.cleanup.push(() => failure.retry_cleanup() is Ok(_))
            return Err(())
          }
        }
        self.visit(child, relative + "/", depth + 1, check, accept)
      }
      Ok(Some(File)) => self.observe(root, name, relative, check, accept)
      Ok(None) => Ok(())
      Err(_) => Err(())
    }
  })
  guard scanned is Ok(Ok(_)) &&
    check() &&
    directory.check_current() is Ok(_) &&
    self.retire_last() else {
    return Err(())
  }
  Ok(())
}

///|
#cfg(target="native")
fn NativeProjectDirectoryWalk::observe(
  self : Self,
  root : @filesystem.Root,
  name : String,
  relative : String,
  check : () -> Bool,
  accept : (String, String, Int64, Int64, Int32, String) -> Bool,
) -> Result[Unit, Unit] {
  guard self.files > 0 &&
    root.observe_file_component(name) is Ok(observation) &&
    observation.generation() is Ok({ size, .. }) else {
    return Err(())
  }
  self.files -= 1
  let (seconds, nanos) = observation.modified()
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
    let wire = "{\"size\":\"\{size}\",\"modifiedSeconds\":\"\{seconds}\",\"modifiedNanos\":\"\{nanos}\"}"
    Some("sha256:" + @sha.hex(@utf8.encode(wire)))
  }
  guard version is Some(version) &&
    check() &&
    observation.check_reader(reader) is Ok(_) &&
    observation.check_current() is Ok(_) &&
    accept(
      relative,
      version,
      size,
      seconds,
      nanos,
      native_project_file_media(name),
    ) &&
    self.retire_last() else {
    return Err(())
  }
  Ok(())
}

///|
#cfg(target="native")
fn native_project_directory_content_version(
  reader : @filesystem.Reader,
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

///|
#cfg(target="native")
fn native_project_file_media(name : String) -> String {
  let dot = name.rev_find(".")
  let extension = match dot {
    Some(index) => name[index + 1:].to_owned().to_lower()
    None => ""
  }
  match extension {
    "txt" => "text/plain"
    "md" => "text/markdown"
    "csv" => "text/csv"
    "json" => "application/json"
    "jsonl" => "application/x-ndjson"
    "pdf" => "application/pdf"
    "png" => "image/png"
    "jpg" | "jpeg" => "image/jpeg"
    "xml" => "application/xml"
    _ => "application/octet-stream"
  }
}
