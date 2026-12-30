///|
#external
priv type PhysicalFileFailure

///|
#external
priv type Observation

///|
#external
priv type NodeDirectoryStream

///|
extern "js" fn open_directory_stream(path : String) -> NodeDirectoryStream =
  #| path => process.getBuiltinModule('node:fs').opendirSync(path, {encoding: 'buffer', bufferSize: 1})

///|
extern "js" fn read_directory_name(stream : NodeDirectoryStream) -> Bytes =
  #| stream => stream.readSync()?.name ?? new Uint8Array(0)

///|
extern "js" fn close_directory_stream(stream : NodeDirectoryStream) -> Unit =
  #| stream => stream.closeSync()

///|
extern "js" fn physical_file_attempt(perform : () -> Unit) -> Observation =
  #| perform => {
  #|   try { perform(); return {}; }
  #|   catch (error) { return { error }; }
  #| }

///|
extern "js" fn Observation::failed(self : Observation) -> Bool = "self => 'error' in self"

///|
extern "js" fn Observation::failure(self : Observation) -> PhysicalFileFailure = "self => self.error"

///|
extern "js" fn PhysicalFileFailure::code(self : Self) -> String = "self => self?.code ?? ''"

///|
extern "js" fn PhysicalFileFailure::message(self : Self) -> String = "self => String(self?.message ?? self)"

///|
fn[T] observe_local_io(perform : () -> T) -> Result[T, PhysicalFileFailure] {
  let value = Ref(None)
  let observed = physical_file_attempt(() => value.val = Some(perform()))
  if observed.failed() {
    Err(observed.failure())
  } else {
    Ok(value.val.unwrap())
  }
}

///|
#module("node:fs")
extern "js" fn realpath(path : String) -> String = "realpathSync"

///|
#module("node:fs")
extern "js" fn close_descriptor(descriptor : Int32) -> Unit = "closeSync"

///|
#module("node:fs")
extern "js" fn sync_descriptor(descriptor : Int32) -> Unit = "fsyncSync"

///|
#module("node:fs")
extern "js" fn link_name(from : String, to : String) -> Unit = "linkSync"

///|
#module("node:fs")
extern "js" fn remove_file(path : String) -> Unit = "unlinkSync"

///|
#module("node:fs")
extern "js" fn remove_directory(path : String) -> Unit = "rmdirSync"

///|
extern "js" fn make_directory(path : String, mode : UInt32) -> Unit =
  #| (path, mode) => process.getBuiltinModule('node:fs').mkdirSync(path, { mode })

///|
extern "js" fn file_open_read(path : String) -> Int32 =
  #| path => {
  #|   const { openSync, constants: c } = process.getBuiltinModule('node:fs');
  #|   return openSync(path, c.O_RDONLY | c.O_NOFOLLOW | c.O_NONBLOCK);
  #| }

///|
extern "js" fn file_open_exclusive(path : String, mode : UInt32) -> Int32 =
  #| (path, mode) => {
  #|   const { openSync, constants: c } = process.getBuiltinModule('node:fs');
  #|   return openSync(path, c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_NOFOLLOW, mode);
  #| }

///|
extern "js" fn sync_named_directory(path : String) -> Unit =
  #| path => {
  #|   const { openSync, fsyncSync, closeSync, constants: c } = process.getBuiltinModule('node:fs');
  #|   const descriptor = openSync(path, c.O_RDONLY | c.O_DIRECTORY | c.O_NOFOLLOW);
  #|   try { fsyncSync(descriptor); }
  #|   finally { closeSync(descriptor); }
  #| }

///|
extern "js" fn file_read_at(
  descriptor : Int32,
  position : Double,
  size : Int32,
) -> Bytes =
  #| (descriptor, position, size) => {
  #|   const data = new Uint8Array(size);
  #|   const count = process.getBuiltinModule('node:fs').readSync(descriptor, data, 0, size, position);
  #|   return data.subarray(0, count);
  #| }

///|
#module("node:fs")
extern "js" fn file_write_at(
  descriptor : Int32,
  bytes : Bytes,
  offset : Int32,
  amount : Int32,
  position : Double,
) -> Int32 = "writeSync"

///|
#external
priv type NodeFileStat

///|
extern "js" fn descriptor_stat(descriptor : Int32) -> NodeFileStat =
  #| descriptor => process.getBuiltinModule('node:fs').fstatSync(descriptor, { bigint: true })

///|
extern "js" fn name_stat(path : String) -> NodeFileStat =
  #| path => process.getBuiltinModule('node:fs').lstatSync(path, { bigint: true })

///|
extern "js" fn NodeFileStat::fields(self : Self) -> FixedArray[String] =
  #| value => [value.dev, value.ino, value.mode, value.uid, value.gid, value.nlink, value.size, value.mtimeNs, value.ctimeNs].map(String)

///|
extern "js" fn effective_user() -> UInt32 = "() => process.geteuid()"

///|
extern "js" fn read_effective_account(destination : Bytes) -> Int32 =
  #| destination => {
  #|   const name = process.getBuiltinModule('node:os').userInfo({encoding: 'buffer'}).username;
  #|   if (name.length === 0 || name.length > destination.length) return 0;
  #|   destination.set(name);
  #|   return name.length;
  #| }

///|
fn local_file_time(nanoseconds : Int64) -> @physical.PhysicalTime {
  let billion = 1000000000L
  let seconds = nanoseconds / billion
  let remainder = nanoseconds % billion
  if remainder < 0L {
    { seconds: seconds - 1L, nanoseconds: (remainder + billion).to_int(), }
  } else {
    { seconds, nanoseconds: remainder.to_int(), }
  }
}

///|
fn project_file_stat(
  original : NodeFileStat,
) -> Result[@physical.FileInformation, @filesystem.NativeFilesystemIssue] {
  let fields = original.fields()
  Ok({
    device: @string.parse_uint64(fields[0]),
    inode: @string.parse_uint64(fields[1]),
    mode: @string.parse_uint(fields[2]),
    owner: @string.parse_uint(fields[3]),
    group: @string.parse_uint(fields[4]),
    links: @string.parse_uint64(fields[5]),
    size: @string.parse_int64(fields[6]),
    modified: local_file_time(@string.parse_int64(fields[7])),
    changed: local_file_time(@string.parse_int64(fields[8])),
  }) catch {
    _ => Err(GenerationMismatch)
  }
}

///|
fn physical_create_failure(
  failure : PhysicalFileFailure,
) -> @filesystem.NativeFilesystemIssue {
  if failure.code() == "EEXIST" {
    Conflict
  } else {
    WriterCreate(failure.message())
  }
}

///|
fn physical_directory_create_failure(
  failure : PhysicalFileFailure,
) -> @filesystem.NativeFilesystemIssue {
  match failure.code() {
    "EACCES" | "EPERM" => DirectoryCreationRefused(PermissionDenied)
    "EROFS" => DirectoryCreationRefused(ReadOnlyFilesystem)
    "ENOSPC" => DirectoryCreationRefused(NoSpace)
    "EDQUOT" => DirectoryCreationRefused(QuotaExceeded)
    _ => physical_create_failure(failure)
  }
}

///|
extern "js" fn set_file_mode(descriptor : Int32, mode : UInt32) -> Unit = "(descriptor, mode) => process.getBuiltinModule('node:fs').fchmodSync(descriptor, mode)"

///|
extern "js" fn rename_file(from : String, to : String) -> Unit = "(from, to) => process.getBuiltinModule('node:fs').renameSync(from, to)"

///|
/// The Node Local adapter supplies physical operations. Loading the common
/// Host and using it in a Worker does not import this package.
#export_name("nodeLocalFilesystem")
pub fn node_local_filesystem_for_runtime(
  open_linux_advisory_descriptor : (String, Bool, Bool) -> Int32,
  write_port : NodeOrdinaryFileWritePort,
) -> @filesystem.LocalRootPrimitives {
  node_local_filesystem(
    open_linux_advisory_descriptor~,
    ordinary_file_write=node_ordinary_file_write(write_port),
  )
}

///|
pub fn node_local_filesystem(
  open_linux_advisory_descriptor? : (String, Bool, Bool) -> Int32,
  ordinary_file_write~ : @filesystem.LocalOrdinaryFileWrite? = None,
) -> @filesystem.LocalRootPrimitives {
  {
    real_path: path => {
      observe_local_io(() => realpath(path)).map_err(error => {
        RootOpen(error.message())
      })
    },
    open_read: path => {
      observe_local_io(() => file_open_read(path)).map_err(error => {
        Read(error.message())
      })
    },
    open_advisory_lock: if lock_platform() == "linux" {
      open_linux_advisory_descriptor.map(open => {
        (path, directory, shared) => {
          observe_local_io(() => open(path, directory, shared)).map_err(
            advisory_open_issue,
          )
        }
      })
    } else {
      Some(open_node_advisory_lock)
    },
    descriptor_info: descriptor => {
      observe_local_io(() => descriptor_stat(descriptor))
      .map_err(error => @filesystem.Read(error.message()))
      .bind(project_file_stat)
    },
    name_info: path => {
      match observe_local_io(() => name_stat(path)) {
        Ok(stat) => project_file_stat(stat).map(value => Some(value))
        Err(error) if error.code() == "ENOENT" => Ok(None)
        Err(error) => Err(Read(error.message()))
      }
    },
    set_mode: (descriptor, mode) => {
      observe_local_io(() => set_file_mode(descriptor, mode)).map_err(error => {
        Write(error.message())
      })
    },
    sync: descriptor => {
      observe_local_io(() => sync_descriptor(descriptor)).map_err(error => {
        Seal(error.message())
      })
    },
    sync_directory: path => {
      observe_local_io(() => sync_named_directory(path)).map_err(error => {
        Cleanup(error.message())
      })
    },
    read_at: (descriptor, position, size) => {
      observe_local_io(() => {
        file_read_at(descriptor, position.to_double(), size)
      }).map_err(error => @filesystem.Read(error.message()))
    },
    close: descriptor => {
      observe_local_io(() => close_descriptor(descriptor)).map_err(error => {
        Cleanup(error.message())
      })
    },
    create_exclusive: (path, mode) => {
      observe_local_io(() => file_open_exclusive(path, mode)).map_err(
        physical_create_failure,
      )
    },
    ordinary_file_write,
    write_at: (descriptor, position, bytes, offset, amount) => {
      observe_local_io(() => {
        file_write_at(descriptor, bytes, offset, amount, position.to_double())
      }).map_err(error => Write(error.message()))
    },
    link_exclusive: (from, to) => {
      observe_local_io(() => link_name(from, to)).map_err(
        physical_create_failure,
      )
    },
    rename: (from, to) => {
      observe_local_io(() => rename_file(from, to)).map_err(error => {
        Write(error.message())
      })
    },
    unlink: path => {
      match observe_local_io(() => remove_file(path)) {
        Ok(_) => Ok(())
        Err(error) if error.code() == "ENOENT" => Ok(())
        Err(error) => Err(Cleanup(error.message()))
      }
    },
    mkdir: (path, mode) => {
      observe_local_io(() => make_directory(path, mode)).map_err(
        physical_directory_create_failure,
      )
    },
    rmdir: path => {
      match observe_local_io(() => remove_directory(path)) {
        Ok(_) => Ok(true)
        Err(error) if error.code() == "ENOENT" => Ok(true)
        Err(error) if error.code() == "ENOTEMPTY" || error.code() == "EEXIST" =>
          Ok(false)
        Err(error) => Err(Cleanup(error.message()))
      }
    },
    open_directory: path => {
      observe_local_io(() => open_directory_stream(path))
      .map_err(error => @filesystem.Read(error.message()))
      .map(stream => {
        read_name: () => {
          observe_local_io(() => read_directory_name(stream))
          .map_err(error => @filesystem.Read(error.message()))
          .map(name => if name.is_empty() { None } else { Some(name) })
        },
        close: () => {
          observe_local_io(() => close_directory_stream(stream)).map_err(error => {
            Cleanup(error.message())
          })
        },
      })
    },
    effective_user: effective_user(),
    private_file_platform: match lock_platform() {
      "darwin" => 1
      "linux" => 2
      _ => 0
    },
    read_effective_account: destination => {
      observe_local_io(() => read_effective_account(destination)).unwrap_or(0)
    },
  }
}
