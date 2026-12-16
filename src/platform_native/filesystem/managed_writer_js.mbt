///|
struct Writer {
  mut root : Root
  mut staging : String
  descriptor : Int32
  max_bytes : Int64
  mut original : NativeFileOwnership?
  mut written : Int64
  mut final_name : String?
  mut staging_present : Bool
  mut final_present : Bool
  mut seal_complete : Bool
  mut cancelled : Bool
  mut retaining_files : Bool
  mut closed : Bool
  mut close_failure : NativeFilesystemIssue?
}

///|
pub fn Root::create_directory(
  self : Root,
  name : String,
  on_incomplete? : (NativeFileOwnership?) -> Unit,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  let path = match self.child_path(name) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  (self.primitives.mkdir)(path, 0o700U).bind(_ => {
    let observed = self
      .inspect_directory(name)
      .bind(value => {
        match value {
          Some(identity) => Ok(identity)
          None => Err(GenerationMismatch)
        }
      })
    match observed {
      Err(issue) => {
        if on_incomplete is Some(report) {
          report(None)
        }
        Err(issue)
      }
      Ok(identity) =>
        match self.sync_directory() {
          Ok(_) => Ok(identity)
          Err(issue) => {
            if on_incomplete is Some(report) {
              report(Some(identity))
            }
            Err(issue)
          }
        }
    }
  })
}

///|
pub fn Root::remove_directory(
  self : Root,
  name : String,
  identity : NativeFileOwnership,
) -> Result[Bool, NativeFilesystemIssue] {
  self
  .inspect_directory(name)
  .bind(value => {
    match value {
      None => self.sync_directory().map(_ => true)
      Some(original) if original == identity =>
        self
        .child_path(name)
        .bind(self.primitives.rmdir)
        .bind(removed => {
          if removed {
            self.sync_directory().map(_ => true)
          } else {
            Ok(false)
          }
        })
      _ => Err(GenerationMismatch)
    }
  })
}

///|
fn Root::unlink_exact_local_file(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  self
  .inspect_local_file(name, true)
  .bind(observed => {
    match observed {
      None => Ok(())
      Some(value) if value == generation =>
        self.child_path(name, ordinary=true).bind(self.primitives.unlink)
      _ => Err(GenerationMismatch)
    }
  })
}

///|
pub fn Root::reclaim_generation(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  guard valid_object_name(name) else { return Err(InvalidName) }
  self
  .unlink_exact_local_file(name, generation)
  .bind(_ => self.sync_directory())
}

///|
pub fn Root::create_writer(
  self : Root,
  staging_name : String,
  max_bytes : Int64,
) -> Result[Writer, NativeFilesystemIssue] {
  match self.create_writer_with_custody(staging_name, max_bytes) {
    Ok(writer) => Ok(writer)
    Err(failure) => failure.retry_cleanup().bind(_ => Err(failure.issue()))
  }
}

///|
pub fn Root::create_writer_with_custody(
  self : Root,
  staging_name : String,
  max_bytes : Int64,
) -> Result[Writer, NativeWriterOpenFailure] {
  guard max_bytes >= 0L else {
    return Err({ original_issue: InvalidLimit, writer: None, })
  }
  let open = self
    .child_path(staging_name)
    .bind(path => (self.primitives.create_exclusive)(path, 0o600U))
  let descriptor = match open {
    Ok(value) => value
    Err(issue) => return Err({ original_issue: issue, writer: None, })
  }
  let writer : Writer = {
    root: self,
    staging: staging_name,
    descriptor,
    max_bytes,
    original: None,
    written: 0L,
    final_name: None,
    staging_present: true,
    final_present: false,
    seal_complete: false,
    cancelled: false,
    retaining_files: false,
    closed: false,
    close_failure: None,
  }
  match (self.primitives.descriptor_info)(descriptor) {
    Ok(info) if local_mode_is(info, 0o100000U) && info.size == 0L => {
      writer.original = Some(local_owner(info))
      Ok(writer)
    }
    outcome => {
      let issue = match outcome {
        Err(issue) => issue
        _ => GenerationMismatch
      }
      Err({ original_issue: issue, writer: Some(writer), })
    }
  }
}

///|
pub fn Writer::written(self : Writer) -> Int64 {
  self.written
}

///|
pub fn Writer::is_sealed(self : Writer) -> Bool {
  self.seal_complete
}

///|
pub fn Writer::cleanup_pending(self : Writer) -> Bool {
  self.close_failure is Some(_) ||
  (self.closed && !self.cancelled && !self.seal_complete)
}

///|
pub fn Writer::ownership(self : Writer) -> NativeFileOwnership {
  self.original.unwrap()
}

///|
fn Writer::generation(self : Writer) -> NativeFileGeneration {
  let owner = self.ownership()
  { device: owner.device, inode: owner.inode, size: self.written, }
}

///|
pub fn Writer::append(
  self : Writer,
  chunk : Bytes,
  length? : Int32,
) -> Result[Unit, NativeFilesystemIssue] {
  guard !self.closed &&
    self.close_failure is None &&
    self.final_name is None &&
    self.original is Some(_) else {
    return Err(WriterClosed)
  }
  let count = length.unwrap_or(chunk.length())
  guard count >= 0 && count <= chunk.length() else { return Err(InvalidLimit) }
  guard count.to_int64() <= self.max_bytes - self.written else {
    return Err(CapacityExceeded)
  }
  self.root
  .require_current_original_read()
  .bind(_ => {
    let position = self.written
    match
      @physical_operations.write_all_with_progress(
        self.descriptor,
        chunk[:count],
        (file, bytes, offset, amount) => {
          (self.root.primitives.write_at)(
            file,
            position + offset.to_int64(),
            bytes,
            offset,
            amount,
          )
        },
      ) {
      Ok(_) => {
        self.written += count.to_int64()
        Ok(())
      }
      Err((prefix, issue)) => {
        self.written += prefix.to_int64()
        match issue {
          NoProgress => Err(Write("staging write made no progress"))
          System(issue) => Err(issue)
        }
      }
    }
  })
}

///|
fn Writer::close_descriptor(
  self : Writer,
) -> Result[Unit, NativeFilesystemIssue] {
  if self.closed {
    return Ok(())
  }
  if self.close_failure is Some(issue) {
    return Err(issue)
  }
  match (self.root.primitives.close)(self.descriptor) {
    Ok(_) => {
      self.closed = true
      Ok(())
    }
    Err(issue) => {
      self.close_failure = Some(issue)
      Err(issue)
    }
  }
}

///|
pub fn Writer::close_retaining_files(
  self : Writer,
) -> Result[Unit, NativeFilesystemIssue] {
  self.retaining_files = true
  self.close_descriptor().bind(_ => self.root.sync_directory())
}

///|
pub fn Writer::seal(
  self : Writer,
  name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  guard valid_object_name(name) else { return Err(InvalidName) }
  self.seal_managed_file(name)
}

///|
pub fn Writer::seal_file(
  self : Writer,
  name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  guard valid_file_component(name) else { return Err(InvalidName) }
  self.seal_managed_file(name)
}

///|
fn check_managed_generation(
  root : Root,
  name : String,
  expected : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  root
  .inspect_local_file(name, true)
  .bind(observed => {
    if observed == Some(expected) {
      Ok(())
    } else {
      Err(GenerationMismatch)
    }
  })
}

///|
fn Writer::seal_managed_file(
  self : Writer,
  name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  guard !self.cancelled &&
    !self.retaining_files &&
    self.close_failure is None &&
    self.original is Some(_) &&
    (self.final_name is None || self.final_name == Some(name)) else {
    return Err(WriterClosed)
  }
  let generation = self.generation()
  if self.seal_complete {
    return Ok(generation)
  }
  self.final_name = Some(name)
  let root = self.root
  let check = () => check_managed_generation(root, name, generation)
  @file_seal.seal_admitted_file(
    {
      staging_open: !self.closed,
      staging_present: self.staging_present,
      final_present: self.final_present,
    },
    () => GenerationMismatch,
    {
      sync_staging: () => (root.primitives.sync)(self.descriptor),
      check_staging_generation: () => {
        check_managed_generation(root, self.staging, generation)
      },
      close_staging: () => self.close_descriptor(),
      link_final_exclusive: () => {
        root
        .child_path(self.staging)
        .bind(staging => {
          root
          .child_path(name, ordinary=true)
          .bind(destination => {
            (root.primitives.link_exclusive)(staging, destination)
          })
        })
        .map(_ => self.final_present = true)
      },
      check_final_generation: check,
      remove_owned_staging: () => {
        root
        .unlink_exact_local_file(self.staging, generation)
        .map(_ => self.staging_present = false)
      },
      sync_parent: () => root.sync_directory(),
      recheck_final_generation: check,
    },
  ).map(_ => {
    self.seal_complete = true
    generation
  })
}

///|
pub fn Writer::adopt_name(
  self : Writer,
  target : Root,
  name : String,
) -> Result[Unit, NativeFilesystemIssue] {
  guard !self.closed &&
    self.close_failure is None &&
    self.original is Some(_) &&
    self.final_name is None &&
    self.staging_present else {
    return Err(WriterClosed)
  }
  let origin = self.root
  guard physical_equal(origin.primitives, target.primitives) else {
    return Err(GenerationMismatch)
  }
  let staging = match origin.child_path(self.staging) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let destination = match target.child_path(name) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let generation = self.generation()
  @file_seal.adopt_staging_name(
    () => (target.primitives.link_exclusive)(staging, destination),
    () => check_managed_generation(target, name, generation),
    () => origin.unlink_exact_local_file(self.staging, generation),
    () => ignore(target.unlink_exact_local_file(name, generation)),
    () => {
      self.staging = name
      self.root = target
      if physical_equal(origin, target) {
        target.sync_directory()
      } else {
        origin.sync_directory().bind(_ => target.sync_directory())
      }
    },
  )
}

///|
pub fn Writer::cancel(self : Writer) -> Result[Unit, NativeFilesystemIssue] {
  if self.cancelled {
    return Ok(())
  }
  self
  .close_descriptor()
  .bind(_ => {
    guard self.original is Some(_) else { return Err(GenerationMismatch) }
    let generation = self.generation()
    let root = self.root
    if self.final_present && self.final_name is Some(name) {
      match root.unlink_exact_local_file(name, generation) {
        Ok(_) => self.final_present = false
        Err(issue) => return Err(issue)
      }
    }
    if self.staging_present {
      match root.unlink_exact_local_file(self.staging, generation) {
        Ok(_) => self.staging_present = false
        Err(issue) => return Err(issue)
      }
    }
    root.sync_directory().map(_ => self.cancelled = true)
  })
}
