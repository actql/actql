///|
pub(all) struct QueryResponsePorts[Charge] {
  current : async () -> Result[Unit, @journal.HostError] noraise
  charge : (Bytes) -> Result[Charge, @journal.HostError]
  reject : (Charge) -> Unit
  accept : (Charge, Bytes) -> Result[Unit, @journal.HostError]
  gunzip : (Bytes, Int32) -> Bytes
  sha256 : (Bytes) -> String
}

///|
/// Charge the original wire bytes before decoding or accepting any rows. Keep
/// the two currentness checks and the exact charge through decoder refusal.
pub async fn[Charge] admit_query_response(
  progress : @query.HttpReadProgress,
  wire : Bytes,
  encoding : () -> String,
  max_decoded_bytes : Int32,
  unsupported_encoding : String,
  ports : QueryResponsePorts[Charge],
) -> Result[(String, String), @journal.HostError] noraise {
  let charge = match (ports.charge)(wire) {
    Ok(charge) => charge
    Err(cause) => return Err(cause)
  }
  progress.receive(wire.length())
  if (ports.current)() is Err(cause) {
    return Err(cause)
  }
  let decoded = match
    @journal.attempt(() => {
      match @query.http_read_coding(encoding()) {
        Some(Identity) => wire
        Some(Gzip) => (ports.gunzip)(wire, max_decoded_bytes)
        None => {
          @journal.abort_write(@journal.coded_error(unsupported_encoding))
          panic()
        }
      }
    }) {
    Ok(decoded) => decoded
    Err(cause) => {
      (ports.reject)(charge)
      return Err(cause)
    }
  }
  progress.decode(decoded.length())
  if (ports.current)() is Err(cause) {
    return Err(cause)
  }
  if (ports.accept)(charge, decoded) is Err(cause) {
    return Err(cause)
  }
  Ok(((ports.sha256)(wire), (ports.sha256)(decoded)))
}
