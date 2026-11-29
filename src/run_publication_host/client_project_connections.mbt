///|
/// Original public connection declarations, not installed Sources or grants.
/// Connector-specific readers still validate every selected entry's fields.
struct ClientProjectConnections {
  wire : String
  entries : Array[ClientProjectConnection]
}

///|
priv struct ClientProjectConnection {
  original : (String, String, String)
  local_file : ClientProjectLocalFileConnection
}

///|
/// The selected Local connection's authored file facts. This nominal
/// observation grants no Root, table, ResourceRef, or authority.
pub(all) enum ClientProjectLocalFileConnection {
  NotLocal
  InvalidRoot
  UnsupportedVersion
  LocalFile(String, Bool)
} derive(Eq, Debug)

///|
fn client_project_local_file_connection(
  entry : @decode.ObjectView,
  connector : String,
) -> ClientProjectLocalFileConnection {
  if connector != "local" {
    return NotLocal
  }
  guard @decode.lookup(entry, "root") is Some(root) &&
    @decode.is_text(root) &&
    project_configuration_text(root) is Some(root) &&
    @scalar.admit_utf8_length(root, 4096) is Ok(_) else {
    return InvalidRoot
  }
  match @decode.field(entry, "version") {
    Missing => LocalFile(root, false)
    Present(value) if @decode.is_text(value) &&
      @decode.text(value) == Ok("content") => LocalFile(root, true)
    _ => UnsupportedVersion
  }
}

///|
/// Keep exact UTF-8 value spans from the same bounded original parse. No JSON
/// reserialization, canonical identity or secret resolution occurs here.
pub fn admit_client_project_connections(
  wire : String,
) -> Result[ClientProjectConnections, ClientProjectBindingsIssue] {
  let bytes = @utf8.encode(wire)
  let cursor = match project_metadata_cursor(bytes) {
    Ok(value) => value
    Err(_) => return Err(InvalidBindings)
  }
  let object = match @decode.closed_object(cursor, ["version", "connections"]) {
    Ok(value) => value
    Err(_) => return Err(InvalidBindings)
  }
  guard @decode.lookup(object, "version") is Some(version) &&
    @decode.text(version) == Ok("actql-connectors/0.1") &&
    @decode.lookup(object, "connections") is Some(connections) &&
    @decode.object_length(connections) is Some(count) else {
    return Err(InvalidBindings)
  }
  let entries : Array[ClientProjectConnection] = []
  for index in 0..<count {
    guard @decode.field_at(connections, index) is Some((name, value)) &&
      !name.is_empty() &&
      !name.contains("\u{0000}") &&
      @decode.open_object(value) is Ok(entry) &&
      @decode.lookup(entry, "connector") is Some(connector) &&
      project_configuration_text(connector) is Some(connector) else {
      return Err(InvalidBindings)
    }
    let span = @decode.cursor_span(value)
    if span.start_byte < 0 ||
      span.end_byte < span.start_byte ||
      span.end_byte > bytes.length() {
      return Err(InvalidBindings)
    }
    let original = @utf8.decode(bytes[span.start_byte:span.end_byte]) catch {
      _ => return Err(InvalidBindings)
    }
    let local_file = client_project_local_file_connection(entry, connector)
    entries.push({ original: (name, connector, original), local_file, })
  }
  Ok({ wire, entries, })
}

///|
pub fn ClientProjectConnections::original_wire(self : Self) -> String {
  self.wire
}

///|
pub fn ClientProjectConnections::count(self : Self) -> Int {
  self.entries.length()
}

///|
/// Out-of-range is absence, not selection of another alias or a default.
pub fn ClientProjectConnections::at(
  self : Self,
  index : Int,
) -> (String, String, String)? {
  self.entries.get(index).map(entry => entry.original)
}

///|
/// Project the selected occurrence as observed by the original parser. A
/// non-Local entry or an out-of-range ordinal cannot select another entry.
pub fn ClientProjectConnections::local_file_at(
  self : Self,
  index : Int,
) -> ClientProjectLocalFileConnection {
  self.entries.get(index).map(entry => entry.local_file).unwrap_or(NotLocal)
}
