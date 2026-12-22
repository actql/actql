///|
// The original filesystem/adoption failure carrier retains these same partial
// Roots and Lock before opening. No separate Owner or cleanup authority exists.
priv enum NativeLocalProductConfigurationOpening {
  ProductNotAttempted
  ProductOpenUnconfirmed
  ProductStaged(NativeLocalStagedProduct)
  ProductRefused
}

///|
priv struct NativeLocalStagedProduct {
  installation : @filesystem.NativeFileOwnership
  source : @filesystem.NativeFileOwnership
  results : @filesystem.NativeFileOwnership
  files : Array[(String, Bytes, @filesystem.NativeFileGeneration)]
}

///|
/// Hold the actual installation directories through first adoption and cleanup.
struct NativeLocalProductConfigurationCapture {
  parent_path : String
  directory_name : String
  root_opening : NativeLocalAdoptionRootOpening
  original : NativeLocalAdoptionOpenFailure
  mut opening : NativeLocalProductConfigurationOpening
  mut closing : Bool
  mut cleanup_acknowledged : Bool
}

///|
fn product_original_names(
  originals : Array[(String, Bytes)],
  effect_http : Array[NativeLocalHttpEffectFiles]?,
) -> Bool {
  // Account and ten installation files. The operator Host is borrowed
  // directly from its own physical original.
  if originals.is_empty() ||
    !@host.client_local_configuration_file_count_supported(
      originals.length() - 1,
      false,
      0,
      0,
      http_effect=effect_http is Some(_),
    ) ||
    (
      effect_http is Some(effects) &&
      !local_http_effect_installations_selected(
        originals.map(file => file.0),
        effects,
      )
    ) {
    return false
  }
  for index, original in originals {
    let name = original.0
    if name == "host.json" ||
      !product_original_file_supported(name, original.1) ||
      (index > 0 && originals[index - 1].0.lexical_compare(name) >= 0) {
      return false
    }
  }
  true
}

///|
fn product_original_file_supported(name : String, body : Bytes) -> Bool {
  local_adoption_name(name) &&
  name.length() <= 64 &&
  !name.has_prefix("product-") &&
  !body.is_empty() &&
  body.length() <= 65536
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
    CurrentOriginalReadRoots(ceiling, primitives) => {
      guard custody is Some(original) else { return Err(InvalidInput) }
      @filesystem.open_root_in_current_read_context_with_custody(
        path,
        ceiling,
        primitives?,
      ).map_err(failure => {
        original.root_acquisition = Some(failure)
        Filesystem(failure.issue())
      })
    }
  }
}

///|
/// Retain this actual capture before open. No I/O, key generation, Resource
/// claim or configuration authority is issued by the selection DATA itself.
pub fn prepare_native_local_product_configuration_capture_in_current_read_context(
  parent_path : String,
  directory_name : String,
  diagnostic_ceiling : Int32,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Result[NativeLocalProductConfigurationCapture, NativeLocalAdoptionIssue] {
  if !local_adoption_name(directory_name) ||
    parent_path.length() > 4096 ||
    diagnostic_ceiling <= 0 {
    return Err(InvalidInput)
  }
  Ok({
    parent_path,
    directory_name,
    root_opening: CurrentOriginalReadRoots(diagnostic_ceiling, root_primitives),
    original: new_local_adoption_open_failure(),
    opening: ProductNotAttempted,
    closing: false,
    cleanup_acknowledged: false,
  })
}

///|
/// Stage a new standard installation's source and results directories in the
/// existing Product capture. The state directory belongs to the Adoption Owner.
pub fn NativeLocalProductConfigurationCapture::stage_installation_configuration(
  self : NativeLocalProductConfigurationCapture,
  originals : Array[(String, Bytes)],
  effect_http~ : Array[NativeLocalHttpEffectFiles]? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.closing {
    return Err(Closed)
  }
  match self.opening {
    ProductNotAttempted => ()
    ProductRefused => return Err(self.original.issue())
    _ => return Err(OriginalResourceScopePending)
  }
  let files = originals.copy()
  files.sort_by((left, right) => left.0.lexical_compare(right.0))
  guard product_original_names(files, effect_http) &&
    files.any(file => file.0 == "account.json") else {
    return Err(InvalidInput)
  }
  self.opening = ProductOpenUnconfirmed
  match self.create_installation_directories_and_files(files) {
    Ok(staged) => {
      self.opening = ProductStaged(staged)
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
fn NativeLocalProductConfigurationCapture::create_installation_directories_and_files(
  self : NativeLocalProductConfigurationCapture,
  files : Array[(String, Bytes)],
) -> Result[NativeLocalStagedProduct, NativeLocalAdoptionIssue] {
  let custody = Some(self.original)
  let (root, root_identity, sync_installation) = match
    self.prepare_installation_directory(custody) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (source, source_identity) = match
    create_product_child(root, "source", custody) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.original.source_root = Some(source)
  let results_name = @host.client_local_publication_results_directory()
  let (results, results_identity) = match
    create_product_child(root, results_name, custody) {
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
  guard root.inspect_directory("source") is Ok(Some(current_source)) &&
    current_source == source_identity &&
    root.inspect_directory(results_name) is Ok(Some(current_results)) &&
    current_results == results_identity else {
    return Err(SourceChanged)
  }
  sync_installation().map(_ => {
    installation: root_identity,
    source: source_identity,
    results: results_identity,
    files: written,
  })
}

///|
fn NativeLocalProductConfigurationCapture::prepare_installation_directory(
  self : Self,
  custody : NativeLocalAdoptionOpenFailure?,
) -> Result[
  (
    @filesystem.Root,
    @filesystem.NativeFileOwnership,
    () -> Result[Unit, NativeLocalAdoptionIssue],
  ),
  NativeLocalAdoptionIssue,
] {
  if self.original.root is Some(root) {
    return root
      .private_ownership()
      .map_err(issue => Filesystem(issue))
      .map(identity => {
        (
          root,
          identity,
          () => root.sync_directory().map_err(issue => Filesystem(issue)),
        )
      })
  }
  local_product_open_parent(self.parent_path, custody, self.root_opening).bind(parent => {
    self.original.parent = Some(parent)
    parent
    .bootstrap_parent_ownership()
    .map_err(issue => Filesystem(issue))
    .bind(parent_identity => {
      create_product_child(parent, self.directory_name, custody).bind(selected => {
        let (root, root_identity) = selected
        self.original.root = Some(root)
        guard root.private_ownership() is Ok(opened) && opened == root_identity else {
          return Err(SourceChanged)
        }
        Ok(
          (
            root,
            root_identity,
            () => {
              guard parent.bootstrap_parent_ownership() is Ok(current_parent) &&
                current_parent == parent_identity &&
                parent.inspect_directory(self.directory_name)
                is Ok(Some(current_root)) &&
                current_root == root_identity else {
                return Err(SourceChanged)
              }
              parent.sync_directory().map_err(issue => Filesystem(issue))
            },
          ),
        )
      })
    })
  })
}

///|
// The staged bytes must still be the actual selected installation originals.
// A same-name or same-size replacement cannot authorize the state owner.
fn NativeLocalStagedProduct::matches_selection(
  self : NativeLocalStagedProduct,
  parent : @filesystem.Root,
  parent_ownership : @filesystem.NativeFileOwnership,
  source_ownership : @filesystem.NativeFileOwnership,
  account : (String, Bytes, @filesystem.NativeFileGeneration),
  settings : NativeLocalConfigurationSelection,
) -> Bool {
  let external_host = settings.operator_host is Some(_)
  guard parent_ownership == self.installation &&
    source_ownership == self.source &&
    parent.inspect_directory("source") is Ok(Some(current_source)) &&
    current_source == self.source &&
    settings.managed is Some(managed) &&
    managed.ownership == self.results &&
    parent.inspect_directory(@host.client_local_publication_results_directory())
    is Ok(Some(current_results)) &&
    current_results == self.results &&
    self.files.length() ==
    settings.files.length() + (if external_host { 0 } else { 1 }) &&
    self.files.contains(account) else {
    return false
  }
  let mut index = 0
  for file in settings.files {
    if external_host && file.name == "host.json" {
      continue
    }
    if self.files.get(index) is Some(staged) && staged.0 == account.0 {
      index += 1
    }
    guard self.files.get(index) is Some(staged) &&
      staged == (file.name, file.body, file.generation) else {
      return false
    }
    index += 1
  }
  true
}

///|
fn create_product_child(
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
/// before the original Roots can retire. A lost operation stays open.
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
