///|
fn valid_memory_component(name : StringView) -> Bool {
  !name.is_empty() && name != "." && name != ".." && !name.contains("\u0000")
}

///|
fn MemoryFilesystem::lookup(
  self : Self,
  path : String,
) -> Result[Entry?, Issue] {
  guard path.has_prefix("/") else { return Err(InvalidName) }
  if path == "/" {
    return Ok(Some(self.root))
  }
  let mut current = Some(self.root)
  for component in path[1:].split("/") {
    guard valid_memory_component(component) else { return Err(InvalidName) }
    current = match current {
      Some({ contents: Directory(body), .. }) =>
        body.members.get(component.to_owned())
      _ => None
    }
  }
  Ok(current)
}

///|
fn MemoryFilesystem::directory(
  self : Self,
  path : String,
) -> Result[DirectoryBody, Issue] {
  self
  .lookup(path)
  .bind(named => {
    guard named is Some({ contents: Directory(body), .. }) else {
      return Err(RootOpen("memory directory missing"))
    }
    Ok(body)
  })
}

///|
fn MemoryFilesystem::parent(
  self : Self,
  path : String,
) -> Result[(DirectoryBody, String), Issue] {
  guard !path.has_prefix("//") && path.rev_find("/") is Some(separator) else {
    return Err(InvalidName)
  }
  let name = path[separator + 1:]
  guard valid_memory_component(name) else { return Err(InvalidName) }
  let parent = if separator == 0 { "/" } else { path[:separator].to_owned() }
  self.directory(parent).map(body => (body, name.to_owned()))
}

///|
fn MemoryFilesystem::insert(
  self : Self,
  path : String,
  contents : Contents,
  kind : UInt32,
  mode : UInt32,
) -> Result[Entry, Issue] {
  self
  .parent(path)
  .bind(pair => self.insert_child(pair.0, pair.1, contents, kind, mode))
}

///|
fn MemoryFilesystem::insert_child(
  self : Self,
  body : DirectoryBody,
  name : String,
  contents : Contents,
  kind : UInt32,
  mode : UInt32,
) -> Result[Entry, Issue] {
  guard !body.members.contains(name) else { return Err(Conflict) }
  self
  .allocate(contents, kind, mode)
  .map(entry => {
    body.members.set(name, entry)
    body.version += 1L
    entry
  })
}

///|
/// Only a fresh, private installation can create the home hierarchy.
/// Ordinary mkdir still requires an existing parent.
fn MemoryFilesystem::install_home(
  self : Self,
  path : String,
) -> Result[Unit, Issue] {
  guard path.has_prefix("/") && path != "/" else { return Err(InvalidName) }
  let mut current = self.root
  for component in path[1:].split("/") {
    guard valid_memory_component(component) &&
      current.contents is Directory(parent) else {
      return Err(InvalidName)
    }
    current = match
      self.insert_child(
        parent,
        component.to_owned(),
        Directory({ members: {}, version: 0L, }),
        0o040000U,
        0o700U,
      ) {
      Ok(entry) => entry
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
fn MemoryFilesystem::insert_file(
  self : Self,
  path : String,
  mode : UInt32,
) -> Result[Entry, Issue] {
  self.insert(path, File({ bytes: [], size: 0, }), 0o100000U, mode)
}

///|
fn MemoryFilesystem::create_exclusive(
  self : Self,
  path : String,
  mode : UInt32,
) -> Result[Int32, Issue] {
  guard last_descriptor.val < 0x7fffffff else { return Err(CapacityExceeded) }
  self.insert_file(path, mode).bind(entry => self.hold(entry, WriteFile))
}

///|
fn MemoryFilesystem::mkdir(
  self : Self,
  path : String,
  mode : UInt32,
) -> Result[Unit, Issue] {
  self
  .insert(path, Directory({ members: {}, version: 0L, }), 0o040000U, mode)
  .map(_ => ())
}

///|
/// Prepare the parents of a deployment file inside an existing installation
/// root. The caller still creates the leaf exclusively.
pub fn prepare_installation_file_parent(
  filesystem : @filesystem.LocalRootPrimitives,
  root : String,
  path : String,
) -> Result[Unit, Issue] {
  let prefix = root + "/"
  guard root.has_prefix("/") && root != "/" && path.has_prefix(prefix) else {
    return Err(InvalidName)
  }
  let names = path[prefix.length():].split("/").collect()
  guard !names.is_empty() && names.all(valid_memory_component) else {
    return Err(InvalidName)
  }
  match (filesystem.sync_directory)(root) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let mut parent = root
  for name in names[:names.length() - 1] {
    parent = parent + "/" + name.to_owned()
    let ensured = (filesystem.name_info)(parent).bind(existing => {
      match existing {
        None => (filesystem.mkdir)(parent, 0o700U)
        Some(_) => (filesystem.sync_directory)(parent)
      }
    })
    if ensured is Err(issue) {
      return Err(issue)
    }
  }
  Ok(())
}

///|
fn MemoryFilesystem::link_exclusive(
  self : Self,
  from : String,
  to : String,
) -> Result[Unit, Issue] {
  self
  .lookup(from)
  .bind(named => {
    guard named is Some(entry) && entry.contents is File(_) else {
      return Err(GenerationMismatch)
    }
    self
    .parent(to)
    .bind(pair => {
      let (body, name) = pair
      guard !body.members.contains(name) else { return Err(Conflict) }
      entry.links += 1UL
      entry.changed = self.stamp()
      body.members.set(name, entry)
      body.version += 1L
      Ok(())
    })
  })
}

///|
fn MemoryFilesystem::rename(
  self : Self,
  from : String,
  to : String,
) -> Result[Unit, Issue] {
  self
  .parent(from)
  .bind(source => {
    let (origin, name) = source
    guard origin.members.get(name) is Some(entry) else {
      return Err(GenerationMismatch)
    }
    guard entry.contents is File(_) else { return Err(UnsupportedTarget) }
    self
    .parent(to)
    .bind(target => {
      let (destination, next) = target
      if destination.members.get(next) is Some(previous) {
        guard previous.contents is File(_) else {
          return Err(GenerationMismatch)
        }
        if physical_equal(entry, previous) {
          return Ok(())
        }
        previous.links -= 1UL
        previous.changed = self.stamp()
      }
      origin.members.remove(name)
      origin.version += 1L
      destination.members.set(next, entry)
      destination.version += 1L
      entry.changed = self.stamp()
      Ok(())
    })
  })
}

///|
fn MemoryFilesystem::unlink(self : Self, path : String) -> Result[Unit, Issue] {
  self
  .parent(path)
  .bind(pair => {
    let (body, name) = pair
    guard body.members.get(name) is Some(entry) else { return Ok(()) }
    guard entry.contents is File(_) else { return Err(GenerationMismatch) }
    body.members.remove(name)
    body.version += 1L
    entry.links -= 1UL
    entry.changed = self.stamp()
    Ok(())
  })
}

///|
fn MemoryFilesystem::rmdir(self : Self, path : String) -> Result[Bool, Issue] {
  self
  .parent(path)
  .bind(pair => {
    let (body, name) = pair
    guard body.members.get(name) is Some(entry) else { return Ok(true) }
    guard entry.contents is Directory(children) else {
      return Err(GenerationMismatch)
    }
    if !children.members.is_empty() {
      return Ok(false)
    }
    body.members.remove(name)
    body.version += 1L
    entry.links = 0UL
    entry.changed = self.stamp()
    Ok(true)
  })
}

///|
fn MemoryFilesystem::open_directory(
  self : Self,
  path : String,
) -> Result[@physical_ports.LocalDirectoryStream[Issue], Issue] {
  self
  .directory(path)
  .map(body => {
    let version = body.version
    let names = body.members.keys()
    let closed = Ref(false)
    {
      read_name: () => {
        guard !closed.val else { return Err(ReaderClosed) }
        guard body.version == version else { return Err(GenerationMismatch) }
        Ok(names.next().map(name => @utf8.encode(name)))
      },
      close: () => {
        closed.val = true
        Ok(())
      },
    }
  })
}
