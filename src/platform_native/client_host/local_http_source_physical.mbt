///|
pub struct NativeLocalHttpSourceCleanup {
  priv returns : Array[() -> Bool]
  priv mut closing : Bool
}

///|
pub fn NativeLocalHttpSourceCleanup::new() -> Self {
  { returns: [], closing: false, }
}

///|
pub fn NativeLocalHttpSourceCleanup::retain(
  self : Self,
  close : () -> Bool,
) -> Unit {
  self.returns.push(close)
}

///|
/// Remove the same loan after the caller has its actual physical return ACK.
pub fn NativeLocalHttpSourceCleanup::acknowledge_returned(
  self : Self,
  close : () -> Bool,
) -> Unit {
  for index, original in self.returns {
    if physical_equal(original, close) {
      ignore(self.returns.remove(index))
      return
    }
  }
}

///|
/// Return the outstanding loans without retiring the enclosing Read owner.
pub fn NativeLocalHttpSourceCleanup::return_children(self : Self) -> Bool {
  while self.returns.last() is Some(close) {
    if !close() {
      return false
    }
    ignore(self.returns.pop())
  }
  true
}

///|
pub fn NativeLocalHttpSourceCleanup::close(self : Self) -> Bool {
  // A Site return can remain pending while the Journal is still open.
  self.closing = true
  self.return_children()
}

///|
fn NativeLocalHttpSourceCleanup::open_named_file(
  self : Self,
  path : String,
  diagnostic_ceiling : Int32,
  private_root : Bool,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[(@filesystem.Root, String), NativeLocalAdoptionIssue] {
  let last = path.rev_find("/")
  guard last is Some(index) && index > 0 && index + 1 < path.length() else {
    return Err(InvalidInput)
  }
  let parent = path[:index].to_owned()
  let name = path[index + 1:].to_owned()
  self
  .open_root(parent, diagnostic_ceiling, private_root, primitives)
  .map(root => (root, name))
}

///|
fn NativeLocalHttpSourceCleanup::open_root(
  self : Self,
  parent : String,
  diagnostic_ceiling : Int32,
  private_root : Bool,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[@filesystem.Root, NativeLocalAdoptionIssue] {
  match
    @filesystem.open_root_in_current_read_context_with_custody(
      parent,
      diagnostic_ceiling,
      private_root~,
      primitives?,
    ) {
    Ok(root) => {
      self.retain(() => root.close() is Ok(_))
      Ok(root)
    }
    Err(pending) => {
      self.retain(() => pending.retry_cleanup() is Ok(_))
      Err(Filesystem(pending.issue()))
    }
  }
}

///|
pub fn NativeLocalHttpSourceCleanup::read_configured_file(
  self : Self,
  journal : NativeLocalJournalCapture,
  path : String,
  max_bytes : Int64?,
  diagnostic_ceiling : Int32,
  primitives? : @filesystem.LocalRootPrimitives,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  guard journal.opening is JournalAcquired(_) else { return Err(Closed) }
  self
  .open_named_file(path, diagnostic_ceiling, false, primitives)
  .bind(pair => {
    let (root, name) = pair
    match
      local_adoption_read_observed(
        root,
        name,
        max_bytes,
        prepare=Some(bytes => {
          journal.fund_saved_result_read_metadata(2L * bytes, 3L * bytes)
        }),
      ) {
      Ok((bytes, _)) => Ok(bytes)
      Err(issue) => {
        match issue {
          ReadAcquisitionFailure(failure) =>
            self.retain(() => failure.retry_cleanup() is Ok(_))
          ReadPending(reader, _) => self.retain(() => reader.close() is Ok(_))
          _ => ()
        }
        Err(issue)
      }
    }
  })
}

///|
fn NativeLocalHttpSourceCleanup::bind_key(
  self : Self,
  journal : NativeLocalJournalCapture,
  original : NativeLocalHttpSourceOriginal,
  crypto : @crypto.Library,
  diagnostic_ceiling : Int32,
  primitives? : @filesystem.LocalRootPrimitives,
) -> Result[
  @credential_resource.NativeSourceReadCredentialIssuer,
  NativeLocalAdoptionIssue,
] {
  self.bind_read_key(
    journal,
    original.site.credential,
    match original.project_signer {
      Some(signer) => AdoptedProject(signer)
      None => Installed(original.site.public_key_path)
    },
    crypto,
    diagnostic_ceiling,
    primitives?,
  )
}

///|
priv enum NativeLocalHttpReadSigningMaterial {
  Installed(String?)
  AdoptedProject(NativeLocalProjectSourceSigner)
}

///|
fn NativeLocalHttpSourceCleanup::bind_read_key(
  self : Self,
  journal : NativeLocalJournalCapture,
  site : @credential.InstalledCredentialSite,
  material : NativeLocalHttpReadSigningMaterial,
  crypto : @crypto.Library,
  diagnostic_ceiling : Int32,
  primitives? : @filesystem.LocalRootPrimitives,
) -> Result[
  @credential_resource.NativeSourceReadCredentialIssuer,
  NativeLocalAdoptionIssue,
] {
  match journal.check_current_in_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let key_and_public = match material {
    AdoptedProject(signer) => {
      guard journal.opening is JournalAcquired(host) else { return Err(Closed) }
      signer.restore(host.session).map(key => (key, Some(signer.public_key)))
    }
    Installed(public_key_path) => {
      let expected = match public_key_path {
        None => None
        Some(path) =>
          match
            self.read_configured_file(
              journal,
              path,
              Some(8192L),
              diagnostic_ceiling,
              primitives?,
            ) {
            Ok(bytes) =>
              Some(@utf8.decode(bytes)) catch {
                _ => return Err(InvalidInput)
              }
            Err(issue) => return Err(issue)
          }
      }
      self
      .open_named_file(
        site.signing_key_path,
        diagnostic_ceiling,
        true,
        primitives,
      )
      .bind(pair => {
        pair.0
        .adopt_private_file_projection(pair.1)
        .map_err(issue => Filesystem(issue))
      })
      .map(key => (key, expected))
    }
  }
  key_and_public
  .bind(pair => {
    let (key, expected) = pair
    crypto
    .project_original_ed25519_public_spki(key, expected, close => {
      self.retain(close)
    })
    .map_err(issue => NativeLocalAdoptionIssue::Crypto(issue))
    .bind(pem => {
      journal.bind_read_credential_in_original_read(site, crypto, key, pem)
    })
  })
  .map(pair => {
    self.retain(pair.1)
    pair.0
  })
}

///|
pub fn NativeLocalHttpSourceCleanup::returned(self : Self) -> Bool {
  self.returns.is_empty()
}

///|
/// Physical inputs selected from a single admitted Source original.
pub(all) struct NativeLocalHttpSourcePhysical {
  origin : String
  secret : @local.InstalledHttpSourceSecret
  command : @local.InstalledHttpSourceCommandCredential?
  key_pair : @local.InstalledHttpSourceKeyPair?
  authentication : @connector_io.RestAuth
  ca : Bytes?
  max_response_bytes : Int32
  max_secret_bytes : Int32
}

///|
fn[Issue] NativeLocalHttpSourceCleanup::assemble_source(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  original : NativeLocalHttpSourceOriginal,
  crypto : @crypto.Library,
  credential_material : @credential_resource.NativeCredentialMaterial,
  diagnostic_ceiling : Int32,
  prepare : (NativeLocalHttpSourcePhysical) -> Result[
    () -> NativeLocalHttpSourceTransport[Issue],
    NativeLocalAdoptionIssue,
  ],
  primitives : @filesystem.LocalRootPrimitives?,
  discoveries : Array[NativeLocalHttpDiscoverySite]?,
) -> Result[NativeLocalSiteSources, NativeLocalAdoptionIssue] {
  let ca = match original.site.ca_path {
    None => None
    Some(path) =>
      match
        self.read_configured_file(
          journal,
          path,
          original.max_ca_bytes,
          diagnostic_ceiling,
          primitives?,
        ) {
        Ok(value) if !value.is_empty() => Some(value)
        Ok(_) => return Err(InvalidInput)
        Err(issue) => return Err(issue)
      }
  }
  let issuer = match
    self.bind_key(journal, original, crypto, diagnostic_ceiling, primitives?) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let source_bytes = original.budget.bounds.page.max_bytes
  let max_response_bytes = match (discoveries, original.discovery) {
    (Some(_), Some(discovery)) =>
      source_bytes.max(discovery.describe_bytes).max(discovery.display_bytes)
    _ => source_bytes
  }
  prepare({
    origin: original.site.origin,
    secret: original.site.secret,
    command: original.command,
    key_pair: original.key_pair,
    authentication: original.definition.authentication,
    ca,
    max_response_bytes,
    max_secret_bytes: original.max_secret_bytes,
  }).bind(transport => {
    original.site_source(
      journal,
      runtime,
      issuer,
      credential_material,
      transport,
      async fn() -> Bool noraise {
        @async.sleep(0)
        true
      },
      site_current=() => !self.closing && !journal.closing,
      retain_discovery=discoveries.map(discoveries => {
        discovery => discoveries.push(discovery)
      }),
      retain_cleanup=close => self.retain(close),
    )
  })
}

///|
/// Assemble Sources in their adopted order using the same bounded original
/// key, CA and issuer handling for both installed entries.
pub fn[Issue] NativeLocalHttpSourceCleanup::assemble_sources(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  originals : Array[NativeLocalHttpSourceOriginal],
  crypto : @crypto.Library,
  diagnostic_ceiling : Int32,
  prepare : (NativeLocalHttpSourcePhysical) -> Result[
    () -> NativeLocalHttpSourceTransport[Issue],
    NativeLocalAdoptionIssue,
  ],
  sources~ : Array[NativeLocalSiteSources],
  discoveries? : Array[NativeLocalHttpDiscoverySite],
  host_resolver~ : Bool = false,
  primitives? : @filesystem.LocalRootPrimitives,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.closing else { return Err(Closed) }
  for original in originals {
    let credential : @credential_resource.NativeCredentialMaterial = match
      original.site.secret {
      File(path) => SecretFile(path)
      Environment(_) => HostResolver
      Resolver if host_resolver ||
        original.command is Some(_) ||
        original.key_pair is Some(_) => HostResolver
      Resolver => return Err(InvalidInput)
    }
    match
      self.assemble_source(
        journal, runtime, original, crypto, credential, diagnostic_ceiling, prepare,
        primitives, discoveries,
      ) {
      Ok(source) => sources.push(source)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}
