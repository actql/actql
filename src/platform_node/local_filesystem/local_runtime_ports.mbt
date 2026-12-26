///|
#module("node:crypto")
extern "js" fn timing_safe_equal(left : Bytes, right : Bytes) -> Bool = "timingSafeEqual"

///|
#export_name("nodeLocalCrypto")
pub fn node_local_crypto() -> @signature.LocalCryptoPrimitives {
  {
    verify_ed25519: Some(verify_node_ed25519),
    ed25519_public_key_raw32: Some(project_node_ed25519_public_key),
    generate_ed25519_private_pem: Some(() => {
      observe_local_io(generate_node_ed25519_private_pem).map_err(_ => {
        Signing("Ed25519 key generation unavailable")
      })
    }),
    sign_original_ed25519: Some(sign_node_original_ed25519),
    project_original_ed25519: Some(project_node_original_ed25519),
    private_cipher: Some(node_private_cipher),
    random: count => {
      observe_local_io(() => @crypto.random_bytes(count)).map_err(_ => {
        Verification("secure random generation failed")
      })
    },
    equal_tag: (left, right) => {
      observe_local_io(() => timing_safe_equal(left, right)).map_err(_ => {
        Verification("secure comparison failed")
      })
    },
  }
}

///|
/// The Host's existing adoption decides which original file to pass here.
#export_name("openNodeLocalJournal")
pub fn open_node_local_journal(
  path : String,
  fresh : Bool,
  max_body_bytes : Int64,
) -> Result[@host_sqlite.Database, @host_sqlite.NativeSqliteIssue] {
  @journal.open_host_journal(path, fresh, max_body_bytes)
}

///|
#export_name("openNodeConfiguredHttpsJournal")
pub fn open_node_configured_https_journal(
  path : String,
  fresh : Bool,
  max_body_bytes : Int64,
) -> Result[@host_sqlite.Database, @host_sqlite.NativeSqliteIssue] {
  @journal.open_configured_https_host_journal(path, fresh, max_body_bytes)
}
