///|
extern "js" fn node_seal_private_payload(
  provider : NodeCryptoModule,
  key : Bytes,
  aad : Bytes,
  plaintext : Bytes,
) -> Bytes =
  #| (provider, key, aad, plaintext) => {
  #|   const { createCipheriv, randomBytes } = provider;
  #|   const nonce = randomBytes(12);
  #|   const cipher = createCipheriv('aes-256-gcm', key, nonce, { authTagLength: 16 });
  #|   cipher.setAAD(aad);
  #|   const first = cipher.update(plaintext);
  #|   const last = cipher.final();
  #|   const tag = cipher.getAuthTag();
  #|   const output = new Uint8Array(nonce.length + first.length + last.length + tag.length);
  #|   output.set(nonce);
  #|   output.set(first, nonce.length);
  #|   output.set(last, nonce.length + first.length);
  #|   output.set(tag, output.length - tag.length);
  #|   return output;
  #| }

///|
extern "js" fn node_open_private_payload(
  provider : NodeCryptoModule,
  key : Bytes,
  aad : Bytes,
  input : Bytes,
) -> Bytes =
  #| (provider, key, aad, input) => {
  #|   const { createDecipheriv } = provider;
  #|   const cipher = createDecipheriv('aes-256-gcm', key, input.subarray(0, 12), { authTagLength: 16 });
  #|   cipher.setAAD(aad);
  #|   cipher.setAuthTag(input.subarray(-16));
  #|   const first = cipher.update(input.subarray(12, -16));
  #|   let last;
  #|   try {
  #|     last = cipher.final();
  #|     const plaintext = new Uint8Array(first.length + last.length);
  #|     plaintext.set(first);
  #|     plaintext.set(last, first.length);
  #|     return plaintext;
  #|   } finally {
  #|     first.fill(0);
  #|     if (last !== undefined) last.fill(0);
  #|   }
  #| }

///|
fn node_private_cipher(
  provider : NodeCryptoModule,
  key : Bytes,
  aad : Bytes,
  input : Bytes,
  encrypt : Bool,
) -> Result[Bytes, @signature.NativePrivateEvidenceIssue] {
  observe_crypto_io(() => {
    if encrypt {
      node_seal_private_payload(provider, key, aad, input)
    } else {
      node_open_private_payload(provider, key, aad, input)
    }
  }).map_err(_ => @signature.CipherRejected)
}
