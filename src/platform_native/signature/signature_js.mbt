///|
/// Synchronous physical capabilities supplied by the installed JS environment.
/// No platform import or new key is made when the Host module is loaded.
pub(all) struct LocalCryptoPrimitives {
  random : (Int32) -> Result[Bytes, NativeSignatureIssue]
  equal_tag : (Bytes, Bytes) -> Result[Bool, NativeSignatureIssue]
}

///|
struct Library {
  primitives : LocalCryptoPrimitives
  mut closing : Bool
  mut active_hashes : Int32
}

///|
struct Sha256Hasher {
  library : Library
  state : @sha.Hasher
  mut retired : Bool
}

///|
/// Bind the caller's installed environment to the same Host crypto interface.
/// This issues neither entropy nor any authorization fact.
pub fn bind_local_crypto(primitives : LocalCryptoPrimitives) -> Library {
  { primitives, closing: false, active_hashes: 0, }
}

///|
pub fn Library::require_current(
  self : Library,
) -> Result[Unit, NativeSignatureIssue] {
  if self.closing {
    Err(InvalidInput)
  } else {
    Ok(())
  }
}

///|
pub fn Library::close_checked(
  self : Library,
) -> Result[Unit, NativeSignatureIssue] {
  self.closing = true
  if self.active_hashes == 0 {
    Ok(())
  } else {
    Err(CleanupPending)
  }
}

///|
pub fn Sha256Hasher::close_checked(
  self : Sha256Hasher,
) -> Result[Unit, NativeSignatureIssue] {
  if !self.retired {
    self.retired = true
    self.library.active_hashes -= 1
  }
  Ok(())
}

///|
pub fn Library::diagnostic_ceiling(_self : Library) -> Int32? {
  None
}

///|
pub fn Library::random_bytes(
  self : Library,
  length : Int32,
) -> Result[Bytes, NativeSignatureIssue] {
  guard length >= 1 && length <= 4096 else { return Err(InvalidInput) }
  self
  .require_current()
  .bind(_ => (self.primitives.random)(length))
  .bind(value => {
    if value.length() != length {
      Err(Verification("secure random generation failed"))
    } else {
      Ok(value)
    }
  })
}

///|
pub fn Library::hmac_sha256(
  self : Library,
  key : Bytes,
  message : Bytes,
) -> Result[Bytes, NativeSignatureIssue] {
  guard key.length() >= 1 && key.length() <= 4096 && message.length() <= 1048576 else {
    return Err(InvalidInput)
  }
  self
  .require_current()
  .map(_ => {
    Bytes::from_array(
      @primitive.hmac(@primitive.SHA256::new(), key[:], message[:]),
    )
  })
}

///|
pub fn Library::verify_hmac_sha256(
  self : Library,
  key : Bytes,
  message : Bytes,
  tag : Bytes,
) -> Result[Bool, NativeSignatureIssue] {
  guard tag.length() == 32 else { return Err(InvalidInput) }
  self
  .hmac_sha256(key, message)
  .bind(expected => (self.primitives.equal_tag)(expected, tag))
}

///|
pub fn Library::sha256_hasher(
  self : Library,
) -> Result[Sha256Hasher, NativeSignatureIssue] {
  self
  .require_current()
  .map(_ => {
    self.active_hashes += 1
    { library: self, state: @sha.hasher(), retired: false, }
  })
}

///|
pub fn Sha256Hasher::update(
  self : Sha256Hasher,
  bytes : Bytes,
) -> Result[Unit, NativeSignatureIssue] {
  guard !self.retired else { return Err(InvalidInput) }
  try {
    @sha.update(self.state, bytes)
    Ok(())
  } catch {
    _ => Err(Verification("SHA-256 update failed"))
  }
}

///|
pub fn Sha256Hasher::finish_hex(
  self : Sha256Hasher,
) -> Result[String, NativeSignatureIssue] {
  guard !self.retired else { return Err(InvalidInput) }
  defer ignore(self.close_checked())
  Ok(@sha.finish_hex(self.state)) catch {
    _ => Err(Verification("SHA-256 finalization failed"))
  }
}

///|
pub fn load_library(
  _path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Library, NativeSignatureIssue] {
  if diagnostic_ceiling is Some(value) && value <= 0 {
    return Err(InvalidInput)
  }
  ignore(@utf8.encode(""))
  Err(UnsupportedTarget)
}

///|
pub fn Library::verify_ed25519(
  _self : Library,
  _public_key_pem : String,
  _message : Bytes,
  _signature_base64url : String,
) -> Result[Bool, NativeSignatureIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::sign_ed25519(
  _self : Library,
  _private_key_pem : Bytes,
  _message : Bytes,
) -> Result[String, NativeSignatureIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::ed25519_public_key_raw32(
  _self : Library,
  _public_key_pem : String,
) -> Result[Bytes, NativeSignatureIssue] {
  Err(UnsupportedTarget)
}

///|
fn Library::private_cipher(
  _self : Library,
  _key : Bytes,
  _aad : Bytes,
  _input : Bytes,
  _encrypt : Bool,
) -> Result[Bytes, NativePrivateEvidenceIssue] {
  Err(UnsupportedTarget)
}
