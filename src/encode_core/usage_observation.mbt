///|
/// Original charged writer cells, including a closed/refused writer. No output,
/// digest, completion, publication or permission can be obtained from this DATA.
/// Observing does not reopen, finish, rewind or alter the original writer.
pub fn observed_writer_usage(writer : Writer) -> (Int32, Int32, Int32) {
  (
    writer.max_bytes - writer.remaining_bytes,
    writer.max_nodes - writer.remaining_nodes,
    writer.peak_depth,
  )
}

///|
/// A refused write's byte extent, observed before any of its bytes were
/// debited. For an object key, the request can be its UTF-16 lower bound.
#derive(Eq, Debug)
pub(all) struct OutputByteRefusal {
  requested : Int32
  available : Int32
  limit : Int32
}

///|
/// Only an original encoded-byte refusal produces this observation. Node,
/// depth, work and provisional buffer limits still report their own failure.
pub fn observed_writer_byte_refusal(writer : Writer) -> OutputByteRefusal? {
  let WriterState(requested) = writer.state
  guard requested > 0 else { return None }
  Some({
    requested,
    available: writer.remaining_bytes,
    limit: writer.max_bytes,
  })
}
