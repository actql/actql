///|
#external
pub type NodeOrdinaryFileWritePort

///|
#external
priv type NodeOrdinaryFileWriter

///|
#external
priv type NodeOrdinaryFileGeneration

///|
extern "js" fn NodeOrdinaryFileWritePort::extent(
  self : Self,
  name : String,
) -> Int32 = "(port, name) => port?.layout?.[name] ?? 0"

///|
extern "js" fn NodeOrdinaryFileWritePort::prepare(
  self : Self,
  root : String,
  path : String,
  temporary : String,
  bytes : Int64,
  overwrite : Bool,
  device : UInt64,
  inode : UInt64,
  current : () -> Bool,
) -> NodeOrdinaryFileWriter = "(port, ...args) => port.prepare(...args)"

///|
extern "js" fn NodeOrdinaryFileWriter::start(self : Self) -> Unit = "child => child.start()"

///|
extern "js" fn NodeOrdinaryFileWriter::append(
  self : Self,
  bytes : Bytes,
) -> Unit = "(child, bytes) => child.write(bytes)"

///|
extern "js" fn NodeOrdinaryFileWriter::read_staging(
  self : Self,
  offset : Int32,
  bytes : Int32,
) -> Bytes = "(child, offset, bytes) => child.readStaging(offset, bytes)"

///|
extern "js" fn NodeOrdinaryFileWriter::publish(
  self : Self,
  before_rename : () -> Bool,
) -> NodeOrdinaryFileGeneration = "(child, beforeRename) => child.publish(beforeRename).generation"

///|
extern "js" fn NodeOrdinaryFileWriter::close(self : Self) -> Bool = "child => child.close().pending === false"

///|
extern "js" fn NodeOrdinaryFileGeneration::device(self : Self) -> UInt64 = "value => value.device"

///|
extern "js" fn NodeOrdinaryFileGeneration::inode(self : Self) -> UInt64 = "value => value.inode"

///|
extern "js" fn NodeOrdinaryFileGeneration::size(self : Self) -> Int64 = "value => value.size"

///|
fn ordinary_file_write_issue(
  failure : PhysicalFileFailure,
) -> @filesystem.NativeFilesystemIssue {
  match failure.code() {
    "LocalFileDestinationExists" => Conflict
    "LocalFileOriginalChanged" => GenerationMismatch
    "LocalFileBytesLimit" => CapacityExceeded
    "InvalidLocalFileWrite" => InvalidName
    _ => Write(failure.message())
  }
}

///|
fn node_ordinary_file_write(
  port : NodeOrdinaryFileWritePort,
) -> @filesystem.LocalOrdinaryFileWrite? {
  let native_original_bytes = port.extent("nativeOriginalBytes")
  let max_root_bytes = port.extent("maxRootBytes")
  let max_name_bytes = port.extent("maxNameBytes")
  let max_depth = port.extent("maxDepth")
  let write_quantum_bytes = port.extent("writeQuantumBytes")
  guard native_original_bytes > 0 &&
    max_root_bytes > 0 &&
    max_name_bytes > 0 &&
    max_depth > 0 &&
    write_quantum_bytes > 0 else {
    return None
  }
  Some({
    layout: {
      native_original_bytes: native_original_bytes.to_int64(),
      max_root_bytes,
      max_name_bytes,
      max_depth,
      write_quantum_bytes,
    },
    prepare: (root, path, temporary, bytes, overwrite, device, inode, current) => {
      observe_local_io(() => {
        port.prepare(
          root, path, temporary, bytes, overwrite, device, inode, current,
        )
      })
      .map_err(ordinary_file_write_issue)
      .map(child => {
        start: () => {
          observe_local_io(() => child.start()).map_err(
            ordinary_file_write_issue,
          )
        },
        append: bytes => {
          observe_local_io(() => child.append(bytes)).map_err(
            ordinary_file_write_issue,
          )
        },
        read_staging: (offset, bytes) => {
          observe_local_io(() => child.read_staging(offset, bytes)).map_err(
            ordinary_file_write_issue,
          )
        },
        publish: before_rename => {
          observe_local_io(() => {
            let generation = child.publish(before_rename)
            (generation.device(), generation.inode(), generation.size())
          }).map_err(ordinary_file_write_issue)
        },
        close: () => observe_local_io(() => child.close()) is Ok(true),
      })
    },
  })
}
