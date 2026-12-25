///|
test "native RS256 projects and signs the same bounded encrypted PEM" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_RS256_LIBRARY") is Some(path) else {
    return
  }
  let encoded = @env.get_env_var("ACTQL_TEST_RS256_FIXTURE_PEM").unwrap()
  let pem = @utf8.encode(encoded)
  let password = b"fixture-password"
  let library = load_library(path).unwrap()
  let maximum = 4096
  let body = b"actql-rs256-fixture"
  assert_true(library.rs256_spki_sha256(pem, b"wrong", maximum) is Err(_))
  assert_true(
    library.rs256_spki_sha256(pem, password, pem.length() - 1) is Err(_),
  )
  let digest = library.rs256_spki_sha256(pem, password, maximum).unwrap()
  assert_eq(
    @base64.encode(digest.exact_view()),
    @env.get_env_var("ACTQL_TEST_RS256_FIXTURE_DIGEST").unwrap(),
  )
  let signature = library.sign_rs256(pem, password, body, maximum).unwrap()
  assert_eq(
    @base64.encode(signature.exact_view()),
    @env.get_env_var("ACTQL_TEST_RS256_FIXTURE_SIGNATURE").unwrap(),
  )
  library.close_checked().unwrap()
}
