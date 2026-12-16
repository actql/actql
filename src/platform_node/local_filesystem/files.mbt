///|
#external
priv type PhysicalFileFailure

///|
#external
priv type Observation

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
fn[T] observe_file_operation(
  perform : () -> T,
) -> Result[T, PhysicalFileFailure] {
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
  #|   return openSync(path, c.O_RDONLY | c.O_NOFOLLOW);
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
/// The Node Local adapter supplies physical operations. Loading the common
/// Host and using it in a Worker does not import this package.
pub fn node_local_filesystem() -> @filesystem.LocalFilesystemPrimitives {
  {
    real_path: path => {
      observe_file_operation(() => realpath(path)).map_err(error => {
        RootOpen(error.message())
      })
    },
    open_read: path => {
      observe_file_operation(() => file_open_read(path)).map_err(error => {
        Read(error.message())
      })
    },
    descriptor_info: descriptor => {
      observe_file_operation(() => descriptor_stat(descriptor))
      .map_err(error => @filesystem.Read(error.message()))
      .bind(project_file_stat)
    },
    name_info: path => {
      match observe_file_operation(() => name_stat(path)) {
        Ok(stat) => project_file_stat(stat).map(value => Some(value))
        Err(error) if error.code() == "ENOENT" => Ok(None)
        Err(error) => Err(Read(error.message()))
      }
    },
    sync: descriptor => {
      observe_file_operation(() => sync_descriptor(descriptor)).map_err(error => {
        Seal(error.message())
      })
    },
    sync_directory: path => {
      observe_file_operation(() => sync_named_directory(path)).map_err(error => {
        Cleanup(error.message())
      })
    },
    read_at: (descriptor, position, size) => {
      observe_file_operation(() => {
        file_read_at(descriptor, position.to_double(), size)
      }).map_err(error => @filesystem.Read(error.message()))
    },
    close: descriptor => {
      observe_file_operation(() => close_descriptor(descriptor)).map_err(error => {
        Cleanup(error.message())
      })
    },
    create_exclusive: (path, mode) => {
      observe_file_operation(() => file_open_exclusive(path, mode)).map_err(
        physical_create_failure,
      )
    },
    write_at: (descriptor, position, bytes, offset, amount) => {
      observe_file_operation(() => {
        file_write_at(descriptor, bytes, offset, amount, position.to_double())
      }).map_err(error => Write(error.message()))
    },
    link_exclusive: (from, to) => {
      observe_file_operation(() => link_name(from, to)).map_err(
        physical_create_failure,
      )
    },
    unlink: path => {
      match observe_file_operation(() => remove_file(path)) {
        Ok(_) => Ok(())
        Err(error) if error.code() == "ENOENT" => Ok(())
        Err(error) => Err(Cleanup(error.message()))
      }
    },
    mkdir: (path, mode) => {
      observe_file_operation(() => make_directory(path, mode)).map_err(
        physical_create_failure,
      )
    },
    rmdir: path => {
      match observe_file_operation(() => remove_directory(path)) {
        Ok(_) => Ok(true)
        Err(error) if error.code() == "ENOENT" => Ok(true)
        Err(error) if error.code() == "ENOTEMPTY" || error.code() == "EEXIST" =>
          Ok(false)
        Err(error) => Err(Cleanup(error.message()))
      }
    },
    effective_user: effective_user(),
  }
}
