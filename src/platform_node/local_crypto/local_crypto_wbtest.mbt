///|
extern "js" fn test_node_crypto_module() -> NodeCryptoModule = "() => process.getBuiltinModule('node:crypto')"

///|
fn test_local_crypto() -> @signature.LocalCryptoPrimitives {
  local_crypto(test_node_crypto_module())
}
