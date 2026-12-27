///|
/// The host lends the standard node:crypto module to these synchronous ports.
#external
pub type NodeCryptoModule

///|
extern "js" fn observe_crypto_attempt(perform : () -> Unit) -> Bool =
  #| perform => {
  #|   try { perform(); return true; }
  #|   catch { return false; }
  #| }

///|
fn[T] observe_crypto_io(perform : () -> T) -> Result[T, Unit] {
  let value = Ref(None)
  if observe_crypto_attempt(() => value.val = Some(perform())) {
    Ok(value.val.unwrap())
  } else {
    Err(())
  }
}

///|
extern "js" fn random_bytes(
  provider : NodeCryptoModule,
  count : Int32,
) -> Bytes =
  #| (provider, count) => provider.randomBytes(count)

///|
extern "js" fn timing_safe_equal(
  provider : NodeCryptoModule,
  left : Bytes,
  right : Bytes,
) -> Bool =
  #| (provider, left, right) => provider.timingSafeEqual(left, right)

///|
pub fn local_crypto(
  provider : NodeCryptoModule,
) -> @signature.LocalCryptoPrimitives {
  {
    verify_ed25519: Some((key, message, signature) => {
      verify_node_ed25519(provider, key, message, signature)
    }),
    ed25519_public_key_raw32: Some(key => {
      project_node_ed25519_public_key(provider, key)
    }),
    generate_ed25519_private_pem: Some(() => {
      observe_crypto_io(() => generate_node_ed25519_private_pem(provider)).map_err(_ => {
          Signing("Ed25519 key generation unavailable")
        },
      )
    }),
    sign_original_ed25519: Some((key, expected, message) => {
      sign_node_original_ed25519(provider, key, expected, message)
    }),
    project_original_ed25519: Some(key => {
      project_node_original_ed25519(provider, key)
    }),
    private_cipher: Some((key, aad, input, encrypt) => {
      node_private_cipher(provider, key, aad, input, encrypt)
    }),
    random: count => {
      observe_crypto_io(() => random_bytes(provider, count)).map_err(_ => {
        Verification("secure random generation failed")
      })
    },
    equal_tag: (left, right) => {
      observe_crypto_io(() => timing_safe_equal(provider, left, right)).map_err(_ => {
          Verification("secure comparison failed")
        },
      )
    },
  }
}
