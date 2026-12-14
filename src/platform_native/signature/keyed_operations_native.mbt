///|
#borrow(library, public_key, message, signature)
extern "C" fn verify_ed25519_ffi(
  library : Library,
  public_key : Bytes,
  public_key_length : Int32,
  message : Bytes,
  message_length : Int32,
  signature : Bytes,
  signature_length : Int32,
) -> Int32 = "actql_native_signature_verify_ed25519"

///|
#borrow(library, key, message)
extern "C" fn hmac_sha256_ffi(
  library : Library,
  key : Bytes,
  key_length : Int32,
  message : Bytes,
  message_length : Int32,
) -> Bytes = "actql_native_signature_hmac_sha256"

///|
#borrow(library, expected, supplied)
extern "C" fn equal_tag_ffi(
  library : Library,
  expected : Bytes,
  supplied : Bytes,
) -> Int32 = "actql_native_signature_equal_tag"

///|
#borrow(library, key, aad, input)
extern "C" fn private_cipher_ffi(
  library : Library,
  key : Bytes,
  key_length : Int32,
  aad : Bytes,
  aad_length : Int32,
  input : Bytes,
  input_length : Int32,
  encrypt : Int32,
) -> Bytes = "actql_native_private_evidence_cipher"

///|
#borrow(library, private_der, public_der)
extern "C" fn generate_ed25519_ffi(
  library : Library,
  private_der : Bytes,
  private_length : Int32,
  public_der : Bytes,
  public_length : Int32,
) -> Int32 = "actql_native_signature_generate_ed25519"

///|
#borrow(bytes)
extern "C" fn clear_key_der_ffi(bytes : Bytes, length : Int32) -> Unit = "actql_native_signature_clear_key_der"

///|
let native_hmac_sha256 : @keyed_crypto.HmacSha256[Library, Bytes, Int32] = {
  authenticate: (library, key, message) => {
    hmac_sha256_ffi(library, key, key.length(), message, message.length())
  },
  compare: equal_tag_ffi,
}

///|
let native_ed25519 : @keyed_crypto.Ed25519[Library, Int32, Int32] = {
  verify: (library, public_key, message, signature) => {
    verify_ed25519_ffi(
      library,
      public_key,
      public_key.length(),
      message,
      message.length(),
      signature,
      signature.length(),
    )
  },
  generate: (library, private_der, public_der) => {
    generate_ed25519_ffi(
      library,
      private_der,
      private_der.length(),
      public_der,
      public_der.length(),
    )
  },
  retire_private_der: private_der => {
    clear_key_der_ffi(private_der, private_der.length())
  },
}
