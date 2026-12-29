///|
extern "C" fn flush_stdout_ffi() -> Bool = "actql_native_client_flush_stdout"

///|
fn write_native_result_stdout(
  bytes : Bytes,
) -> @local_result.NativeResultSinkWrite {
  let length = bytes.length()
  if write_stdout_ffi(bytes, length) {
    @local_result.SinkChunkConfirmed
  } else {
    @local_result.SinkChunkFailed(0, length)
  }
}

///|
/// Native sink installation only; the Local Host must supply an already
/// admitted, currently authorized original Result session. This helper does
/// not create a grant, negotiate a Host or replay a Run. Failed flush cannot
/// certify any prefix of the offered chunk; possible exposure stays bounded.
fn native_local_stdout_sink(
  session : @local_result.NativeResultAccessSession,
  max_output_bytes : Int64,
  table~ : LocalTableDisplay? = None,
) -> Result[@local_result.NativeResultSink, @local_result.NativeResultSinkIssue] {
  if table is Some(display) {
    display.shape = session.presentation_schema()
  }
  @local_result.install_native_result_sink(
    session,
    16384,
    max_output_bytes,
    bytes => {
      match table {
        None => write_native_result_stdout(bytes)
        Some(display) => display.accept(bytes)
      }
    },
    () => {
      match table {
        None => flush_stdout_ffi()
        Some(display) => display.finish()
      }
    },
    finish_exposure=table.map(display => display.finish_exposure),
  )
}
