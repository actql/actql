///|
// One approved destination borrows its installed collection and exact row.
// Keep every acquired Root until the original transfer has returned.
priv struct LocalProjectFileStoreDestination {
  installation : LocalProjectFileStoreInstallation
  request : LocalProjectFileSavedStoreRequest
  roots : Array[@local_filesystem.Root]
  mut open_failure : @local_filesystem.NativeRootOpenFailure?
}

///|
fn local_project_file_store_destination_capacity(
  root : String,
  relative : String,
  diagnostics : Int,
) -> (@execution.ExecutionCapacity, Int64)? {
  guard @scalar.admit_utf8_length(root, 4096) is Ok(root_bytes) &&
    root_bytes > 0 &&
    @scalar.admit_utf8_length(
      relative,
      local_project_file_declaration_limits.max_path_bytes,
    )
    is Ok(relative_bytes) &&
    relative_bytes > 0 else {
    return None
  }
  let mut roots = 1
  for index in 0..<relative.length() {
    if relative[index].to_int() == 47 {
      roots += 1
    }
  }
  if roots > 128 {
    return None
  }
  // C retains at most one 4096-byte pathname per Root. Every parent
  // can stay live through failed acquisition/close; one open scratch peaks.
  let named_bytes = if roots == 1 {
    root_bytes
  } else {
    Int::min(4096, root_bytes + 1 + relative_bytes)
  }
  guard local_project_file_directory_root_extent_for_bytes(
      named_bytes, diagnostics,
    )
    is Some((root_retained, root_peak)) &&
    @local_filesystem.native_filesystem_read_layout() is Some(layout) &&
    @local_filesystem.native_directory_observation_payload_bytes() is Some(stat) &&
    @execution.preparation_representation_cost({
      record_headers: 10L + 3L * roots.to_int64(),
      reference_slots: 15L + 6L * roots.to_int64(),
      scalar_words: 8L + 5L * roots.to_int64(),
      // Borrow the approved path; allow the component views, child names,
      // final basename and bounded source/failure wrappers to overlap.
      owned_utf16_units: 2L * relative_bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @execution.checked_preparation_add_product(
      controls,
      roots.to_int64(),
      root_retained,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      controls + root_peak,
      roots.to_int64() - 1L,
      root_retained,
    )
    is Some(peak) &&
    @execution.execution_capacity(retained, Int64::max(retained, peak))
    is Some(capacity) else {
    return None
  }
  let (header, unit, terminator, array_header, pointer) = @initial_bootstrap.native_managed_value_layout()
  if header <= 0L || unit != 2L || terminator != unit || pointer < 4L {
    return None
  }
  let native = Int64::max(
      layout.root_payload_bytes,
      Int64::max(layout.acquisition_payload_bytes, stat),
    ) +
    layout.external_object_overhead_bytes
  let raw = Int64::max(
    native,
    Int64::max(
      array_header + 4L * roots.to_int64() * pointer,
      header + 2L * (named_bytes.to_int64() + diagnostics.to_int64() + 2L),
    ),
  )
  Some((capacity, raw))
}

///|
fn LocalProjectFileStoreDestination::open_in_current_scope(
  self : Self,
  current : () -> Bool,
  diagnostics : Int,
) -> Result[
  (@local_filesystem.Root, @local_filesystem.NativeFileOwnership, String),
  @local_filesystem.NativeFilesystemIssue,
] {
  if !self.roots.is_empty() || self.open_failure is Some(_) || !current() {
    return Err(GenerationMismatch)
  }
  let selected = self.installation.target.root
  let path = self.request.path
  guard local_file_store_request_path_valid(path) else {
    return Err(InvalidName)
  }
  let parts = path.split("/").to_array()
  let basename = parts[parts.length() - 1].to_owned()
  let root = match
    @local_filesystem.open_root_in_current_read_context_with_custody(
      selected, diagnostics,
    ) {
    Ok(value) => value
    Err(failure) => {
      self.open_failure = Some(failure)
      return Err(failure.issue())
    }
  }
  self.roots.push(root)
  if !current() {
    return Err(GenerationMismatch)
  }
  // Before descent, check the installed collection independently. For a
  // flat target the final named-parent observation is this same check.
  if parts.length() > 1 {
    match root.observe_directory() {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let mut parent = root
  for index in 0..<(parts.length() - 1) {
    if !current() {
      return Err(GenerationMismatch)
    }
    let component = parts[index].to_owned()
    match parent.open_child_with_custody(component) {
      Ok(value) => {
        self.roots.push(value)
        parent = value
      }
      Err(failure) => {
        self.open_failure = Some(failure)
        return Err(failure.issue())
      }
    }
  }
  if !current() {
    return Err(GenerationMismatch)
  }
  let directory = match parent.observe_directory() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match directory.identity() {
    Ok(identity) if current() => Ok((parent, identity, basename))
    Ok(_) => Err(GenerationMismatch)
    Err(issue) => Err(issue)
  }
}

///|
// The caller first retires its original Writer/transfer. A failed open or
// close leaves the exact same Root or failure handle for cleanup retry.
fn LocalProjectFileStoreDestination::close(
  self : Self,
) -> Result[Unit, LocalCommandPreparationIssue] {
  if self.open_failure is Some(failure) {
    match failure.retry_cleanup() {
      Ok(_) => self.open_failure = None
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
    }
  }
  while self.roots.last() is Some(root) {
    match root.close() {
      Ok(_) => self.roots.pop() |> ignore
      Err(issue) => return Err(CommandFilesystemCleanup(issue))
    }
  }
  self.roots.shrink_to_fit()
  Ok(())
}
