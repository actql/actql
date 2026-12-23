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
pub fn NativeLocalHttpSourceCleanup::bind_key(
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
