///|
/// One AES-256-GCM observation. Supply the existing selected backend and
/// borrow the original key and AAD. Seal takes plaintext and obtains its
/// nonce through the backend. Open takes nonce, ciphertext, then tag as one
/// input. The backend keeps its own observation and error representation.
pub(all) struct Aes256Gcm[Backend, Observation] {
  seal : (Backend, Bytes, Bytes, Bytes) -> Observation
  open : (Backend, Bytes, Bytes, Bytes) -> Observation
}

///|
/// Compute a MAC on the exact borrowed message, or compare two existing tags
/// with the backend's constant-time comparison. The caller owns admission.
pub(all) struct HmacSha256[Backend, Mac, Comparison] {
  authenticate : (Backend, Bytes, Bytes) -> Mac
  compare : (Backend, Bytes, Bytes) -> Comparison
}

///|
/// Verify with the original public PEM and signature encoding. Generation
/// writes into the caller's existing DER buffers, and retire_private_der
/// clears that same private buffer after its caller finishes using it.
pub(all) struct Ed25519[Backend, Verification, Generation] {
  verify : (Backend, Bytes, Bytes, Bytes) -> Verification
  generate : (Backend, Bytes, Bytes) -> Generation
  retire_private_der : (Bytes) -> Unit
}
