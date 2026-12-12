///|
pub struct ClientProjectSalesforceMockEntry {
  connection : String
  publication_path : String
  resources : Array[String]
  priv aliases : Array[(String, String)]?
}

///|
struct ClientProjectSalesforceMockAliases {
  names : Map[String, Unit]
}

///|
const SALESFORCE_MOCK_CATALOG_ITEMS : Int32 = 128

///|
pub fn new_client_project_salesforce_mock_aliases(
  connections : ClientProjectConnections,
) -> Result[ClientProjectSalesforceMockAliases, Unit] {
  guard connections.count() > 0 &&
    connections.count() <= SALESFORCE_MOCK_CATALOG_ITEMS else {
    return Err(())
  }
  Ok({ names: Map([]), })
}

///|
fn salesforce_mock_catalog_text(value : @decode.Cursor) -> String? {
  guard project_configuration_text(value) is Some(text) &&
    @scalar.admit_utf8_length(text, 4096) is Ok(_) else {
    return None
  }
  Some(text)
}

///|
fn salesforce_mock_catalog_aliases(
  value : @decode.Cursor?,
) -> Result[Array[(String, String)]?, Unit] {
  guard value is Some(value) && !@decode.is_null(value) else { return Ok(None) }
  guard @decode.array_length(value) is Some(count) &&
    count <= SALESFORCE_MOCK_CATALOG_ITEMS else {
    return Err(())
  }
  let aliases = []
  for index in 0..<count {
    guard @decode.element_at(value, index) is Some(item) &&
      @decode.closed_object(item, ["name", "resource"]) is Ok(item) &&
      @decode.lookup(item, "name").bind(salesforce_mock_catalog_text)
      is Some(name) &&
      @decode.lookup(item, "resource").bind(salesforce_mock_catalog_text)
      is Some(resource) else {
      return Err(())
    }
    aliases.push((name, resource))
  }
  Ok(Some(aliases))
}

///|
/// Read only the selected original connection span. The Host owns installation,
/// path resolution, and publication reads.
pub fn ClientProjectConnections::salesforce_mock(
  self : Self,
  index : Int32,
) -> Result[ClientProjectSalesforceMockEntry, Unit] {
  guard self.at(index) is Some((connection, "salesforce", wire)) &&
    @scalar.admit_utf8_length(connection, 4096) is Ok(_) &&
    project_metadata_cursor(@utf8.encode(wire)) is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "connector", "publicationPath", "resources", "query_aliases",
    ])
    is Ok(entry) &&
    @decode.lookup(entry, "publicationPath").bind(salesforce_mock_catalog_text)
    is Some(publication_path) &&
    @decode.lookup(entry, "resources") is Some(items) &&
    @decode.array_length(items) is Some(count) &&
    count > 0 &&
    count <= SALESFORCE_MOCK_CATALOG_ITEMS else {
    return Err(())
  }
  let resources = []
  let seen : Map[String, Unit] = Map([])
  for index in 0..<count {
    guard @decode.element_at(items, index).bind(salesforce_mock_catalog_text)
      is Some(resource) &&
      !seen.contains(resource) else {
      return Err(())
    }
    seen[resource] = ()
    resources.push(resource)
  }
  salesforce_mock_catalog_aliases(@decode.lookup(entry, "query_aliases")).map(aliases => {
    connection,
    publication_path,
    resources,
    aliases,
  })
}

///|
/// Select only names in the same admitted publication. Defaults follow its
/// view order, and each alias is unique across the project's publications.
pub fn ClientProjectSalesforceMockAliases::select(
  self : Self,
  entry : ClientProjectSalesforceMockEntry,
  declaration : @row_host.RowDeclaration,
) -> Result[Array[(String, String)], Unit] {
  guard declaration.connector_id == entry.connection &&
    !declaration.views.is_empty() else {
    return Err(())
  }
  let resources : Map[String, Unit] = Map([])
  for view in declaration.views {
    resources[view.resource] = ()
  }
  let aliases = match entry.aliases {
    Some(aliases) => aliases
    None => declaration.views.map(view => (view.resource, view.resource))
  }
  guard aliases.length() <= SALESFORCE_MOCK_CATALOG_ITEMS else {
    return Err(())
  }
  let names : Map[String, Unit] = Map([])
  for binding in aliases {
    let (name, resource) = binding
    if !resources.contains(resource) ||
      self.names.contains(name) ||
      names.contains(name) ||
      name.is_empty() ||
      name.contains("\u{0000}") ||
      @scalar.admit_utf8_length(name, 4096) is Err(_) {
      return Err(())
    }
    names[name] = ()
  }
  for name, _ in names {
    self.names[name] = ()
  }
  Ok(aliases)
}
