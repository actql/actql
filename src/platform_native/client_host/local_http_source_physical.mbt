///|
pub struct NativeLocalHttpSourceCleanup {
  priv returns : Array[() -> Bool]
}

///|
pub fn NativeLocalHttpSourceCleanup::new() -> Self {
  { returns: [], }
}

///|
pub fn NativeLocalHttpSourceCleanup::retain(
  self : Self,
  close : () -> Bool,
) -> Unit {
  self.returns.push(close)
}

///|
pub fn NativeLocalHttpSourceCleanup::close(self : Self) -> Bool {
  while self.returns.last() is Some(close) {
    if !close() {
      return false
    }
    ignore(self.returns.pop())
  }
  true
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
  match
    @filesystem.open_root_in_current_read_context_with_custody(
      parent,
      diagnostic_ceiling,
      private_root~,
      primitives?,
    ) {
    Ok(root) => {
      self.retain(() => root.close() is Ok(_))
      Ok((root, name))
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
  let configuration = original.physical_configuration()
  self.bind_read_key(
    journal,
    configuration.site,
    configuration.public_key_path,
    crypto,
    diagnostic_ceiling,
    primitives?,
  )
}

///|
fn NativeLocalHttpSourceCleanup::bind_read_key(
  self : Self,
  journal : NativeLocalJournalCapture,
  site : @credential.InstalledCredentialSite,
  public_key_path : String?,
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
  .open_named_file(site.signing_key_path, diagnostic_ceiling, true, primitives)
  .bind(pair => {
    pair.0
    .adopt_private_file_projection(pair.1)
    .map_err(issue => Filesystem(issue))
  })
  .bind(key => {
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
  credential_material : @credential_resource.NativeCredentialMaterial
  credential_environment : String?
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
  credential_environment : String?,
  diagnostic_ceiling : Int32,
  prepare : (NativeLocalHttpSourcePhysical) -> Result[
    () -> NativeLocalHttpSourceTransport[Issue],
    NativeLocalAdoptionIssue,
  ],
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[NativeLocalSiteSources, NativeLocalAdoptionIssue] {
  let definition = original.physical_configuration()
  let ca = match definition.ca_path {
    None => None
    Some(path) =>
      match
        self.read_configured_file(
          journal,
          path,
          Some(definition.max_ca_bytes.to_int64()),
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
  prepare({
    origin: definition.origin,
    credential_material,
    credential_environment,
    ca,
    max_response_bytes: definition.bounds.page.max_bytes,
    max_secret_bytes: definition.max_secret_bytes,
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
  host_resolver~ : Bool = false,
  primitives? : @filesystem.LocalRootPrimitives,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  for original in originals {
    let (credential, environment) : (
      @credential_resource.NativeCredentialMaterial,
      String?,
    ) = match original.physical_configuration().secret {
      File(path) => (SecretFile(path), None)
      Environment(name) => (HostResolver, Some(name))
      Resolver if host_resolver => (HostResolver, None)
      Resolver => return Err(InvalidInput)
    }
    match
      self.assemble_source(
        journal, runtime, original, crypto, credential, environment, diagnostic_ceiling,
        prepare, primitives,
      ) {
      Ok(source) => sources.push(source)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}
