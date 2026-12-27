///|
struct NativeDirectoryObservation {
  root : Root
  stat : @physical_operations.FileInformation
}

///|
fn Root::observe_named_directory_stat(
  self : Root,
) -> Result[@physical_operations.FileInformation, NativeFilesystemIssue] {
  guard !self.closed else { return Err(GenerationMismatch) }
  (self.primitives.real_path)(self.path).bind(canonical => {
    guard canonical == self.path else { return Err(GenerationMismatch) }
    (self.primitives.name_info)(self.path).bind(observed => {
      guard observed is Some(stat) &&
        local_mode_is(stat, 0o040000U) &&
        stat.links > 0UL &&
        local_owner(stat) == self.original &&
        (
          !self.private ||
          (
            stat.owner == self.primitives.effective_user &&
            (stat.mode & 0o777U) == 0o700U
          )
        ) else {
        return Err(GenerationMismatch)
      }
      Ok(stat)
    })
  })
}

///|
pub fn Root::observe_directory(
  self : Root,
) -> Result[NativeDirectoryObservation, NativeFilesystemIssue] {
  self.observe_named_directory_stat().map(stat => { root: self, stat, })
}

///|
pub fn NativeDirectoryObservation::check_current(
  self : NativeDirectoryObservation,
) -> Result[Unit, NativeFilesystemIssue] {
  self.root
  .observe_named_directory_stat()
  .bind(stat => {
    if stat.mode == self.stat.mode &&
      stat.owner == self.stat.owner &&
      stat.group == self.stat.group {
      Ok(())
    } else {
      Err(GenerationMismatch)
    }
  })
}

///|
pub fn NativeDirectoryObservation::identity(
  self : NativeDirectoryObservation,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  self.check_current().map(_ => local_owner(self.stat))
}

///|
struct NativeFileObservation {
  root : Root
  name : String
  stat : @physical_operations.FileInformation
}

///|
fn managed_file_stat_matches(
  original : @physical_operations.FileInformation,
  current : @physical_operations.FileInformation,
) -> Bool {
  local_mode_is(current, 0o100000U) &&
  current.links > 0UL &&
  local_generation(original) == local_generation(current) &&
  original.mode == current.mode &&
  original.owner == current.owner &&
  original.group == current.group &&
  original.links == current.links &&
  original.modified.seconds == current.modified.seconds &&
  original.modified.nanoseconds == current.modified.nanoseconds &&
  original.changed.seconds == current.changed.seconds &&
  original.changed.nanoseconds == current.changed.nanoseconds
}

///|
pub fn Root::observe_file(
  self : Root,
  name : String,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  self.observe_named_file(name, false)
}

///|
pub fn Root::observe_file_component(
  self : Root,
  name : String,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  self.observe_named_file(name, true)
}

///|
fn Root::observe_named_file(
  self : Root,
  name : String,
  ordinary : Bool,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  self
  .child_path(name, ordinary~)
  .bind(self.primitives.name_info)
  .bind(value => {
    guard value is Some(stat) &&
      local_mode_is(stat, 0o100000U) &&
      stat.links > 0UL else {
      return Err(GenerationMismatch)
    }
    Ok({ root: self, name, stat, })
  })
}

///|
pub fn NativeFileObservation::generation(
  self : NativeFileObservation,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Ok(local_generation(self.stat))
}

///|
pub fn NativeFileObservation::mode(
  self : NativeFileObservation,
) -> Result[Int32, NativeFilesystemIssue] {
  Ok((self.stat.mode & 0o7777U).reinterpret_as_int())
}

///|
pub fn NativeFileObservation::check_current(
  self : NativeFileObservation,
) -> Result[Unit, NativeFilesystemIssue] {
  self.root
  .observe_file_component(self.name)
  .bind(current => {
    if managed_file_stat_matches(self.stat, current.stat) {
      Ok(())
    } else {
      Err(GenerationMismatch)
    }
  })
}

///|
pub fn NativeFileObservation::open_reader_with_custody(
  self : NativeFileObservation,
) -> Result[Reader, NativeReaderOpenFailure] {
  self
  .check_current()
  .map_err(reader_open_failure)
  .bind(_ => {
    self.root
    .open_file_reader_with_custody(self.name, local_generation(self.stat))
    .bind(reader => {
      match self.check_reader(reader) {
        Ok(_) => Ok(reader)
        Err(issue) => {
          let failure : NativeReaderOpenFailure = {
            original_issue: issue,
            reader: Some(reader),
          }
          ignore(failure.retry_cleanup())
          Err(failure)
        }
      }
    })
  })
}

///|
pub fn NativeFileObservation::check_reader(
  self : NativeFileObservation,
  reader : Reader,
) -> Result[Unit, NativeFilesystemIssue] {
  guard physical_equal(self.root, reader.root) &&
    !reader.closed &&
    reader.close_failure is None else {
    return Err(GenerationMismatch)
  }
  self
  .check_current()
  .bind(_ => {
    (self.root.primitives.descriptor_info)(reader.descriptor).bind(opened => {
      if managed_file_stat_matches(self.stat, opened) {
        Ok(())
      } else {
        Err(GenerationMismatch)
      }
    })
  })
}

///|
pub fn NativeFileObservation::modified(
  self : Self,
) -> Result[(Int64, Int32), NativeFilesystemIssue] {
  Ok((self.stat.modified.seconds, self.stat.modified.nanoseconds))
}

///|
/// Classify the named entry with the installed non-following stat port.
pub fn Root::directory_entry_kind(
  self : Root,
  name : String,
) -> Result[NativeDirectoryMemberKind?, NativeFilesystemIssue] {
  self
  .child_path(name, ordinary=true)
  .bind(self.primitives.name_info)
  .bind(value => {
    match value {
      Some(stat) if local_mode_is(stat, 0o040000U) => Ok(Some(Directory))
      Some(stat) if local_mode_is(stat, 0o100000U) => Ok(Some(File))
      Some(_) => Ok(None)
      None => Err(GenerationMismatch)
    }
  })
}

///|
pub fn NativeDirectoryObservation::lock_for_file_store(
  _self : Self,
) -> Result[Unit, NativeFilesystemIssue] {
  // The Node File Writer takes its directory flock on its own descriptor.
  Err(UnsupportedTarget)
}
