///|
pub(all) struct InstalledLocalRuntimeSelection {
  root : String
  source : String
  platform : String
  manifest : String
  diagnostic_ceiling : Int32
  state_parent : String
}

///|
struct InstalledLocalRuntime {
  read : @installed_arena.InstalledArenaPinnedLocalRead
  root_opener : @local_filesystem.LocalRootOpener
  read_effective_account : (Bytes) -> Int32
  crypto : @local_crypto.Library
  mut runtime : @installed_host.NativeLocalPackagedRuntime?
  mut retained : @installed_host.NativeLocalRetainedProductOpening?
  mut adoption : @installed_host.NativeLocalAdoptionCapture?
  mut journal : @installed_host.NativeLocalJournalCapture?
  mut submission : InstalledLocalSubmission?
  mut saved_read : InstalledLocalSavedRead?
}

///|
pub(all) enum InstalledLocalRuntimeIssue {
  Read(@installed_arena.InstalledArenaPinnedLocalReadIssue)
  Runtime(@installed_host.NativeLocalPackagedRuntimeIssue)
  Crypto(@local_crypto.NativeSignatureIssue)
  Adoption(@installed_host.NativeLocalAdoptionIssue)
  Journal(@installed_host.NativeLocalAdoptionCaptureIssue)
  Submission(InstalledLocalSubmissionIssue)
  SavedRead(InstalledLocalSavedReadIssue)
}

///|
pub(all) enum InstalledLocalRuntimeFailure {
  Refused(InstalledLocalRuntimeIssue)
  CleanupPending(
    InstalledLocalRuntime,
    InstalledLocalRuntimeIssue,
    InstalledLocalRuntimeIssue,
  )
}

///|
/// Assemble and open the existing Host's Runtime in its original Read.
/// Failed closes stay on the original MoonBit carrier.
#export_name("clientOpenInstalledLocalRuntime")
pub fn client_open_installed_local_runtime(
  profile : @installed_arena.InstalledArenaPinnedLocalReadProfile,
  selection : InstalledLocalRuntimeSelection,
  filesystem : @local_filesystem.LocalFilesystemPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  let capture = fn(
    read : @installed_arena.InstalledArenaPinnedLocalRead,
  ) -> InstalledLocalRuntime {
    {
      read,
      root_opener: @local_filesystem.managed_local_root_opener(filesystem),
      read_effective_account: filesystem.read_effective_account,
      crypto: @local_crypto.bind_local_crypto(crypto),
      runtime: None,
      retained: None,
      adoption: None,
      journal: None,
      submission: None,
      saved_read: None,
    }
  }
  let read = match
    @installed_host.open_native_local_packaged_read_with_pinned_journal(
      selection.source,
      selection.manifest,
      profile,
    ) {
    Ok(read) => read
    Err(Refused(issue)) => return Err(Refused(Read(issue)))
    Err(CleanupPending(read, primary, cleanup)) =>
      return Err(CleanupPending(capture(read), Read(primary), Read(cleanup)))
  }
  let original = capture(read)
  match original.open(selection, journal_open) {
    Ok(_) => Ok(original)
    Err(primary) =>
      match client_close_installed_local_runtime(original) {
        Ok(_) => Err(Refused(primary))
        Err(cleanup) => Err(CleanupPending(original, primary, cleanup))
      }
  }
}

///|
fn InstalledLocalRuntime::open(
  self : Self,
  selection : InstalledLocalRuntimeSelection,
  journal_open : @installed_host.NativeLocalJournalOpen,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard self.read.originals() is Some((host, read, pair)) else {
    return Err(Runtime(OriginalReadUnavailable))
  }
  let opened = @installed_host.open_native_local_packaged_runtime_in_original_host_resources(
    Some((host, read, pair)),
    selection.root,
    selection.source,
    selection.platform,
    selection.manifest,
    selection.diagnostic_ceiling,
    root_opener=self.root_opener,
  )
  match opened {
    Ok(runtime) => self.runtime = Some(runtime)
    Err(Refused(issue)) => return Err(Runtime(issue))
    Err(Pending(runtime, issue)) => {
      self.runtime = Some(runtime)
      return Err(Runtime(issue))
    }
  }
  let retained = @installed_host.prepare_native_local_retained_product_opening(
    selection.state_parent,
    selection.diagnostic_ceiling,
    host,
    pair,
    read,
    self.crypto,
    0L,
    journal_open~,
    root_opener=self.root_opener,
    shared=true,
  )
  self.retained = Some(retained)
  match retained.observe() {
    Err(issue) => return Err(Adoption(issue))
    Ok(_) => ()
  }
  match
    retained.open_sdk_journal(self.read_effective_account, adoption => {
      self.adoption = Some(adoption)
    }) {
    Err(issue) => Err(Journal(issue))
    Ok(journal) => {
      self.journal = Some(journal)
      Ok(())
    }
  }
}

///|
#export_name("clientCloseInstalledLocalRuntime")
pub fn client_close_installed_local_runtime(
  original : InstalledLocalRuntime,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  if original.saved_read is Some(_) {
    return Err(SavedRead(ReadPending))
  }
  if original.submission is Some(submission) {
    match submission.close() {
      Err(issue) => return Err(Submission(issue))
      Ok(_) => original.submission = None
    }
  }
  if original.retained is Some(retained) {
    match retained.close(sdk_adoption?=original.adoption) {
      Err(issue) => return Err(Adoption(issue))
      Ok(_) => {
        original.retained = None
        original.adoption = None
        original.journal = None
      }
    }
  }
  if original.runtime is Some(runtime) {
    match runtime.close() {
      Err(issue) => return Err(Runtime(issue))
      Ok(_) => original.runtime = None
    }
  }
  match original.crypto.close_checked() {
    Err(issue) => return Err(Crypto(issue))
    Ok(_) => ()
  }
  original.read.close().map_err(issue => Read(issue))
}

///|
/// The Node adapter supplies the packaged member index as an original body.
#export_name("clientOpenInstalledLocalSdk")
pub fn client_open_installed_local_sdk(
  root : String,
  artifact : String,
  state_parent : String,
  filesystem : @local_filesystem.LocalFilesystemPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  journal_open : @installed_host.NativeLocalJournalOpen,
) -> Result[InstalledLocalRuntime, InstalledLocalRuntimeFailure] {
  let metadata = @json.parse(artifact) catch {
    _ => return Err(Refused(Runtime(InvalidManifest)))
  }
  guard metadata is Object(fields) &&
    fields.get("sourceSha") is Some(String(source)) &&
    fields.get("platform") is Some(String(platform)) &&
    fields.get("localRuntime") is Some(Object(runtime)) &&
    runtime.get("sha256") is Some(String(manifest)) else {
    return Err(Refused(Runtime(InvalidManifest)))
  }
  let mib = 1048576L
  let policy = @client.client_local_resource_policy()
  guard @client.client_local_preparation_initial_limits(policy) is Some(limits) else {
    return Err(Refused(Runtime(Limit)))
  }
  let read_bytes = limits.retained_bytes + limits.execution_bytes
  let journal_bytes = 48L * mib
  let host_bytes = read_bytes + journal_bytes + read_bytes
  let (host_attempts, read_attempts, journal_attempts) = @installed_arena.installed_local_host_read_attempts()
  let profile : @installed_arena.InstalledArenaPinnedLocalReadProfile = {
    host_bytes,
    host_limits: {
      planning_work: 1024 + limits.planning_work,
      attempts: host_attempts + 1 + limits.attempts,
      holdings: 64 + limits.holdings,
      transfer_bytes: 16L * mib + limits.transfer_bytes,
      retained_bytes: 0L,
      execution_bytes: host_bytes,
    },
    host_control_bytes: mib,
    journal_wal_bytes: 0L,
    read_bytes,
    read_limits: {
      ..limits,
      planning_work: 512,
      attempts: read_attempts,
      holdings: 32,
      transfer_bytes: 8L * mib,
    },
    read_budget: {
      bootstrap_retained: mib,
      bootstrap_execution: mib,
      workspace_execution: 8L * mib,
      read_retained: 7L * mib,
      read_execution: 8L * mib,
    },
    journal_bytes,
    journal_limits: {
      planning_work: 256,
      attempts: journal_attempts,
      holdings: 16,
      transfer_bytes: 8L * mib,
      retained_bytes: 0L,
      execution_bytes: journal_bytes,
    },
    consumer_retained: mib,
    consumer_execution: 8L * mib,
  }
  client_open_installed_local_runtime(
    profile,
    {
      root,
      source,
      platform,
      manifest,
      state_parent,
      diagnostic_ceiling: 4096,
    },
    filesystem,
    crypto,
    journal_open,
  )
}

///|
#export_name("clientInstalledLocalConnect")
pub fn client_installed_local_connect(
  original : InstalledLocalRuntime,
  workspace : String,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(journal) && original.runtime is Some(runtime) else {
    return Err(Adoption(Closed))
  }
  let connected = journal.with_original_read(_ => {
    journal
    .bind_adopted_sdk_run_policy_in_original_read()
    .bind(policy => {
      journal
      .bind_adopted_sdk_runtime_in_original_read(runtime, policy)
      .bind(_ => {
        let (principal, connection) = policy.subjects()
        journal
        .authority_scope_cid_in_original_read(principal, connection)
        .bind(scope => {
          journal
          .issue_epoch_in_original_read(principal, connection, scope, now)
          .bind(epoch => {
            let submission = @json.parse(
              @installed_host.native_client_submission_epoch_wire(epoch),
            ) catch {
              _ => return Err(Encoding)
            }
            guard @client.installed_client_profile(
                false, scope, workspace, false,
              )
              is Object(fields) else {
              return Err(Encoding)
            }
            guard @client.installed_local_result_read_limits(
                @client.client_local_resource_policy(),
              )
              is Some(limits) else {
              return Err(ConfigurationLimit)
            }
            fields["limits"] = limits
            fields["submissionEpoch"] = submission
            Ok(Json::object(fields).stringify())
          })
        })
      })
    })
  })
  connected.bind(value => value).map_err(issue => Adoption(issue))
}
