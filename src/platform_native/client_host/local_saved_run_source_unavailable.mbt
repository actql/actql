///|
fn NativeLocalRetainedProductOpening::restore_unavailable_source(
  self : Self,
  queries : NativeLocalJournalReadQueries,
  manifest : Bytes,
  operator_file : String,
  access : NativeLocalSourceAccess,
) -> Result[Unit, NativeLocalAdoptionIssue] {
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
      retained_product_settings_file(queries, operator),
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
    let cursor = native_local_operator_settings_cursor(funding, wire)
    guard @decode.lookup_original_field(cursor, "native")
      .bind(native => @decode.lookup_original_field(native, "local"))
      .bind(operator_settings => {
        @decode.lookup_original_field(operator_settings, "source_file")
      })
      .bind(value => @decode.text(value).to_option())
      is Some(name) &&
      name != operator_file &&
      root.inspect_generation(name) is Ok(None) else {
      return Ok(())
    }
    guard descriptions.iter().find_first(file => file.name == name)
      is Some(original) else {
      return Err(CustodyLost)
    }
    let bytes = retained_product_value(
      retained_product_settings_file(queries, original),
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
    let file = retained_product_value(
      select_native_local_configuration_file(
        name,
        bytes,
        generation,
        self.crypto,
        max_bytes=Some(
          if role.uses_funded_site_inventory_file() {
            original.size
          } else {
            NATIVE_LOCAL_SOURCE_CONFIGURATION_BYTES.to_int64()
          },
        ),
      ),
    )
    self.unavailable_source = Some((file, role))
    self.authorize_source_access(access)
  } catch {
    RetainedProductOpeningStop(issue) => Err(issue)
    NativeLocalOperatorSettingsIssue(_) => Err(CustodyLost)
    _ => Err(Encoding)
  }
}

///|
/// A retained Source can identify a saved Run while its file is absent.
/// It cannot authorize fresh work, including a live metadata read.
pub(all) enum NativeLocalSourceAccess {
  SavedRunRead
  RequireSourceOriginal
}

///|
fn NativeLocalRetainedProductOpening::authorize_source_access(
  self : Self,
  access : NativeLocalSourceAccess,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if access is RequireSourceOriginal && self.unavailable_source is Some(_) {
    return Err(SourceOriginalUnavailable)
  }
  Ok(())
}

///|
fn NativeLocalAdoptionSession::authorize_source_access(
  self : Self,
  access : NativeLocalSourceAccess,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  match self.retained_product {
    Some(opening) => opening.authorize_source_access(access)
    None => Ok(())
  }
}

///|
/// This restriction is checked before lending work. A permitted read still
/// needs its original binding and the current Account decision for each tuple.
pub fn NativeLocalJournalCapture::authorize_source_access(
  self : Self,
  access : NativeLocalSourceAccess,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.session.authorize_source_access(access)
}

///|
fn NativeLocalAdoptionSession::authorize_account_source(
  self : Self,
  tuple : @authorization.AccessTuple,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.authorize_source_access(
    if tuple.operation == "read" {
      SavedRunRead
    } else {
      RequireSourceOriginal
    },
  )
}

///|
pub fn NativeLocalAdoptionIssue::source_access_code(
  self : Self,
  fallback : String,
) -> String {
  match self {
    SourceOriginalUnavailable => "LocalSourceOriginalUnavailable"
    _ => fallback
  }
}
