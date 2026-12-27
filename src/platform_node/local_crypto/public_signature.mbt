///|
#external
priv type NodePublicKey

///|
extern "js" fn open_public_spki(
  provider : NodeCryptoModule,
  der : Bytes,
) -> NodePublicKey =
  #| (provider, der) => provider
  #|   .createPublicKey({ key: der, format: 'der', type: 'spki' })

///|
extern "js" fn NodePublicKey::key_type(key : NodePublicKey) -> String = "key => key.asymmetricKeyType"

///|
extern "js" fn NodePublicKey::spki_der(key : NodePublicKey) -> Bytes =
  #| key => key.export({ format: 'der', type: 'spki' })

///|
extern "js" fn verify_public_signature(
  provider : NodeCryptoModule,
  key : NodePublicKey,
  message : Bytes,
  signature : Bytes,
) -> Bool =
  #| (provider, key, message, signature) =>
  #|   provider.verify(null, message, key, signature)

///|
// Decode the public PEM body and select the SPKI parser explicitly. Node's
// general PEM reader can derive a public key from a private document.
fn decode_node_ed25519_public_key(
  provider : NodeCryptoModule,
  pem : String,
) -> Result[NodePublicKey, @signature.NativeSignatureIssue] {
  let begin = "-----BEGIN PUBLIC KEY-----"
  let end = "-----END PUBLIC KEY-----"
  guard pem.split_once(begin) is Some((before, rest)) &&
    (before.is_empty() || before.has_suffix("\n")) &&
    rest.split_once(end) is Some((body, _)) else {
    return Err(InvalidPublicKey("public key decode failed"))
  }
  let der = @base64.decode(body, ignore_whitespace=true) catch {
    _ => return Err(InvalidPublicKey("public key decode failed"))
  }
  observe_crypto_io(() => open_public_spki(provider, der))
  .map_err(_ => @signature.InvalidPublicKey("public key decode failed"))
  .bind(key => {
    if key.key_type() == "ed25519" {
      Ok(key)
    } else {
      Err(UnsupportedKey("public key is not Ed25519"))
    }
  })
}

///|
fn verify_node_ed25519(
  provider : NodeCryptoModule,
  pem : String,
  message : Bytes,
  signature : Bytes,
) -> Result[Bool, @signature.NativeSignatureIssue] {
  decode_node_ed25519_public_key(provider, pem).bind(key => {
    observe_crypto_io(() => {
      verify_public_signature(provider, key, message, signature)
    }).map_err(_ => @signature.Verification("signature verification failed"))
  })
}

///|
fn project_node_ed25519_public_key(
  provider : NodeCryptoModule,
  pem : String,
) -> Result[Bytes, @signature.NativeSignatureIssue] {
  decode_node_ed25519_public_key(provider, pem).bind(key => {
    observe_crypto_io(() => key.spki_der())
    .map_err(_ => @signature.Verification("public key projection failed"))
    .bind(node_ed25519_public_der_raw32)
  })
}

///|
fn node_ed25519_public_der_raw32(
  der : Bytes,
) -> Result[Bytes, @signature.NativeSignatureIssue] {
  guard der.length() == 44 &&
    der[:12] == b"\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00"[:] else {
    return Err(Verification("public key projection failed"))
  }
  Ok(der[12:].to_owned())
}
