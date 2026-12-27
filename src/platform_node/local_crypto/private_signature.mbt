///|
#external
priv type NodePrivateKey

///|
extern "js" fn generate_node_ed25519_private_pem(
  provider : NodeCryptoModule,
) -> Bytes =
  #| provider => {
  #|   const {privateKey} = provider.generateKeyPairSync('ed25519', {
  #|     privateKeyEncoding: {format: 'pem', type: 'pkcs8'}
  #|   });
  #|   return new TextEncoder().encode(privateKey);
  #| }

///|
extern "js" fn open_private_pem(
  provider : NodeCryptoModule,
  pem : Bytes,
) -> NodePrivateKey =
  #| (provider, pem) => {
  #|   if (pem.includes(0)) throw new Error('invalid PEM');
  #|   return provider.createPrivateKey({
  #|     key: pem, format: 'pem',
  #|   });
  #| }

///|
extern "js" fn NodePrivateKey::key_type(key : NodePrivateKey) -> String = "key => key.asymmetricKeyType"

///|
extern "js" fn private_public_key(
  provider : NodeCryptoModule,
  key : NodePrivateKey,
) -> NodePublicKey =
  #| (provider, key) => provider.createPublicKey(key)

///|
extern "js" fn sign_private_message(
  provider : NodeCryptoModule,
  key : NodePrivateKey,
  message : Bytes,
) -> Bytes =
  #| (provider, key, message) => provider.sign(null, message, key)

///|
fn decode_node_original_ed25519(
  provider : NodeCryptoModule,
  pem : Bytes,
) -> Result[NodePrivateKey, @signature.NativeSignatureIssue] {
  guard !pem.is_empty() && pem.length() <= 8192 else {
    return Err(InvalidInput)
  }
  observe_crypto_io(() => open_private_pem(provider, pem))
  .map_err(_ => @signature.InvalidPrivateKey("private key decode rejected"))
  .bind(key => {
    if key.key_type() == "ed25519" {
      Ok(key)
    } else {
      Err(UnsupportedKey("private key is not Ed25519"))
    }
  })
}

///|
fn node_original_public_raw32(
  provider : NodeCryptoModule,
  key : NodePrivateKey,
) -> Result[Bytes, @signature.NativeSignatureIssue] {
  observe_crypto_io(() => private_public_key(provider, key).spki_der())
  .map_err(_ => @signature.Verification("public key projection failed"))
  .bind(node_ed25519_public_der_raw32)
}

///|
fn project_node_original_ed25519(
  provider : NodeCryptoModule,
  pem : Bytes,
) -> Result[Bytes, @signature.NativeSignatureIssue] {
  decode_node_original_ed25519(provider, pem).bind(key => {
    node_original_public_raw32(provider, key)
  })
}

///|
/// This receives only the original file bytes borrowed by the signing attempt.
fn sign_node_original_ed25519(
  provider : NodeCryptoModule,
  pem : Bytes,
  expected_public_key : Bytes,
  message : Bytes,
) -> Result[Bytes, @signature.NativeSignatureIssue] {
  guard expected_public_key.length() == 32 && message.length() <= 1048576 else {
    return Err(InvalidInput)
  }
  decode_node_original_ed25519(provider, pem).bind(key => {
    node_original_public_raw32(provider, key).bind(public => {
      guard timing_safe_equal(provider, public, expected_public_key) else {
        return Err(
          InvalidPrivateKey("original private and public keys do not match"),
        )
      }
      observe_crypto_io(() => sign_private_message(provider, key, message)).map_err(_ => {
          @signature.Signing("physical signing result unavailable")
        },
      )
    })
  })
}
