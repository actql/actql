///|
// Read the generation-zero configuration row in the already admitted
// installation snapshot. The retained body supplies custody, never a Source.
fn retained_saved_run_settings_file(
  queries : NativeLocalJournalReadQueries,
  expected : @host.ClientLocalOriginalConfigurationFile,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  let target = @host.client_local_journal_settings_file_point(expected.name)
  queries
  .funded_row(
    @host.ReadKey(target.key),
    target.max_body_bytes,
    NativeLocalJournalReadQueries::fund_bounded_row,
  )
  .map_err(issue => NativeLocalAdoptionIssue::Physical(issue))
  .bind(row => {
    if row.revision == 0L &&
      row.body.length().to_int64() == expected.size &&
      "sha256:" + @sha.hex(row.body) == expected.content_cid {
      Ok(row.body)
    } else {
      Err(CustodyLost)
    }
  })
}

///|
fn NativeLocalRetainedProductOpening::restore_unavailable_source(
  self : Self,
  queries : NativeLocalJournalReadQueries,
  manifest : Bytes,
  operator_file : String,
) -> Result[
  (NativeLocalSelectedFile, NativeLocalSourceInstallation)?,
  NativeLocalAdoptionIssue,
] {
  guard self.acquisition.source_root is Some(root) else {
    return Err(CustodyLost)
  }
  try {
    let descriptions = retained_product_value(
      @host.client_local_retained_product_manifest_descriptions(manifest).map_err(_ => {
          CustodyLost
        },
      ),
    )
    guard descriptions.iter().find_first(file => file.name == operator_file)
      is Some(operator) else {
      return Err(CustodyLost)
    }
    let body = retained_product_value(
      retained_saved_run_settings_file(queries, operator),
    )
    let wire = @utf8.decode(body)
    let funding = Some((retained, execution) => {
      self.resources.prepare_account_construction({
        retained: {
          ..local_account_construction_zero,
          owned_wire_bytes: retained,
        },
        execution: {
          ..local_account_construction_zero,
          owned_wire_bytes: execution,
        },
      })
    })
    let cursor = native_local_operator_settings_cursor(
      funding,
      wire,
      max_input_bytes=65536,
      max_nodes=8192,
    )
    guard @decode.lookup_original_field(cursor, "native")
      .bind(native => @decode.lookup_original_field(native, "local"))
      .bind(operator_settings => {
        @decode.lookup_original_field(operator_settings, "source_file")
      })
      .bind(value => @decode.text(value).to_option())
      is Some(name) &&
      name != operator_file &&
      root.inspect_generation(name) is Ok(None) else {
      return Ok(None)
    }
    guard descriptions.iter().find_first(file => file.name == name)
      is Some(original) else {
      return Err(CustodyLost)
    }
    let bytes = retained_product_value(
      retained_saved_run_settings_file(queries, original),
    )
    let generation : @filesystem.NativeFileGeneration = {
      device: original.device,
      inode: original.inode,
      size: original.size,
    }
    let role = admit_native_local_source_original(name, bytes, funding?)
    guard role.site_file_is_selected(descriptions.map(file => file.name)) else {
      return Err(CustodyLost)
    }
    select_native_local_configuration_file(name, bytes, generation, self.crypto).map(file => {
        Some((file, role))
      },
    )
  } catch {
    RetainedProductOpeningStop(issue) => Err(issue)
    NativeLocalOperatorSettingsIssue(_) => Err(CustodyLost)
    _ => Err(Encoding)
  }
}

///|
/// Whether this adopted original can only serve its saved Runs. This is a
/// restriction on an existing Read, not an independent grant to read any Run.
pub fn NativeLocalJournalCapture::saved_runs_only(self : Self) -> Bool {
  self.session.saved_runs_only()
}

///|
fn NativeLocalAdoptionSession::saved_runs_only(self : Self) -> Bool {
  self.retained_product.bind(opening => opening.unavailable_source) is Some(_)
}
