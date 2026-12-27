///|
extern "js" fn node_crypto_module() -> @local_crypto.NodeCryptoModule =
  #| () => process.getBuiltinModule('node:crypto')

///|
#export_name("nodeLocalCrypto")
pub fn node_local_crypto() -> @signature.LocalCryptoPrimitives {
  @local_crypto.local_crypto(node_crypto_module())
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
