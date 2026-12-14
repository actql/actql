///|
test "local generation hashes one original 32-byte entropy observation" {
  let nonce = Bytes::make(32, b'\x01')
  let observations : Array[Int32] = []
  let generation : Result[String, String] = generate_local_opaque_cid(
    count => {
      observations.push(count)
      Ok(nonce)
    },
    bytes => Ok(@sha.hex(bytes)),
  )
  assert_eq(observations, [32])
  assert_eq(
    generation,
    Ok(
      "sha256:72cd6e8422c407fb6d098690f1130b7ded7ec2f7f5e1d30bd9d521f015363793",
    ),
  )
}
