///|
priv struct NativeLocalProjectSourceSigner {
  projection : Bytes
  public_key : String
}

///|
let local_project_source_signing_file = "local-source-grant-key.pem"

///|
// Called by the explicit installation Write after it has established that
// the Store has never issued this role. A partial file cannot issue grants.
fn NativeLocalAdoptionSession::create_project_source_signer(
  self : Self,
  crypto : @crypto.Library,
) -> Result[NativeLocalProjectSourceSigner, NativeLocalAdoptionIssue] {
  let name = local_project_source_signing_file
  guard self.root.inspect_generation(name) is Ok(None) else {
    return Err(InterruptedInitialization)
  }
  let stage = name + ".stage"
  match self.root.inspect_generation(stage) {
    Ok(Some(interrupted)) =>
      match self.root.reclaim_generation(stage, interrupted) {
        Ok(_) => ()
        Err(issue) => return Err(Filesystem(issue))
      }
    Ok(None) => ()
    Err(issue) => return Err(Filesystem(issue))
  }
  self
  .create_initial_signing_file(crypto, name)
  .map_err(failure => failure.issue())
  .bind(file => {
    file.projection
    .export_original()
    .map_err(issue => Filesystem(issue))
    .map(projection => { projection, public_key: file.public_key_pem, })
  })
}

///|
fn NativeLocalProjectSourceSigner::restore(
  self : Self,
  session : NativeLocalAdoptionSession,
) -> Result[@filesystem.PrivateFileProjection, NativeLocalAdoptionIssue] {
  session.root
  .restore_private_file_projection(self.projection)
  .map_err(issue => Filesystem(issue))
}
