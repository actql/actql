///|
fn local_read_file_inside(path : String, directory : String) -> Bool {
  path == directory ||
  path.has_prefix(if directory == "/" { "/" } else { directory + "/" })
}

///|
/// Validate presentation paths against this actual original Host and managed
/// Store namespace. This creates no output, read grant or physical ACK. Receipt
/// metadata uses the same boundary rather than writing into its own authority.
pub fn NativeLocalReadPolicyBinding::require_external_file_output_location(
  self : NativeLocalReadPolicyBinding,
  path : String,
  parent : String,
  name : String,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if self.selection.sink != File ||
    !local_read_file_location(path, parent, name) ||
    local_read_file_inside(path, self.host.session.state_path) {
    return Err(SelectionMismatch)
  }
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let managed = match self.capture {
    Some(capture) => capture.managed_root_path_in_original_read()
    None => return Err(SelectionMismatch)
  }
  match managed {
    Err(issue) => Err(Adoption(issue))
    Ok(Some(directory)) if local_read_file_inside(path, directory) =>
      Err(SelectionMismatch)
    Ok(_) => Ok(())
  }
}

///|
/// Acquire and retain only the original parent first. No output is created
/// before the caller has checked this exact attempt's durable history. This
/// receiver is available only under an independently adopted File selection.
pub fn NativeLocalReadPolicyBinding::open_file_output_parent(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
  path : String,
  parent : String,
  name : String,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if self.file_destination is Some(_) {
    return Err(SelectionMismatch)
  }
  match self.require_external_file_output_location(path, parent, name) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.prepare_destination_facts(original, store, request, observed_at) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.file_store = Some(store)
  self.file_preparation = Some((original, request))
  self
  .open_file_output_directory(path, parent, name)
  .bind(_ => {
    self
    .prepare_destination_facts(original, store, request, observed_at)
    .map(_ => ())
  })
}

///|
fn NativeLocalReadPolicyBinding::open_file_output_directory(
  self : Self,
  path : String,
  parent : String,
  name : String,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  let nonce = match self.crypto.random_bytes(32) {
    Ok(value) => value
    Err(issue) => return Err(Adoption(Crypto(issue)))
  }
  let digest = match local_adoption_digest(self.crypto, nonce) {
    Ok(value) => value
    Err(issue) => return Err(Adoption(issue))
  }
  let staging_name = ".actql-result-" + digest[7:].to_owned()
  let destination = local_read_file_destination(
    path,
    parent,
    name,
    staging_name,
    self.selection.max_bytes,
  )
  // Retain before the constructor, its first current check or cleanup can fail.
  self.file_destination = Some(destination)
  destination.open_parent().map_err(issue => FileOutput(issue))
}

///|
/// Exclusive physical creation only after history lookup acknowledged absence.
/// It creates no grant, attempt or receipt and never overwrites an existing
/// destination. The same retained receiver owns every partial failure.
pub fn NativeLocalReadPolicyBinding::create_file_output_writer(
  self : NativeLocalReadPolicyBinding,
  observed_at : String,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if self.selection.sink != File || self.file_original is Some(_) {
    return Err(SelectionMismatch)
  }
  guard self.file_store is Some(store) &&
    self.file_preparation is Some((original, request)) else {
    return Err(FileOutputUnavailable)
  }
  match self.prepare_destination_facts(original, store, request, observed_at) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self
  .open_file_output_writer()
  .bind(_ => {
    self
    .prepare_destination_facts(original, store, request, observed_at)
    .map(_ => ())
  })
}

///|
fn NativeLocalReadPolicyBinding::open_file_output_writer(
  self : Self,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  guard self.file_destination is Some(destination) else {
    return Err(FileOutputUnavailable)
  }
  match destination.create_writer() {
    Ok(_) => ()
    Err(issue) => return Err(FileOutput(issue))
  }
  let file_original = match destination.original_data() {
    Ok(value) => value
    Err(issue) => return Err(FileOutput(issue))
  }
  self.file_original = Some(file_original)
  Ok(())
}

///|
pub fn[Cause] NativeLocalReadPolicyBinding::saved_result_file_sink(
  self : Self,
  cause : (NativeLocalReadBindingIssue) -> Cause,
) -> @host.ClientSavedResultSink[Cause] {
  {
    write: bytes => {
      guard self.file_destination is Some(destination) else {
        return Err((cause(FileOutputUnavailable), @publication.OfferNotInvoked))
      }
      match destination.append(bytes) {
        @result_access.SinkChunkConfirmed => Ok(())
        @result_access.SinkChunkFailed(prefix, tail) => {
          let issue = destination.primary
            .map(value => FileOutput(value))
            .unwrap_or(FileOutputUnavailable)
          Err(
            (cause(issue), @publication.InvokedOfferFailed(prefix, Some(tail))),
          )
        }
      }
    },
    finish: () => {
      if self.file_destination is Some(destination) && destination.finish() {
        Ok(())
      } else {
        Err(cause(FileOutputUnavailable))
      }
    },
  }
}

///|
pub fn NativeLocalReadPolicyBinding::verify_saved_result_file(
  self : Self,
  completion : @publication.ResultDeliveryCompletion[
    @publication.PublicationContract,
  ],
) -> Result[String, NativeLocalReadBindingIssue] {
  guard self.file_destination is Some(destination) &&
    self.file_original is Some(original) else {
    return Err(FileOutputUnavailable)
  }
  destination
  .verify_completed(original)
  .map_err(issue => FileOutput(issue))
  .bind(actual => {
    if actual == (completion.confirmed, completion.sha256) {
      Ok(@publication.publication_contract_json(completion.receipt))
    } else {
      Err(SelectionMismatch)
    }
  })
}

///|
/// Actual child/FD acknowledgement only, independent of the read session and
/// delivery outcome. Failed or unconfirmed close remains on this same binding.
/// This method never creates a second destination or performs another write.
pub fn NativeLocalReadPolicyBinding::close_file_output(
  self : NativeLocalReadPolicyBinding,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  match self.file_destination {
    None => ()
    Some(destination) =>
      match destination.close() {
        Ok(_) => ()
        Err(issue) => return Err(FileOutput(issue))
      }
  }
  self.file_store = None
  self.file_preparation = None
  Ok(())
}

///|
/// Install one sink over the same already-admitted session and the retained
/// exclusive Writer. Session correlation is not authorization: the binding's
/// existing current read/delivery checks remain in the access service.
pub fn NativeLocalReadPolicyBinding::install_file_result_sink(
  self : NativeLocalReadPolicyBinding,
  session : @result_access.NativeResultAccessSession,
  max_output_bytes : Int64,
) -> Result[@result_access.NativeResultSink, NativeLocalReadBindingIssue] {
  guard self.selection.sink == File &&
    self.file_store is Some(store) &&
    self.file_preparation is Some((_, request)) &&
    self.file_destination is Some(destination) &&
    self.file_original is Some(original) &&
    !destination.sink_installed &&
    max_output_bytes >= 0 &&
    max_output_bytes <= self.selection.max_bytes &&
    session.matches_original(store, request) else {
    return Err(SelectionMismatch)
  }
  match destination.original_data() {
    Ok(actual) if actual == original => ()
    Ok(_) => return Err(SelectionMismatch)
    Err(issue) => return Err(FileOutput(issue))
  }
  let sink = match
    @result_access.install_native_result_sink(
      session,
      Int64::min(16384L, Int64::max(1L, max_output_bytes)).to_int(),
      max_output_bytes,
      bytes => destination.append(bytes),
      () => destination.finish(),
    ) {
    Ok(value) => value
    Err(_) => return Err(FileOutputUnavailable)
  }
  destination.sink_installed = true
  Ok(sink)
}
