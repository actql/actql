///|
#derive(Eq)
pub struct PayloadByteCount(Int64)

///|
pub fn PayloadByteCount::admit(value : Int64) -> PayloadByteCount? {
  if value >= 0L {
    Some(PayloadByteCount(value))
  } else {
    None
  }
}

///|
pub fn PayloadByteCount::value(self : Self) -> Int64 {
  self.0
}

///|
pub struct PayloadDigest(String)

///|
pub fn PayloadDigest::admit(wire : String) -> PayloadDigest? {
  if valid_sha256_cid(wire) {
    Some(PayloadDigest(wire))
  } else {
    None
  }
}

///|
pub fn PayloadDigest::wire(self : Self) -> String {
  self.0
}

///|
/// Preserve the producer's representation until the existing physical write.
pub(all) enum PayloadWriteFragment {
  EncodedPayloadBytes(Bytes)
  PayloadText(String)
}

///|
/// A borrowed, already admitted writer. Its Host retains admission, sealing
/// and release; a fragment transfers neither the writer nor its close right.
pub(open) trait PayloadWriter {
  fn append_payload(Self, PayloadWriteFragment) -> Unit raise
}

///|
pub(all) enum PayloadWriteProgress {
  PayloadWriteMore
  PayloadWriteComplete
}

///|
/// Write one replay fragment, or the tail after end of input. Producer
/// refusals are data, while the original physical writer refusal may raise.
pub fn[W : PayloadWriter, Issue] write_payload_step(
  writer : W,
  next : () -> Result[PayloadWriteFragment?, Issue],
  finish : () -> Result[PayloadWriteFragment, Issue],
) -> Result[PayloadWriteProgress, Issue] raise {
  match next() {
    Ok(Some(fragment)) => {
      writer.append_payload(fragment)
      Ok(PayloadWriteMore)
    }
    Ok(None) =>
      match finish() {
        Ok(tail) => {
          writer.append_payload(tail)
          Ok(PayloadWriteComplete)
        }
        Err(issue) => Err(issue)
      }
    Err(issue) => Err(issue)
  }
}
