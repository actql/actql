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
  maximum_plaintext_bytes : Int32,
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
