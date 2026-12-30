///|
/// Exact Local connector entry selected from the admitted Project. A Host
/// still resolves the root and owns currentness, account checks and I/O.
pub struct ClientProjectLocalFiles {
  priv connection : String
  priv csv_tables : Array[@row_host.LocalCsvTable]
  root : String
  content_version : Bool
  priv resource_classifications : Map[String, @environment.DataClassification]?
}

///|
#derive(Eq, Debug)
pub(all) enum ClientProjectLocalFilesIssue {
  InvalidLocalFilesConnection
  LocalFilesVersionUnavailable
  LocalIcebergUnsupported
  CsvTable(@row_host.LocalCsvTableIssue)
}

///|
pub fn client_project_local_files_issue_code(
  issue : ClientProjectLocalFilesIssue,
) -> String {
  match issue {
    InvalidLocalFilesConnection => "InvalidLocalFilesConnection"
    LocalFilesVersionUnavailable => "LocalFilesVersionUnavailable"
    LocalIcebergUnsupported => "LocalIcebergUnsupported"
    CsvTable(table) => @row_host.local_csv_table_issue_code(table)
  }
}

///|
/// Use the exact original span retained in the Project connection index.
/// Validate all selected table declarations before returning any member.
pub fn ClientProjectConnections::local_files(
  self : Self,
  index : Int32,
  max_path_bytes : Int32,
  max_depth : Int32,
) -> Result[ClientProjectLocalFiles, ClientProjectLocalFilesIssue] {
  guard self.at(index) is Some((connection, "local", wire)) else {
    return Err(InvalidLocalFilesConnection)
  }
  project_local_files_from_entry(
    connection,
    wire,
    max_path_bytes,
    max_depth,
    csv_only=false,
    entry_funding=_ => Ok(()),
    retain_classifications=_ => Ok(()),
    issue=issue => issue,
  )
}

///|
/// Construct the selected Local member under its original Project allowance.
/// The parse and each exact table projection reserve before construction.
/// This route accepts file views and CSV tables; each table must be supported.
pub fn[E] ClientProjectConnections::funded_local_files(
  self : Self,
  index : Int32,
  max_path_bytes : Int32,
  max_depth : Int32,
  grow : (@execution.PreparationRepresentationUnits) -> Result[Unit, E],
  issue : (ClientProjectLocalFilesIssue) -> E,
  working~ : ((@execution.PreparationRepresentationUnits) -> Result[Unit, E])? = None,
) -> Result[ClientProjectLocalFiles, E] {
  guard self.at(index) is Some((connection, "local", wire)) &&
    client_project_connections_admission_construction_inventory(wire)
    is Some(inventory) else {
    return Err(issue(InvalidLocalFilesConnection))
  }
  working.unwrap_or(grow)(inventory).bind(_ => {
    project_local_files_from_entry(
      connection,
      wire,
      max_path_bytes,
      max_depth,
      csv_only=true,
      entry_funding=entry_inventory => {
        match working {
          None => grow(entry_inventory)
          Some(prepare) => {
            // The bounded member cursor is still live inside this callback.
            guard @execution.compose_preparation_representation([
                inventory, entry_inventory,
              ])
              is Some(overlap) else {
              return Err(issue(InvalidLocalFilesConnection))
            }
            prepare(overlap)
          }
        }
      },
      retain_table=table => {
        guard working is Some(_) else { return Ok(()) }
        guard table.retained_inventory() is Some(retained) else {
          return Err(issue(InvalidLocalFilesConnection))
        }
        grow(retained)
      },
      retain_classifications=classifications => {
        guard working is Some(_) else { return Ok(()) }
        guard retained_local_resource_classification_inventory(classifications)
          is Some(retained) else {
          return Err(issue(InvalidLocalFilesConnection))
        }
        grow(retained)
      },
      issue~,
    ).bind(original => {
      guard working is Some(_) else { return Ok(original) }
      // Connection aliases the catalog entry. The returned root and table
      // vector survive after the preserving parser and cursor have returned.
      let wrapper : @execution.PreparationRepresentationUnits = {
        record_headers: 2L,
        reference_slots: 4L,
        scalar_words: 1L,
        owned_utf16_units: original.root.length().to_int64(),
        owned_wire_bytes: 0L,
      }
      guard @execution.preparation_array_representation(
          1L,
          original.csv_tables.length().to_int64(),
          true,
        ).bind(array => {
          @execution.compose_preparation_representation([wrapper, array])
        })
        is Some(retained) else {
        return Err(issue(InvalidLocalFilesConnection))
      }
      grow(retained).map(_ => original)
    })
  })
}

///|
fn[E] project_local_files_from_entry(
  connection : String,
  wire : String,
  max_path_bytes : Int32,
  max_depth : Int32,
  csv_only~ : Bool,
  entry_funding~ : (@execution.PreparationRepresentationUnits) -> Result[
    Unit,
    E,
  ],
  retain_table~ : (@row_host.LocalCsvTable) -> Result[Unit, E] = _ => Ok(()),
  retain_classifications~ : (Map[String, @environment.DataClassification]) -> Result[
    Unit,
    E,
  ],
  issue~ : (ClientProjectLocalFilesIssue) -> E,
) -> Result[ClientProjectLocalFiles, E] {
  guard project_metadata_cursor(@utf8.encode(wire)) is Ok(original) &&
    @decode.lookup_original_field(original, "root") is Some(root) &&
    @decode.is_text(root) &&
    project_configuration_text(root) is Some(root) &&
    @scalar.admit_utf8_length(root, 4096) is Ok(_) else {
    return Err(issue(InvalidLocalFilesConnection))
  }
  let content_version = match
    @decode.lookup_original_field(original, "version") {
    None => false
    Some(value) if @decode.is_text(value) &&
      @decode.text(value) == Ok("content") => true
    _ => return Err(issue(LocalFilesVersionUnavailable))
  }
  let resource_classifications = match
    @decode.lookup_original_field(original, "resourceClassifications") {
    None => None
    Some(field) => {
      let span = @decode.cursor_span(field)
      guard @decode.object_length(field) is Some(count) &&
        span.end_byte >= span.start_byte &&
        local_resource_classification_inventory(
          count.to_int64(),
          (span.end_byte - span.start_byte).to_int64(),
        )
        is Some(inventory) else {
        return Err(issue(InvalidLocalFilesConnection))
      }
      match entry_funding(inventory) {
        Ok(_) => ()
        Err(cause) => return Err(cause)
      }
      guard @environment.admit_source_resource_classifications(field)
        is Some(classifications) else {
        return Err(issue(InvalidLocalFilesConnection))
      }
      match retain_classifications(classifications) {
        Ok(_) => Some(classifications)
        Err(cause) => return Err(cause)
      }
    }
  }
  if local_project_uses_iceberg(original, "default_format") {
    return Err(issue(LocalIcebergUnsupported))
  }
  let csv_tables = []
  if @decode.lookup_original_field(original, "tables") is Some(tables) &&
    @decode.object_length(tables) is Some(count) {
    let mut selected = 0
    for position in 0..<count {
      guard @decode.field_at(tables, position) is Some((_, table)) else {
        return Err(issue(InvalidLocalFilesConnection))
      }
      if @row_host.local_csv_table_is_selected(table) {
        selected += 1
        if selected > @row_host.local_file_max_csv_views() {
          return Err(issue(InvalidLocalFilesConnection))
        }
      } else if local_project_uses_iceberg(table, "format") {
        return Err(issue(LocalIcebergUnsupported))
      } else if csv_only {
        return Err(issue(InvalidLocalFilesConnection))
      }
    }
    for position in 0..<count {
      guard @decode.field_at(tables, position) is Some((resource, table)) else {
        return Err(issue(InvalidLocalFilesConnection))
      }
      if @row_host.local_csv_table_is_selected(table) {
        guard @row_host.local_csv_table_construction_inventory(table)
          is Some(inventory) else {
          return Err(issue(InvalidLocalFilesConnection))
        }
        match entry_funding(inventory) {
          Ok(_) => ()
          Err(cause) => return Err(cause)
        }
        match
          @row_host.prepare_local_csv_table(
            resource, table, max_path_bytes, max_depth,
          ) {
          Ok(Some(table)) =>
            match retain_table(table) {
              Ok(_) => csv_tables.push(table)
              Err(issue) => return Err(issue)
            }
          Ok(None) => return Err(issue(InvalidLocalFilesConnection))
          Err(cause) => return Err(issue(CsvTable(cause)))
        }
      }
    }
  } else if csv_only &&
    @decode.lookup_original_field(original, "tables") is Some(_) {
    return Err(issue(InvalidLocalFilesConnection))
  }
  Ok({
    connection,
    root,
    content_version,
    resource_classifications,
    csv_tables,
  })
}

///|
fn retained_local_resource_classification_inventory(
  classifications : Map[String, @environment.DataClassification],
) -> @execution.PreparationRepresentationUnits? {
  let mut resource_units = 0L
  for resource, _ in classifications {
    resource_units += resource.length().to_int64()
  }
  local_resource_classification_inventory(
    classifications.length().to_int64(),
    resource_units,
  )
}

///|
fn local_resource_classification_inventory(
  count : Int64,
  resource_units : Int64,
) -> @execution.PreparationRepresentationUnits? {
  @shape.map_construction_extent(1L, count).map(map => {
    record_headers: map.record_headers + count,
    reference_slots: map.reference_slots,
    scalar_words: map.scalar_words,
    owned_utf16_units: resource_units,
    owned_wire_bytes: 0L,
  })
}

///|
fn local_project_uses_iceberg(
  configuration : @decode.Cursor,
  field : String,
) -> Bool {
  @decode.lookup_original_field(configuration, field) is Some(format) &&
  @decode.text(format) == Ok("iceberg")
}

///|
/// Data projection used by the Node binding. The returned JSON holds no
/// installed Root, admission handle or execution authority.
pub fn ClientProjectLocalFiles::json(self : Self) -> String {
  let tables = self.csv_tables.map(table => {
    let view = table.view
    let projected : Json = {
      "resource": Json::string(view.resource),
      "resource_kind": Json::string(view.resource_kind),
      "schema_wire": Json::string(view.schema_wire),
      "schema_cid": Json::string(view.schema_cid),
      "facts_wire": Json::string(view.facts_wire.unwrap()),
    }
    let entry : Json = {
      "path": Json::string(table.path),
      "column_names": Json::array(table.column_names.map(Json::string)),
      "integer_columns": Json::array(table.integer_columns.map(Json::boolean)),
      "key": Json::array(table.keys.map(Json::string)),
      "view": projected,
    }
    entry
  })
  let original : Json = {
    "root": Json::string(self.root),
    "content_version": Json::boolean(self.content_version),
    "csv_tables": Json::array(tables),
  }
  original.stringify()
}
