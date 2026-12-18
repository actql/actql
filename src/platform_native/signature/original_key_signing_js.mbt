///|
priv enum OriginalSigningRead {
  Opened(@filesystem.Reader)
  OpenFailed(@filesystem.NativeReaderOpenFailure)
}

///|
struct OriginalKeySigningAttempt {
  library : Library
  mut material : (@filesystem.PrivateFileProjection, Bytes, Bytes)?
  mut reader : OriginalSigningRead?
  mut active : Bool
  mut closed : Bool
  mut primary : NativeSignatureIssue?
  mut signature : Bytes?
}

///|
pub fn OriginalKeySigningAttempt::require_original_owner(
  self : Self,
) -> Result[Unit, NativeSignatureIssue] {
  guard !self.closed else {
    return Err(Signing("original signing owner unavailable"))
  }
  Ok(())
}

///|
pub fn Library::prepare_original_key_signing_attempt(
  self : Self,
  key : @filesystem.PrivateFileProjection,
  expected_public_key : Bytes,
  preimage : Bytes,
) -> Result[OriginalKeySigningAttempt, NativeSignatureIssue] {
  guard expected_public_key.length() == 32 && preimage.length() <= 1048576 else {
    return Err(InvalidInput)
  }
  self
  .require_current()
  .bind(_ => {
    guard self.primitives.sign_original_ed25519 is Some(_) else {
      return Err(UnsupportedTarget)
    }
    guard self.active_signatures < 2147483647 else {
      return Err(CleanupPending)
    }
    self.active_signatures += 1
    Ok({
      library: self,
      material: Some(
        (key, Bytes::from_array(expected_public_key.to_array()), preimage),
      ),
      reader: None,
      active: false,
      closed: false,
      primary: None,
      signature: None,
    })
  })
}

///|
extern "js" fn wipe_signing_bytes(bytes : Bytes) -> Unit = "bytes => { bytes.fill(0) }"

///|
extern "js" fn transfer_signing_bytes(
  buffer : Bytes,
  offset : Int32,
  chunk : Bytes,
) -> Unit = "(buffer, offset, chunk) => { buffer.set(chunk, offset); chunk.fill(0) }"

///|
extern "js" fn signing_bytes_view(buffer : Bytes, size : Int32) -> Bytes = "(buffer, size) => buffer.subarray(0, size)"

///|
fn original_signing_file_issue(
  _issue : @filesystem.NativeFilesystemIssue,
) -> NativeSignatureIssue {
  Signing("original private file changed or unavailable")
}

///|
fn OriginalKeySigningAttempt::read_and_sign(
  self : Self,
  key : @filesystem.PrivateFileProjection,
  reader : @filesystem.Reader,
  expected : Bytes,
  message : Bytes,
) -> Result[Bytes, NativeSignatureIssue] {
  let buffer = Bytes::make(8193, 0)
  defer wipe_signing_bytes(buffer)
  let mut used = 0
  while used < buffer.length() {
    match reader.next(Int32::min(1024, buffer.length() - used)) {
      Err(issue) => return Err(original_signing_file_issue(issue))
      Ok(chunk) if chunk.eof => {
        guard used > 0 else {
          return Err(Signing("original private file changed or unavailable"))
        }
        guard self.library.primitives.sign_original_ed25519 is Some(sign) else {
          return Err(UnsupportedTarget)
        }
        return key
          .check_reader(reader)
          .map_err(original_signing_file_issue)
          .bind(_ => {
            self.library
            .require_current()
            .bind(_ => sign(signing_bytes_view(buffer, used), expected, message))
            .bind(signature => {
              guard signature.length() == 64 else {
                return Err(Signing("physical signing result unavailable"))
              }
              key
              .check_reader(reader)
              .map_err(original_signing_file_issue)
              .map(_ => signature)
            })
          })
      }
      Ok(chunk) => {
        let count = chunk.bytes.length()
        guard count > 0 && count <= buffer.length() - used else {
          wipe_signing_bytes(chunk.bytes)
          return Err(Signing("original private file changed or unavailable"))
        }
        transfer_signing_bytes(buffer, used, chunk.bytes)
        used += count
      }
    }
  }
  Err(Signing("original private file changed or unavailable"))
}

///|
fn OriginalKeySigningAttempt::retire_reader(
  self : Self,
) -> Result[Unit, NativeSignatureIssue] {
  let result = match self.reader {
    None => Ok(())
    Some(Opened(reader)) => reader.close()
    Some(OpenFailed(failure)) => failure.retry_cleanup()
  }
  result.map(_ => self.reader = None).map_err(_ => CleanupPending)
}

///|
pub fn OriginalKeySigningAttempt::sign_once(
  self : Self,
) -> Result[String, NativeSignatureIssue] {
  self
  .require_original_owner()
  .bind(_ => {
    guard self.material is Some((key, expected, message)) else {
      return Err(Signing("original signing attempt already spent"))
    }
    self.material = None
    self.active = true
    defer {
      self.active = false
    }
    let signed = self.library
      .require_current()
      .bind(_ => {
        match key.open_reader_with_custody() {
          Err(failure) => {
            self.reader = Some(OpenFailed(failure))
            Err(original_signing_file_issue(failure.issue()))
          }
          Ok(reader) => {
            self.reader = Some(Opened(reader))
            self.read_and_sign(key, reader, expected, message)
          }
        }
      })
    if signed is Err(issue) {
      self.primary = Some(issue)
    }
    self
    .retire_reader()
    .bind(_ => {
      signed.bind(signature => {
        self.library
        .require_current()
        .map(_ => {
          self.signature = Some(signature)
          @base64.encode(signature, padding=false, url_safe=true)
        })
      })
    })
  })
}

///|
pub fn OriginalKeySigningAttempt::original_signature(
  self : Self,
) -> Result[String, NativeSignatureIssue] {
  self
  .require_original_owner()
  .bind(_ => self.library.require_current())
  .bind(_ => {
    guard !self.active &&
      self.reader is None &&
      self.signature is Some(signature) else {
      return Err(Signing("original signature unavailable"))
    }
    Ok(@base64.encode(signature, padding=false, url_safe=true))
  })
}

///|
pub fn OriginalKeySigningAttempt::primary_issue(
  self : Self,
) -> NativeSignatureIssue? {
  self.primary
}

///|
pub fn OriginalKeySigningAttempt::close_checked(
  self : Self,
) -> Result[Unit, NativeSignatureIssue] {
  if self.closed {
    return Ok(())
  }
  guard !self.active else { return Err(CleanupPending) }
  self
  .retire_reader()
  .map(_ => {
    self.closed = true
    self.signature = None
    self.material = None
    self.library.active_signatures -= 1
  })
}
