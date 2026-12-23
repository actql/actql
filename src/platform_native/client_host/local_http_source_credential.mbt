///|
priv enum NativeLocalHttpSourceCredentialOriginal {
  Unresolved
  Bound(Bytes)
  Changed
}

///|
/// Keep the resolved credential bound to one acquisition, across its
/// independent HTTP grants. The transport calls this before lending a header.
fn native_local_http_source_credential_check() -> (Bytes) -> Bool {
  let original = Ref(NativeLocalHttpSourceCredentialOriginal::Unresolved)
  credential => {
    match original.val {
      Unresolved => {
        original.val = Bound(@sha.digest(credential))
        true
      }
      Bound(digest) if @sha.digest(credential) == digest => true
      Bound(_) => {
        original.val = Changed
        false
      }
      Changed => false
    }
  }
}

///|
/// Add the acquisition's credential check to the existing Source quote.
/// Its retained digest overlaps one hashing workspace and one admitted token.
fn native_local_http_source_credential_capacity(
  max_secret_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard max_secret_bytes > 0 else { return None }
  let hash = @encode.hash_writer_construction_inventory(0, 0).unwrap()
  let pinned = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 3L,
    scalar_words: 1L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 32L,
  }).unwrap()
  let during_check = @execution.preparation_representation_cost({
    record_headers: hash.record_headers,
    reference_slots: hash.reference_slots,
    scalar_words: hash.scalar_words,
    owned_utf16_units: hash.owned_utf16_units,
    owned_wire_bytes: hash.owned_wire_bytes + max_secret_bytes.to_int64(),
  })
  during_check.bind(check => {
    @execution.execution_capacity(pinned, pinned + check)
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
