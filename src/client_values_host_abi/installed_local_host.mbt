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
  crypto : @local_crypto.Library
  mut runtime : @installed_host.NativeLocalPackagedRuntime?
  mut retained : @installed_host.NativeLocalRetainedProductOpening?
}

///|
pub(all) enum InstalledLocalRuntimeIssue {
  Read(@installed_arena.InstalledArenaPinnedLocalReadIssue)
  Runtime(@installed_host.NativeLocalPackagedRuntimeIssue)
  Crypto(@local_crypto.NativeSignatureIssue)
  Adoption(@installed_host.NativeLocalAdoptionIssue)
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
      crypto: @local_crypto.bind_local_crypto(crypto),
      runtime: None,
      retained: None,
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
  retained.observe().map(_ => ()).map_err(issue => Adoption(issue))
}

///|
#export_name("clientCloseInstalledLocalRuntime")
pub fn client_close_installed_local_runtime(
  original : InstalledLocalRuntime,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  if original.retained is Some(retained) {
    match retained.close() {
      Err(issue) => return Err(Adoption(issue))
      Ok(_) => original.retained = None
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
