///|
extern "js" fn node_seal_private_payload(
  key : Bytes,
  aad : Bytes,
  plaintext : Bytes,
) -> Bytes =
  #| (key, aad, plaintext) => {
  #|   const { createCipheriv, randomBytes } = process.getBuiltinModule('node:crypto');
  #|   const nonce = randomBytes(12);
  #|   const cipher = createCipheriv('aes-256-gcm', key, nonce, { authTagLength: 16 });
  #|   cipher.setAAD(aad);
  #|   return Buffer.concat([nonce, cipher.update(plaintext), cipher.final(), cipher.getAuthTag()]);
  #| }

///|
extern "js" fn node_open_private_payload(
  key : Bytes,
  aad : Bytes,
  input : Bytes,
) -> Bytes =
  #| (key, aad, input) => {
  #|   const { createDecipheriv } = process.getBuiltinModule('node:crypto');
  #|   const cipher = createDecipheriv('aes-256-gcm', key, input.subarray(0, 12), { authTagLength: 16 });
  #|   cipher.setAAD(aad);
  #|   cipher.setAuthTag(input.subarray(-16));
  #|   const first = cipher.update(input.subarray(12, -16));
  #|   let last;
  #|   try {
  #|     last = cipher.final();
  #|     return Buffer.concat([first, last]);
  #|   } finally {
  #|     first.fill(0);
  #|     if (last !== undefined) last.fill(0);
  #|   }
  #| }

///|
fn node_private_cipher(
  key : Bytes,
  aad : Bytes,
  input : Bytes,
  encrypt : Bool,
) -> Result[Bytes, @signature.NativePrivateEvidenceIssue] {
  observe_local_io(() => {
    if encrypt {
      node_seal_private_payload(key, aad, input)
    } else {
      node_open_private_payload(key, aad, input)
    }
  }).map_err(_ => @signature.CipherRejected)
}
