///|
/// Owned by the original acquisition until its physical transport returns.
pub(all) struct NativeLocalHttpSourceToken {
  bytes : Bytes
  clear : () -> Unit
}

///|
fn native_local_http_source_credential_capacity(
  max_secret_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard max_secret_bytes > 0 else { return None }
  let lifetime = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 4L,
    scalar_words: 0L,
    owned_utf16_units: max_secret_bytes.to_int64(),
    owned_wire_bytes: max_secret_bytes.to_int64(),
  })
  lifetime.bind(retained => {
    @execution.execution_capacity(
      retained,
      retained + max_secret_bytes.to_int64(),
    )
  })
}

///|
fn add_http_source_credential_capacity(
  capacity : @execution.ExecutionCapacity,
  credential : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity? {
  guard @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_retained_bytes(credential),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(capacity),
      @execution.execution_capacity_execution_bytes(credential),
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution)
}
