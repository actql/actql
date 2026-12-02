///|
fn initial_crypto_hex_recipe(value : String) -> Bytes raise ClientStop {
  let encoded = @utf8.encode(value)
  if encoded.length() != 64 {
    stop("InitialCryptoProfileUnavailable")
  }
  let digit = fn(byte : Byte) -> Int32 raise ClientStop {
    let value = byte.to_int()
    if value >= 48 && value <= 57 {
      value - 48
    } else if value >= 97 && value <= 102 {
      value - 87
    } else {
      stop("InitialCryptoProfileUnavailable")
    }
  }
  Bytes::makei(32, index => {
    (digit(encoded[index * 2]) * 16 + digit(encoded[index * 2 + 1])).to_byte()
  })
}
