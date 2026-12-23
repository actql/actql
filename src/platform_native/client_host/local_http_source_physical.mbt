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
fn NativeLocalHttpSourceCleanup::read_configured_file(
  self : Self,
  journal : NativeLocalJournalCapture,
  path : String,
  max_bytes : Int32,
  diagnostic_ceiling : Int32,
  primitives? : @filesystem.LocalRootPrimitives,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  guard journal.opening is JournalAcquired(_) else { return Err(Closed) }
  self
  .open_named_file(path, diagnostic_ceiling, false, primitives)
  .bind(pair => {
    let (root, name) = pair
    match
      local_adoption_read(
        root,
        name,
        max_bytes.to_int64(),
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
  public_pem : String,
  diagnostic_ceiling : Int32,
  primitives? : @filesystem.LocalRootPrimitives,
) -> Result[
  @credential_resource.NativeSourceReadCredentialIssuer,
  NativeLocalAdoptionIssue,
] {
  let site = original.definition.site
  self
  .open_named_file(site.signing_key_path, diagnostic_ceiling, true, primitives)
  .bind(pair => {
    pair.0
    .adopt_private_file_projection(pair.1)
    .map_err(issue => Filesystem(issue))
  })
  .bind(key => {
    journal.bind_http_source_credential_in_original_read(
      original, crypto, key, public_pem,
    )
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
  credential_material : String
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
  public_pem : String,
  credential_material : String,
  diagnostic_ceiling : Int32,
  prepare : (NativeLocalHttpSourcePhysical) -> Result[
    (@credential_resource.NativeCredentialScope) -> NativeLocalHttpSourceTransport[
      Issue,
    ],
    NativeLocalAdoptionIssue,
  ],
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[NativeLocalSiteSources, NativeLocalAdoptionIssue] {
  let definition = original.physical_configuration()
  let issuer = match
    self.bind_key(
      journal,
      original,
      crypto,
      public_pem,
      diagnostic_ceiling,
      primitives?,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let ca = match definition.ca_path {
    None => None
    Some(path) =>
      match
        self.read_configured_file(
          journal,
          path,
          definition.max_ca_bytes,
          diagnostic_ceiling,
          primitives?,
        ) {
        Ok(value) if !value.is_empty() => Some(value)
        Ok(_) => return Err(InvalidInput)
        Err(issue) => return Err(issue)
      }
  }
  prepare({
    origin: definition.origin,
    credential_material,
    ca,
    max_response_bytes: definition.bounds.page.max_bytes,
    max_secret_bytes: definition.max_secret_bytes,
  }).bind(transport => {
    original.site_source(runtime, issuer, credential_material, transport, async fn() -> Bool noraise {
      @async.sleep(0)
      true
    })
  })
}

///|
/// Assemble Sources in their adopted order. The installed SDK can suspend at
/// its existing physical key projection; the CLI completes synchronously
/// using the configured public files. Both continue through the same owner.
pub fn[Issue, Reply] NativeLocalHttpSourceCleanup::assemble_sources(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  originals : Array[NativeLocalHttpSourceOriginal],
  crypto : @crypto.Library,
  diagnostic_ceiling : Int32,
  prepare : (NativeLocalHttpSourcePhysical) -> Result[
    (@credential_resource.NativeCredentialScope) -> NativeLocalHttpSourceTransport[
      Issue,
    ],
    NativeLocalAdoptionIssue,
  ],
  finish : (Result[Unit, NativeLocalAdoptionIssue]) -> Reply,
  sources~ : Array[NativeLocalSiteSources],
  resolver_material? : String,
  project_public_key? : (
    String,
    (Result[String, NativeLocalAdoptionIssue]) -> Reply,
  ) -> Reply,
  primitives? : @filesystem.LocalRootPrimitives,
) -> Reply {
  fn advance(start : Int32) -> Reply {
    for index in start..<originals.length() {
      let original = originals[index]
      let definition = original.physical_configuration()
      let credential_material = match definition.secret_path {
        Some(path) => path
        None =>
          match resolver_material {
            Some(value) => value
            None => return finish(Err(InvalidInput))
          }
      }
      let assemble = pem => {
        self.assemble_source(
          journal, runtime, original, crypto, pem, credential_material, diagnostic_ceiling,
          prepare, primitives,
        )
      }
      match definition.public_key_path {
        Some(path) => {
          let result = self
            .read_configured_file(
              journal,
              path,
              8192,
              diagnostic_ceiling,
              primitives?,
            )
            .bind(value => {
              Ok(@utf8.decode(value)) catch {
                _ => Err(InvalidInput)
              }
            })
            .bind(assemble)
          match result {
            Ok(source) => sources.push(source)
            Err(issue) => return finish(Err(issue))
          }
        }
        None => {
          guard project_public_key is Some(project) else {
            return finish(Err(InvalidInput))
          }
          return project(definition.site.signing_key_path, result => {
            match result.bind(assemble) {
              Ok(source) => {
                sources.push(source)
                advance(index + 1)
              }
              Err(issue) => finish(Err(issue))
            }
          })
        }
      }
    }
    finish(Ok(()))
  }
  advance(0)
}
