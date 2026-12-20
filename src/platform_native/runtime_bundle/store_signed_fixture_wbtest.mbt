///|
fn native_bundle_body(revision : String) -> String {
  "{\"bundle_name\":\"native-runtime\",\"components\":[{\"bytes\":\"11\"," +
  "\"cid\":\"sha256:" +
  "5cbfccb321655cdc50146d4dad052ac646ba09180cefd34d8c48cd248166346f\"," +
  "\"role\":\"runtime_executable\"}]," +
  "\"connector_registration\":\"local\",\"connector_revision\":\"local/" +
  revision +
  "\",\"issuer_authority\":\"bundle-authority-a\",\"revision\":\"native/" +
  revision +
  "\",\"strategy_revision\":\"strategy/1\"," +
  "\"target_triple\":\"aarch64-apple-darwin\"," +
  "\"version\":\"actql-remote-runtime-bundle/0.1\"}"
}

///|
fn native_bundle_cid(revision : String) -> String {
  match revision {
    "1" =>
      "sha256:a9be58865e039acd3c0921b70b86b5ede2a2047dbabab24abbad9af51cf09f5d"
    "2" =>
      "sha256:8199ffa40a83b6147f2dc69a44117be8568ff4dada1d506bf4c8ed488573c8a3"
    "3" =>
      "sha256:e829a99edcad82a5fd56b2f68339c25bf7bb0e91ca7d81905427f2c3c30fa88c"
    "4" =>
      "sha256:107c2ea5cbadf49edd7f8508826ae04a72aecf8791588b978b2cfe4fd777cf53"
    _ => ""
  }
}

///|
fn native_bundle_signature(revision : String) -> String {
  match revision {
    "1" =>
      "uEiiGpn1eP-fd03qFXRUB1ADYqE_0kekPwA1HCXMGSdhuk_ecyOECxmymphETVciPuhlFiiA5CS_NW17mTeXAg"
    "2" =>
      "6rqZ1dpERg5vQhVNV6hmpHx3P37JRQXr2a0FB3kyqQVSIWwyJNW_ZlGGcA1YdcBZ54-yhbIOSUM0hBtc0O5kCg"
    "3" =>
      "ZpobnHVpe5065mOgHMVIC82n60vikn37qD0O2Z1F5DcjiEi4dAA9yy8EjKFwblLGyNOxXFEM0RNtzSwcpzz8AQ"
    "4" =>
      "iIUeRdz3abH3gqj7fdCMGn6hoHpY1YBFb_uF1rYezrKgGHZlHA7ANOe2vBSWCvVzfGidPkodx2KB0cYEmN2FDA"
    _ => ""
  }
}

///|
fn native_bundle_authorities() -> Array[NativeRuntimeBundleAuthority] {
  [
    {
      issuer_authority: "bundle-authority-a",
      key_id: "key-a",
      public_key_pem: "-----BEGIN PUBLIC KEY-----\n" +
      "MCowBQYDK2VwAyEA0EqyMnQrtKs6E2i9RhXk5tAiSrcaAWuvhSCjMsl3hzc=\n" +
      "-----END PUBLIC KEY-----\n",
    },
  ]
}
