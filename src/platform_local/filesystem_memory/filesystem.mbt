///|
type Issue = @filesystem.NativeFilesystemIssue

///|
priv struct FileBody {
  mut bytes : FixedArray[Byte]
  mut size : Int32
}

///|
priv struct DirectoryBody {
  members : Map[String, Entry]
  mut version : Int64
}

///|
priv enum Contents {
  Directory(DirectoryBody)
  File(FileBody)
}

///|
priv struct Entry {
  contents : Contents
  inode : UInt64
  mut mode : UInt32
  mut links : UInt64
  mut modified : @physical_operations.PhysicalTime
  mut changed : @physical_operations.PhysicalTime
  mut shared_locks : Int32
  mut exclusive_lock : Bool
}

///|
priv enum Access {
  ReadFile
  WriteFile
  SharedLock
  ExclusiveLock
}

///|
priv struct Descriptor {
  entry : Entry
  access : Access
}

///|
priv struct MemoryFilesystem {
  root : Entry
  device : UInt64
  effective_user : UInt32
  descriptors : Map[Int32, Descriptor]
  mut last_inode : UInt64
  mut clock : Int64
}

///|
// IDs are allocated in one linked runtime. Separate tables never resolve the
// same descriptor or report the same device/inode pair.
// Both fields must round-trip through the existing decimal payload allocation
// record. Use 48-bit identities and fail on exhaustion before reusing one.
const MAX_MEMORY_ID : UInt64 = 0xffffffffffffUL

///|
let next_device : Ref[UInt64] = Ref(MAX_MEMORY_ID)

///|
let last_descriptor : Ref[Int32] = Ref(0)

///|
fn new_entry(
  contents : Contents,
  mode : UInt32,
  inode : UInt64,
  at : @physical_operations.PhysicalTime,
) -> Entry {
  {
    contents,
    mode,
    inode,
    links: 1UL,
    modified: at,
    changed: at,
    shared_locks: 0,
    exclusive_lock: false,
  }
}

///|
/// Allocate one ephemeral filesystem. Keep the returned table to reopen the
/// same original. The effective account callback comes from the installation.
pub fn new_filesystem(
  effective_user~ : UInt32,
  operator_home? : String,
  read_effective_account~ : (Bytes) -> Int32,
) -> Result[@filesystem.LocalRootPrimitives, @filesystem.NativeFilesystemIssue] {
  let device = next_device.val
  guard device > 0UL else { return Err(CapacityExceeded) }
  next_device.val = device - 1UL
  let self : MemoryFilesystem = {
    root: new_entry(Directory({ members: {}, version: 0L, }), 0o040700U, 1UL, {
      seconds: 0L,
      nanoseconds: 0,
    }),
    device,
    effective_user,
    descriptors: {},
    last_inode: 1UL,
    clock: 0L,
  }
  if operator_home is Some(home) && self.install_home(home) is Err(issue) {
    return Err(issue)
  }
  Ok({
    real_path: path => {
      self
      .lookup(path)
      .bind(entry => {
        if entry is Some(_) {
          Ok(path)
        } else {
          Err(RootOpen("memory path missing"))
        }
      })
    },
    open_read: path => self.open_read(path),
    open_advisory_lock: Some((path, directory, shared) => {
      self.open_lock(path, directory, shared)
    }),
    descriptor_info: id => {
      self.descriptor(id).map(held => self.info(held.entry))
    },
    name_info: path => {
      self.lookup(path).map(entry => entry.map(value => self.info(value)))
    },
    set_mode: (id, mode) => self.set_mode(id, mode),
    sync: id => self.descriptor(id).map(_ => ()),
    sync_directory: path => self.directory(path).map(_ => ()),
    read_at: (id, position, size) => self.read_at(id, position, size),
    close: id => self.close(id),
    create_exclusive: (path, mode) => self.create_exclusive(path, mode),
    ordinary_file_write: None,
    write_at: (id, position, bytes, offset, amount) => {
      self.write_at(id, position, bytes, offset, amount)
    },
    link_exclusive: (from, to) => self.link_exclusive(from, to),
    rename: (from, to) => self.rename(from, to),
    unlink: path => self.unlink(path),
    mkdir: (path, mode) => self.mkdir(path, mode),
    rmdir: path => self.rmdir(path),
    open_directory: path => self.open_directory(path),
    effective_user,
    // Only the Native platforms have a private File projection format.
    private_file_platform: 0,
    read_effective_account,
  })
}

///|
fn MemoryFilesystem::stamp(self : Self) -> @physical_operations.PhysicalTime {
  self.clock += 1L
  {
    seconds: self.clock / 1000000000L,
    nanoseconds: (self.clock % 1000000000L).to_int(),
  }
}

///|
fn MemoryFilesystem::allocate(
  self : Self,
  contents : Contents,
  kind : UInt32,
  mode : UInt32,
) -> Result[Entry, Issue] {
  guard self.last_inode < MAX_MEMORY_ID else { return Err(CapacityExceeded) }
  self.last_inode += 1UL
  Ok(
    new_entry(contents, kind | (mode & 0o7777U), self.last_inode, self.stamp()),
  )
}

///|
fn MemoryFilesystem::info(
  self : Self,
  entry : Entry,
) -> @physical_operations.FileInformation {
  {
    device: self.device,
    inode: entry.inode,
    mode: entry.mode,
    owner: self.effective_user,
    group: self.effective_user,
    links: entry.links,
    size: match entry.contents {
      Directory(_) => 0L
      File(body) => body.size.to_int64()
    },
    modified: entry.modified,
    changed: entry.changed,
  }
}

///|
fn MemoryFilesystem::hold(
  self : Self,
  entry : Entry,
  access : Access,
) -> Result[Int32, Issue] {
  guard last_descriptor.val < 0x7fffffff else { return Err(CapacityExceeded) }
  last_descriptor.val += 1
  let id = last_descriptor.val
  self.descriptors.set(id, { entry, access, })
  Ok(id)
}

///|
fn MemoryFilesystem::descriptor(
  self : Self,
  id : Int32,
) -> Result[Descriptor, Issue] {
  match self.descriptors.get(id) {
    Some(held) => Ok(held)
    None => Err(ReaderClosed)
  }
}

///|
fn MemoryFilesystem::open_read(
  self : Self,
  path : String,
) -> Result[Int32, Issue] {
  self
  .lookup(path)
  .bind(named => {
    guard named is Some(entry) && entry.contents is File(_) else {
      return Err(Read("memory file missing"))
    }
    self.hold(entry, ReadFile)
  })
}

///|
fn MemoryFilesystem::open_lock(
  self : Self,
  path : String,
  directory : Bool,
  shared : Bool,
) -> Result[Int32, Issue] {
  guard last_descriptor.val < 0x7fffffff else { return Err(CapacityExceeded) }
  self
  .lookup(path)
  .bind(named => {
    match named {
      Some(entry) => Ok(entry)
      None if directory => Err(Lock("memory lock directory missing"))
      None => self.insert_file(path, 0o600U)
    }
  })
  .bind(entry => {
    guard directory == (entry.contents is Directory(_)) else {
      return Err(Lock("memory lock target has the wrong kind"))
    }
    guard !entry.exclusive_lock && (shared || entry.shared_locks == 0) else {
      return Err(AdvisoryLockHeld)
    }
    self
    .hold(entry, if shared { SharedLock } else { ExclusiveLock })
    .map(id => {
      if shared {
        entry.shared_locks += 1
      } else {
        entry.exclusive_lock = true
      }
      id
    })
  })
}

///|
fn MemoryFilesystem::close(self : Self, id : Int32) -> Result[Unit, Issue] {
  guard self.descriptors.remove_and_get(id) is Some(held) else {
    return Err(ReaderClosed)
  }
  match held.access {
    SharedLock => held.entry.shared_locks -= 1
    ExclusiveLock => held.entry.exclusive_lock = false
    ReadFile | WriteFile => ()
  }
  Ok(())
}

///|
fn MemoryFilesystem::set_mode(
  self : Self,
  id : Int32,
  mode : UInt32,
) -> Result[Unit, Issue] {
  self
  .descriptor(id)
  .bind(held => {
    guard held.access is WriteFile else {
      return Err(Write("read-only memory descriptor"))
    }
    held.entry.mode = (held.entry.mode & 0o170000U) | (mode & 0o7777U)
    held.entry.changed = self.stamp()
    Ok(())
  })
}

///|
fn MemoryFilesystem::read_at(
  self : Self,
  id : Int32,
  position : Int64,
  size : Int32,
) -> Result[Bytes, Issue] {
  guard position >= 0L && size >= 0 else { return Err(InvalidReadSize) }
  self
  .descriptor(id)
  .bind(held => {
    guard held.access is ReadFile && held.entry.contents is File(body) else {
      return Err(Read("memory descriptor is not a Reader"))
    }
    if position >= body.size.to_int64() {
      return Ok(b"")
    }
    let start = position.to_int()
    let amount = size.min(body.size - start)
    Ok(Bytes::makei(amount, i => body.bytes[start + i]))
  })
}

///|
fn MemoryFilesystem::write_at(
  self : Self,
  id : Int32,
  position : Int64,
  bytes : Bytes,
  offset : Int32,
  amount : Int32,
) -> Result[Int32, Issue] {
  guard position >= 0L &&
    offset >= 0 &&
    amount >= 0 &&
    offset <= bytes.length() &&
    amount <= bytes.length() - offset else {
    return Err(InvalidLimit)
  }
  guard position <= 0x7fffffffL - amount.to_int64() else {
    return Err(CapacityExceeded)
  }
  self
  .descriptor(id)
  .bind(held => {
    guard held.access is WriteFile && held.entry.contents is File(body) else {
      return Err(WriterClosed)
    }
    if amount == 0 {
      return Ok(0)
    }
    guard position <= body.size.to_int64() else {
      return Err(UnsupportedTarget)
    }
    let start = position.to_int()
    let end = start + amount
    let capacity = body.bytes.length()
    if end > capacity {
      let capacity = if capacity <= 0x3fffffff {
        end.max(capacity * 2)
      } else {
        end
      }
      let resized = FixedArray::make(capacity, b'\x00')
      body.bytes.blit_to(resized, len=body.size)
      body.bytes = resized
    }
    body.bytes.blit_from_bytes(start, bytes, offset, amount)
    body.size = body.size.max(end)
    let at = self.stamp()
    held.entry.modified = at
    held.entry.changed = at
    Ok(amount)
  })
}
