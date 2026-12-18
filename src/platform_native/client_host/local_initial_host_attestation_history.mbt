///|
// Only authenticated initial Host originals may use the distinct Host-purpose
// storage entry. Existing Reviewer callers/records keep their original law.
fn local_initial_signing_original_history_locked(
  host : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[
  @credential_resource.NativeLocalSigningHistoryCandidate,
  @credential_resource.NativeCredentialResourceIssue,
] {
  guard original.grant is SigningGrant(grant) else {
    return Err(@credential_resource.InvalidConfiguration)
  }
  let access : @credential_resource.NativeLocalSigningHistoryReadAccess? = Some({
      database: operations.reads.database,
      lookup_claim: operations.lookup_claim,
      read: operations.reads.read,
      scan: operations.reads.scan,
    },
  )
  if @credential.local_signing_credential_grant_scope(grant).purpose ==
    @credential.HostAttestation {
    if local_host_preparation_kind(original) is None {
      return Err(@credential_resource.InvalidConfiguration)
    }
    @credential_resource.prepare_native_local_initial_host_signing_history_candidate(
      host.database,
      grant,
      access~,
    )
  } else {
    @credential_resource.prepare_native_local_original_signing_history_candidate(
      host.database,
      grant,
      access~,
    )
  }
}
