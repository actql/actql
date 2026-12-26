///|
struct Library {
  primitives : LocalCryptoPrimitives
  mut closing : Bool
  mut active_hashes : Int32
  mut active_signatures : Int32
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
fn bind_local_crypto_backend(
  primitives : LocalCryptoPrimitives,
) -> Result[Library, NativeSignatureIssue] {
  Ok({ primitives, closing: false, active_hashes: 0, active_signatures: 0, })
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
  if self.active_hashes == 0 && self.active_signatures == 0 {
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
  Err(UnsupportedTarget)
}

///|
pub fn Library::verify_ed25519(
  self : Library,
  public_key_pem : String,
  message : Bytes,
  signature_base64url : String,
) -> Result[Bool, NativeSignatureIssue] {
  let public_key_length = @utf8.encode(public_key_pem).length()
  guard public_key_length > 0 &&
    public_key_length <= 16384 &&
    message.length() <= 1048576 &&
    signature_base64url.length() == 86 else {
    return Err(InvalidInput)
  }
  let signature = @base64.decode(signature_base64url, url_safe=true) catch {
    _ => return Err(InvalidInput)
  }
  guard signature.length() == 64 &&
    @base64.encode(signature, padding=false, url_safe=true) ==
    signature_base64url else {
    return Err(InvalidInput)
  }
  self
  .require_current()
  .bind(_ => {
    match self.primitives.verify_ed25519 {
      Some(verify) => verify(public_key_pem, message, signature)
      None => Err(UnsupportedTarget)
    }
  })
}

///|
/// The installation owns the exclusive writer and the decision to issue.
/// Derive the public identity from the exact PKCS#8 bytes given to that writer.
pub fn Library::generate_ed25519_key_pair(
  self : Library,
) -> Result[(Bytes, String), NativeSignatureIssue] {
  guard self.require_current() is Ok(_) else { return Err(InvalidInput) }
  guard self.primitives.generate_ed25519_private_pem is Some(generate) &&
    self.primitives.project_original_ed25519 is Some(project) else {
    return Err(UnsupportedTarget)
  }
  generate().bind(pem => {
    guard pem.length() == 119 else {
      return Err(Signing("Ed25519 key generation unavailable"))
    }
    self
    .require_current()
    .bind(_ => project(pem))
    .bind(raw => {
      guard raw.length() == 32 else {
        return Err(Verification("public key projection failed"))
      }
      self.require_current().map(_ => (pem, ed25519_public_spki_pem(raw)))
    })
  })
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
  self : Library,
  public_key_pem : String,
) -> Result[Bytes, NativeSignatureIssue] {
  let public_key_length = @utf8.encode(public_key_pem).length()
  guard public_key_length > 0 &&
    public_key_length <= 16384 &&
    !public_key_pem.contains("\u{0}") else {
    return Err(InvalidInput)
  }
  self
  .require_current()
  .bind(_ => {
    match self.primitives.ed25519_public_key_raw32 {
      Some(project) =>
        project(public_key_pem).bind(raw => {
          if raw.length() == 32 {
            Ok(raw)
          } else {
            Err(Verification("public key projection failed"))
          }
        })
      None => Err(UnsupportedTarget)
    }
  })
}

///|
fn Library::private_cipher(
  self : Library,
  key : Bytes,
  aad : Bytes,
  input : Bytes,
  encrypt : Bool,
) -> Result[Bytes, NativePrivateEvidenceIssue] {
  guard !self.closing else { return Err(CipherRejected) }
  guard self.primitives.private_cipher is Some(perform) else {
    return Err(UnsupportedTarget)
  }
  let expected = if encrypt { input.length() + 28 } else { input.length() - 28 }
  perform(key, aad, input, encrypt).bind(output => {
    if output.length() == expected {
      Ok(output)
    } else {
      Err(CipherRejected)
    }
  })
}

///|
/// Synchronous Web Crypto operations borrowed by the Workerd Host.
/// Absence or failure of a primitive is not a negative tag comparison.
pub fn workerd_crypto_primitives(
  random : (Int32) -> Bytes?,
  compare : (Bytes, Bytes) -> Bool?,
) -> LocalCryptoPrimitives {
  {
    random: count => {
      match random(count) {
        Some(bytes) => Ok(bytes)
        None => Err(Verification("secure random generation failed"))
      }
    },
    equal_tag: (left, right) => {
      match compare(left, right) {
        Some(equal) => Ok(equal)
        None => Err(Verification("secure comparison failed"))
      }
    },
    verify_ed25519: None,
    ed25519_public_key_raw32: None,
    generate_ed25519_private_pem: None,
    sign_original_ed25519: None,
    project_original_ed25519: None,
    private_cipher: None,
  }
}
