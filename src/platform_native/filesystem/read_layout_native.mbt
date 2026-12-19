///|
extern "C" fn read_layout_field_ffi(field : Int32) -> Int64 = "actql_native_filesystem_read_layout_field"

///|
extern "C" fn write_layout_field_ffi(field : Int32) -> Int64 = "actql_native_filesystem_write_layout_field"

///|
#borrow(root)
extern "C" fn root_diagnostic_ceiling_ffi(root : Root) -> Int32 = "actql_native_filesystem_root_diagnostic_ceiling"

///|
/// The SAME Root's selected bound, without a read, callback or new authority.
/// Legacy unbounded Roots cannot supply a finite child-construction inventory.
pub fn Root::diagnostic_ceiling(self : Self) -> Int32? {
  let limit = root_diagnostic_ceiling_ffi(self)
  if limit > 0 {
    Some(limit)
  } else {
    None
  }
}

///|
/// Read the existing C Owner's actual fields without opening a Root/Reader,
/// allocating an external object, performing I/O or adopting a byte profile.
pub fn native_filesystem_read_layout() -> NativeFilesystemReadLayout? {
  Some({
    root_payload_bytes: read_layout_field_ffi(0),
    reader_payload_bytes: read_layout_field_ffi(1),
    observation_payload_bytes: read_layout_field_ffi(3),
    acquisition_payload_bytes: read_layout_field_ffi(4),
    external_object_overhead_bytes: read_layout_field_ffi(2),
  })
}

///|
/// Read actual Writer payload/header facts before its constructor is entered.
/// No path, descriptor, external object or physical holding is acquired here.
pub fn native_filesystem_write_layout() -> NativeFilesystemWriteLayout? {
  Some({
    writer_payload_bytes: write_layout_field_ffi(0),
    external_object_overhead_bytes: write_layout_field_ffi(1),
  })
}

///|
pub fn Root::file_custody_io_layout(
  self : Self,
  chunk_bytes : Int32,
) -> LocalFileCustodyIoLayout? {
  guard chunk_bytes > 0 &&
    chunk_bytes <= 1048576 &&
    self.diagnostic_ceiling() is Some(diagnostics) &&
    native_filesystem_read_layout() is Some(read) &&
    native_filesystem_write_layout() is Some(write) &&
    read.reader_payload_bytes > 0L &&
    read.external_object_overhead_bytes > 0L &&
    write.writer_payload_bytes > 0L &&
    write.external_object_overhead_bytes > 0L else {
    return None
  }
  // C reader/writer, the four existing name frontiers, diagnostic copies
  // and the simultaneously retained C and returned chunk buffers.
  Some({
    diagnostic_bytes: diagnostics,
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: read.reader_payload_bytes +
    write.writer_payload_bytes +
    read.external_object_overhead_bytes +
    write.external_object_overhead_bytes +
    4L * 129L +
    4L * 128L +
    6L * (diagnostics.to_int64() + 1L) +
    2L * chunk_bytes.to_int64(),
  })
}
