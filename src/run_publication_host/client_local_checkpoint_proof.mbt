///|
/// The existing Checkpoint codec prepares and checks the original unsigned
/// Resolution. This opaque value is neither a durable Checkpoint witness nor
/// signing authority, a use claim, private key or accepted approval.
struct ClientLocalCheckpointProof {
  original : @checkpoint.PreparedResolutionProof
}

///|
#derive(Eq, Debug)
pub(all) enum ClientLocalCheckpointProofIssue {
  Checkpoint(@checkpoint.CheckpointIssue)
  Resolution(@checkpoint.ResolutionIssue)
  MissingRequest
  SubmissionReference
  CheckpointBinding(String)
  CheckpointUnit
  ForeignOriginal
}

///|
pub fn prepare_client_local_checkpoint_proof(
  checkpoint_wire : String,
  unsigned_resolution_wire : String,
) -> Result[ClientLocalCheckpointProof, ClientLocalCheckpointProofIssue] {
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  let checkpoint = match
    @checkpoint.admit_checkpoint_wire(checkpoint_wire, limits) {
    Ok(value) => value
    Err(issue) => return Err(Checkpoint(issue))
  }
  match
    @checkpoint.prepare_resolution_proof(
      checkpoint, unsigned_resolution_wire, limits,
    ) {
    Ok(original) => Ok({ original, })
    Err(issue) => Err(Resolution(issue))
  }
}

///|
pub fn ClientLocalCheckpointProof::preimage(
  self : ClientLocalCheckpointProof,
) -> String {
  self.original.preimage()
}

///|
pub fn ClientLocalCheckpointProof::actor(
  self : ClientLocalCheckpointProof,
) -> String {
  self.original.actor()
}

///|
pub fn ClientLocalCheckpointProof::seal(
  self : ClientLocalCheckpointProof,
  key_id : String,
  signature : String,
) -> Result[String, ClientLocalCheckpointProofIssue] {
  match
    @checkpoint.seal_prepared_resolution_proof(self.original, key_id, signature) {
    Ok(wire) => Ok(wire)
    Err(issue) => Err(Resolution(issue))
  }
}
