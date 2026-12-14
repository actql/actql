///|
#external
pub type Sha256Hasher

///|
#module("node:crypto")
extern "js" fn create_hash(algorithm : String) -> Sha256Hasher = "createHash"

///|
pub fn sha256_hasher() -> Sha256Hasher {
  create_hash("sha256")
}

///|
pub extern "js" fn Sha256Hasher::update(self : Self, bytes : Bytes) -> Unit = "(hash, bytes) => { hash.update(bytes); }"

///|
pub extern "js" fn Sha256Hasher::finish(self : Self) -> Bytes = "hash => hash.digest()"

///|
pub fn sha256(bytes : Bytes) -> Bytes {
  let hash = sha256_hasher()
  hash.update(bytes)
  hash.finish()
}

///|
#module("node:crypto")
pub extern "js" fn random_bytes(count : Int32) -> Bytes = "randomBytes"

///|
#module("node:crypto")
pub extern "js" fn random_uuid() -> String = "randomUUID"
