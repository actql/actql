///|
// The original filesystem/adoption failure carrier retains these same partial
// Roots and Lock before opening. No separate Owner or cleanup authority exists.
priv enum NativeLocalProductConfigurationOpening {
  ProductNotAttempted
  ProductOpenUnconfirmed
  ProductAcquired(NativeLocalProductConfigurationSession)
  ProductSDKStaged(NativeLocalStagedSDKProduct)
  ProductRefused
}

///|
priv struct NativeLocalStagedSDKProduct {
  installation : @filesystem.NativeFileOwnership
  source : @filesystem.NativeFileOwnership
  results : @filesystem.NativeFileOwnership
  files : Array[(String, Bytes, @filesystem.NativeFileGeneration)]
}

///|
/// Trusted installed preparation only. The optional originals select explicit
/// initialization versus restore, not permission or evidence of first use.
/// The same original product marker and exclusive constructor still decide.
struct NativeLocalProductConfigurationCapture {
  parent_path : String
  directory_name : String
  crypto : @crypto.Library
  originals : Array[(String, Bytes)]?
  root_opening : NativeLocalAdoptionRootOpening
  original : NativeLocalAdoptionOpenFailure
  mut opening : NativeLocalProductConfigurationOpening
  mut operation_failed : Bool
  mut closing : Bool
  mut cleanup_acknowledged : Bool
}

///|
fn local_product_open_parent(
  path : String,
  custody : NativeLocalAdoptionOpenFailure?,
  opening : NativeLocalAdoptionRootOpening,
) -> Result[@filesystem.Root, NativeLocalAdoptionIssue] {
  match opening {
    LegacyPrivateRoots =>
      @filesystem.open_root(path).map_err(issue => Filesystem(issue))
    CurrentOriginalReadRoots(ceiling) => {
      guard custody is Some(original) else { return Err(InvalidInput) }
      @filesystem.open_root_in_current_read_context_with_custody(path, ceiling).map_err(failure => {
          original.root_acquisition = Some(failure)
          Filesystem(failure.issue())
        },
      )
    }
  }
}

///|
/// Retain this actual capture before open. No I/O, key generation, Resource
/// claim or configuration authority is issued by the selection DATA itself.
pub fn prepare_native_local_product_configuration_capture_in_current_read_context(
  parent_path : String,
  directory_name : String,
  crypto : @crypto.Library,
  diagnostic_ceiling : Int,
  originals? : Array[(String, Bytes)]? = None,
) -> Result[NativeLocalProductConfigurationCapture, NativeLocalAdoptionIssue] {
  if !local_adoption_name(directory_name) ||
    parent_path.length() > 4096 ||
    diagnostic_ceiling <= 0 {
    return Err(InvalidInput)
  }
  let snapshot = match originals {
    None => None
    Some(values) => {
      let values = values.copy()
      values.sort_by((a, b) => a.0.compare(b.0))
      if !product_original_names(values) {
        return Err(InvalidInput)
      }
      Some(values)
    }
  }
  Ok({
    parent_path,
    directory_name,
    crypto,
    originals: snapshot,
    root_opening: CurrentOriginalReadRoots(diagnostic_ceiling),
    original: new_local_adoption_open_failure(),
    opening: ProductNotAttempted,
    operation_failed: false,
    closing: false,
    cleanup_acknowledged: false,
  })
}

///|
// Publish the original before entering constructor work. Failed return cannot
// replace it or turn an uncertain creation into restore/initialization retry.
pub fn NativeLocalProductConfigurationCapture::open(
  self : NativeLocalProductConfigurationCapture,
) -> Result[NativeLocalProductConfigurationSession, NativeLocalAdoptionIssue] {
  if self.closing {
    return Err(Closed)
  }
  if self.opening is ProductNotAttempted {
    self.opening = ProductOpenUnconfirmed
    let result = match self.originals {
      None =>
        restore_native_local_product_configuration_original(
          self.parent_path,
          self.directory_name,
          self.crypto,
          custody=Some(self.original),
          root_opening=self.root_opening,
        )
      Some(values) =>
        begin_native_local_product_configuration_original(
          self.parent_path,
          self.directory_name,
          values,
          self.crypto,
          custody=Some(self.original),
          root_opening=self.root_opening,
        )
    }
    self.opening = match result {
      Ok(session) => ProductAcquired(session)
      Err(issue) => {
        self.original.original_issue = issue
        ProductRefused
      }
    }
  }
  match self.opening {
    ProductAcquired(session) => Ok(session)
    ProductRefused => Err(self.original.issue())
    _ => Err(OriginalResourceScopePending)
  }
}

///|
/// Keep a failed original Reader/Writer in the same capture through cleanup.
/// A durable claim already attempted by stage_configuration is never reset.
pub fn NativeLocalProductConfigurationCapture::stage_configuration(
  self : NativeLocalProductConfigurationCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.closing {
    return Err(Closed)
  }
  if self.operation_failed {
    return Err(self.original.issue())
  }
  guard self.opening is ProductAcquired(session) else {
    return Err(InvalidInput)
  }
  match session.stage_configuration() {
    Ok(_) => Ok(())
    Err(issue) => {
      self.original.original_issue = issue
      self.operation_failed = true
      Err(issue)
    }
  }
}

///|
/// Stage a new standard installation's source and results directories in the
/// existing Product capture. The state directory belongs to the Adoption Owner.
pub fn NativeLocalProductConfigurationCapture::stage_sdk_configuration(
  self : NativeLocalProductConfigurationCapture,
  originals : @host.ClientLocalProductSDKBootstrapOriginals,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.closing {
    return Err(Closed)
  }
  match self.opening {
    ProductNotAttempted => ()
    ProductRefused => return Err(self.original.issue())
    _ => return Err(OriginalResourceScopePending)
  }
  let files = originals.source_files()
  guard self.originals is None &&
    files.all(file => product_original_file_supported(file.0, file.1)) else {
    return Err(InvalidInput)
  }
  self.opening = ProductOpenUnconfirmed
  match self.create_sdk_directories_and_files(files) {
    Ok(staged) => {
      self.opening = ProductSDKStaged(staged)
      Ok(())
    }
    Err(issue) => {
      self.original.original_issue = issue
      self.opening = ProductRefused
      Err(issue)
    }
  }
}

///|
fn NativeLocalProductConfigurationCapture::create_sdk_directories_and_files(
  self : NativeLocalProductConfigurationCapture,
  files : Array[(String, Bytes)],
) -> Result[NativeLocalStagedSDKProduct, NativeLocalAdoptionIssue] {
  let custody = Some(self.original)
  let parent = match
    local_product_open_parent(self.parent_path, custody, self.root_opening) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.original.parent = Some(parent)
  let parent_identity = match parent.bootstrap_parent_ownership() {
    Ok(identity) => identity
    Err(issue) => return Err(Filesystem(issue))
  }
  let (root, root_identity) = match
    create_sdk_product_child(parent, self.directory_name, custody) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.original.root = Some(root)
  guard root.private_ownership() is Ok(opened_root) &&
    opened_root == root_identity else {
    return Err(SourceChanged)
  }
  let (source, source_identity) = match
    create_sdk_product_child(root, "source", custody) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.original.source_root = Some(source)
  let results_name = @host.client_local_publication_results_directory()
  let (results, results_identity) = match
    create_sdk_product_child(root, results_name, custody) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.original.managed = Some(results)
  guard source.private_ownership() is Ok(opened_source) &&
    opened_source == source_identity &&
    results.private_ownership() is Ok(opened_results) &&
    opened_results == results_identity else {
    return Err(SourceChanged)
  }
  let written : Array[(String, Bytes, @filesystem.NativeFileGeneration)] = []
  for (name, body) in files {
    match local_adoption_write(source, name, body) {
      Ok(generation) => written.push((name, body, generation))
      Err(issue) => return Err(issue)
    }
  }
  guard parent.bootstrap_parent_ownership() is Ok(current_parent) &&
    current_parent == parent_identity &&
    parent.inspect_directory(self.directory_name) is Ok(Some(current_root)) &&
    current_root == root_identity &&
    root.inspect_directory("source") is Ok(Some(current_source)) &&
    current_source == source_identity &&
    root.inspect_directory(results_name) is Ok(Some(current_results)) &&
    current_results == results_identity else {
    return Err(SourceChanged)
  }
  parent
  .sync_directory()
  .map_err(issue => Filesystem(issue))
  .map(_ => {
    installation: root_identity,
    source: source_identity,
    results: results_identity,
    files: written,
  })
}

///|
// The staged bytes must still be the actual selected installation originals.
// A same-name or same-size replacement cannot authorize the state owner.
fn NativeLocalStagedSDKProduct::matches_selection(
  self : NativeLocalStagedSDKProduct,
  parent : @filesystem.Root,
  parent_ownership : @filesystem.NativeFileOwnership,
  source_ownership : @filesystem.NativeFileOwnership,
  account : (String, Bytes, @filesystem.NativeFileGeneration),
  settings : NativeLocalConfigurationSelection,
) -> Bool {
  guard parent_ownership == self.installation &&
    source_ownership == self.source &&
    parent.inspect_directory("source") is Ok(Some(current_source)) &&
    current_source == self.source &&
    settings.managed is Some(managed) &&
    managed.ownership == self.results &&
    parent.inspect_directory(@host.client_local_publication_results_directory())
    is Ok(Some(current_results)) &&
    current_results == self.results &&
    self.files.length() == settings.files.length() + 1 &&
    self.files[0] == account else {
    return false
  }
  for index, file in settings.files {
    if self.files[index + 1] != (file.name, file.body, file.generation) {
      return false
    }
  }
  true
}

///|
fn create_sdk_product_child(
  parent : @filesystem.Root,
  name : String,
  custody : NativeLocalAdoptionOpenFailure?,
) -> Result[
  (@filesystem.Root, @filesystem.NativeFileOwnership),
  NativeLocalAdoptionIssue,
] {
  let identity = match parent.create_directory(name) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  local_adoption_open_child(parent, name, custody).map(root => (root, identity))
}

///|
/// No read or staging replay. The same partial I/O must acknowledge cleanup
/// before the original Roots and Lock can retire. A lost operation stays open.
pub fn NativeLocalProductConfigurationCapture::close(
  self : NativeLocalProductConfigurationCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.closing = true
  if self.cleanup_acknowledged {
    return Ok(())
  }
  if self.opening is ProductOpenUnconfirmed {
    return Err(OriginalResourceScopePending)
  }
  match self.original.retry_cleanup() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if self.opening is ProductAcquired(session) {
    // The original carrier has already retired child I/O and Roots before
    // checking this same Lock. Its checked entrance preserves the actual ACK;
    // the legacy first-close Bool must not be invoked a second time.
    match session.lock.close_checked() {
      Err(issue) => return Err(Filesystem(issue))
      Ok(_) => {
        session.closed = true
        session.close_pending = false
      }
    }
  }
  self.cleanup_acknowledged = true
  Ok(())
}

///|
/// Descriptor acknowledgement only. Returned Session/material aliases, the
/// physical Read and Library/domain/Host remain their actual owner's duties.
pub fn NativeLocalProductConfigurationCapture::descriptor_cleanup_acknowledged(
  self : NativeLocalProductConfigurationCapture,
) -> Bool {
  self.cleanup_acknowledged
}
