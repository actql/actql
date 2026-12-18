///|
// Read the configured TLS authority under the same retained Model Read. A
// refusal retains any original file cleanup with the caller's physical Call.
fn NativeLocalJournalCapture::read_model_http_ca_in_original_read(
  self : Self,
  path : String,
  retain_stop : (() -> Bool) -> Unit,
) -> Result[Bytes, NativeClientModelHttpIssue] {
  let custody = new_local_adoption_open_failure()
  let body = self.read_model_http_ca(path, custody)
  if body is Err(Original(issue)) {
    custody.original_issue = issue
  }
  match custody.retry_cleanup() {
    Ok(_) => body
    Err(issue) => {
      retain_stop(() => custody.retry_cleanup() is Ok(_))
      body.bind(_ => Err(Original(issue)))
    }
  }
}

///|
fn NativeLocalJournalCapture::read_model_http_ca(
  self : Self,
  path : String,
  custody : NativeLocalAdoptionOpenFailure,
) -> Result[Bytes, NativeClientModelHttpIssue] {
  self
  .check_original_read_lifetime()
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(_ => {
    guard self.session.retained_product is Some(product) &&
      product.root_primitives is Some(port) &&
      self.original_resources is Some(resources) else {
      return Err(Original(OriginalResourceScopePending))
    }
    let canonical = match (port.real_path)(path) {
      Ok(path) => path
      Err(issue) => return Err(Original(Filesystem(issue)))
    }
    guard native_local_input_file_location("/", canonical)
      is Some((parent, name)) else {
      return Err(Original(InvalidInput))
    }
    let root = match
      @filesystem.open_root_in_current_read_context_with_custody(
        parent,
        product.diagnostic_ceiling,
        primitives=port,
      ) {
      Ok(root) => root
      Err(failure) => {
        custody.root_acquisition = Some(failure)
        return Err(Original(Filesystem(failure.issue())))
      }
    }
    custody.root = Some(root)
    root
    .observe_file(name)
    .map_err(issue => NativeClientModelHttpIssue::Original(Filesystem(issue)))
    .bind(file => {
      let generation = match file.generation() {
        Ok(generation) => generation
        Err(issue) => return Err(Original(Filesystem(issue)))
      }
      let size = generation.size
      guard size > 0L &&
        size <= 2147483647L &&
        resources.read.physical_copy_buffer_extent(size) is Some(backing) &&
        local_account_construction_cost(
          local_account_file_read_construction(size, true).execution,
        )
        is Some(construction) else {
        return Err(Original(ConfigurationLimit))
      }
      self
      .fund_model_http_material_in_original_read(construction, backing)
      .bind(_ => {
        local_adoption_reader_result(file.open_reader_with_custody())
        .bind(reader => {
          local_adoption_read_reader(reader, generation, original=Some(file))
        })
        .bind(value => {
          guard (port.real_path)(path) is Ok(current) && current == canonical else {
            return Err(SourceChanged)
          }
          Ok(value.0)
        })
        .map_err(issue => Original(issue))
      })
    })
  })
}
