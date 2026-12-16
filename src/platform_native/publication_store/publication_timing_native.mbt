///|
extern "C" fn publication_result_timing_count_ffi(tag : Int32) -> Unit = "actql_native_timing_count"

///|
let publication_result_counter : ((Int32) -> Unit)? = Some(
  publication_result_timing_count_ffi,
)
