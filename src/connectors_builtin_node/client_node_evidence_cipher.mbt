///|
#external
priv type NodeModelEvidenceDecipher

///|
#module("node:crypto")
extern "js" fn node_model_evidence_decipher(
  algorithm : String,
  key : Bytes,
  nonce : Bytes,
) -> NodeModelEvidenceDecipher = "createDecipheriv"

///|
extern "js" fn NodeModelEvidenceDecipher::aad(self : Self, aad : Bytes) -> Unit = "(cipher, aad) => { cipher.setAAD(aad); }"

///|
extern "js" fn NodeModelEvidenceDecipher::tag(self : Self, tag : Bytes) -> Unit = "(cipher, tag) => { cipher.setAuthTag(tag); }"

///|
extern "js" fn NodeModelEvidenceDecipher::update(
  self : Self,
  bytes : Bytes,
) -> Bytes = "(cipher, bytes) => cipher.update(bytes)"

///|
extern "js" fn NodeModelEvidenceDecipher::finish(self : Self) -> Bytes = "cipher => cipher.final()"

///|
#external
priv type NodeModelEvidenceCipher

///|
#module("node:crypto")
extern "js" fn node_model_evidence_cipher(
  algorithm : String,
  key : Bytes,
  nonce : Bytes,
) -> NodeModelEvidenceCipher = "createCipheriv"

///|
extern "js" fn NodeModelEvidenceCipher::aad(self : Self, aad : Bytes) -> Unit = "(cipher, aad) => { cipher.setAAD(aad); }"

///|
extern "js" fn NodeModelEvidenceCipher::encrypt(
  self : Self,
  bytes : Bytes,
) -> Bytes = "(cipher, bytes) => cipher.update(bytes)"

///|
extern "js" fn NodeModelEvidenceCipher::finish(self : Self) -> Bytes = "cipher => cipher.final()"

///|
extern "js" fn NodeModelEvidenceCipher::tag(self : Self) -> Bytes = "cipher => cipher.getAuthTag()"

///|
fn seal_node_evidence_payload(key : Bytes, aad : Bytes, plain : Bytes) -> Bytes {
  let nonce = node_content_random_bytes(12)
  let cipher = node_model_evidence_cipher("aes-256-gcm", key, nonce)
  cipher.aad(aad)
  let encrypted = cipher.encrypt(plain)
  let tail = cipher.finish()
  nonce + encrypted + tail + cipher.tag()
}

///|
fn open_node_evidence_payload(
  key : Bytes,
  aad : Bytes,
  encoded : Bytes,
) -> Bytes {
  let end = encoded.length() - 16
  let cipher = node_model_evidence_decipher(
    "aes-256-gcm",
    key,
    encoded[0:12].to_owned(),
  )
  cipher.aad(aad)
  cipher.tag(encoded[end:].to_owned())
  let bytes = cipher.update(encoded[12:end].to_owned())
  bytes + cipher.finish()
}
