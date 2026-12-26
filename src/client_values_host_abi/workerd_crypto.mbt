///|
#export_name("clientWorkerdCrypto")
pub fn client_workerd_crypto(
  random : (Int32) -> Bytes?,
  compare : (Bytes, Bytes) -> Bool?,
) -> @local_crypto.LocalCryptoPrimitives {
  @local_crypto.workerd_crypto_primitives(random, compare)
}
