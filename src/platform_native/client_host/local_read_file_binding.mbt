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
  Ok(())
}
