///|
/// Owned by the original acquisition until its physical transport returns.
pub(all) struct NativeLocalHttpSourceToken {
  bytes : Bytes
  expires_at_milliseconds : Int64?
  clear : () -> Unit
  authentication_refused : () -> Unit
}

///|
fn native_local_http_source_credential_capacity(
  max_secret_bytes : Int32,
  command~ : Bool = false,
  key_pair~ : Bool = false,
) -> @execution.ExecutionCapacity? {
  guard max_secret_bytes > 0 else { return None }
  let lifetime = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 4L,
    scalar_words: 0L,
    owned_utf16_units: max_secret_bytes.to_int64(),
    owned_wire_bytes: max_secret_bytes.to_int64(),
  })
  guard lifetime is Some(retained) else { return None }
  let working = if command {
    let bytes = SOURCE_CREDENTIAL_COMMAND_OUTPUT_BYTES
    guard operator_metadata_parser_quote({
        input_bytes: bytes,
        input_utf16_units: bytes,
        objects: bytes,
        arrays: 0,
        fields: bytes,
        quoted_tokens: bytes,
        quoted_raw_utf16_units: bytes,
        longest_quoted_raw_utf16: bytes,
        atoms: bytes,
        longest_atom_utf16: bytes,
        depth_upper: 64,
        node_upper: bytes,
      })
      is Some((indexed, parse)) else {
      return None
    }
    // One command at a time. Both physical streams and their collected
    // copies may share the credential execution reservation.
    4L * bytes.to_int64() + 1L + indexed + parse
  } else if key_pair {
    // Retained token, borrowed PEM and passphrase, plus the existing
    // OpenSSL public projection and bounded signature/encoding workspace.
    6L * max_secret_bytes.to_int64()
  } else {
    0L
  }
  @execution.execution_capacity(
    retained,
    retained + max_secret_bytes.to_int64() + working,
  )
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

///|
pub const SOURCE_CREDENTIAL_COMMAND_OUTPUT_BYTES : Int32 = 65536

///|
pub const SOURCE_CREDENTIAL_COMMAND_TIMEOUT_MS : Int32 = 30000

///|
/// The same Site cache serves all acquisitions; the token loan itself is
/// owned by just one acquisition.
pub fn native_local_http_source_command_credential(
  command : @local.InstalledHttpSourceCommandCredential,
  max_secret_bytes : Int32,
  clock : () -> Double,
  run : async (String, ArrayView[String], Map[String, String]) -> Bytes? noraise,
  clear : (Bytes) -> Unit,
) -> async () -> NativeLocalHttpSourceToken? noraise {
  let cache : @connector_io.OAuthRefresh[String, Unit] = @connector_io.OAuthRefresh::new()
  async fn() noraise {
    guard cache.resolve(30000.0, () => Ok(clock()), async fn() noraise {
        guard command.refresh(run, clear) is Some(token) &&
          token.length() <= max_secret_bytes &&
          token.iter().all(unit => unit >= '!' && unit <= '~') &&
          !token.is_empty() else {
          return Err(())
        }
        Ok(token)
      })
      is Ok(token) else {
      return None
    }
    let bytes = @utf8.encode(token)
    Some({
      bytes,
      expires_at_milliseconds: None,
      clear: () => clear(bytes),
      authentication_refused: () => ignore(cache.invalidate(Some(token))),
    })
  }
}
