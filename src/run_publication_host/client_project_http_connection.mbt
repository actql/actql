///|
pub(all) enum ClientProjectTokenReference {
  Environment(String)
  File(String)
}

///|
/// A Project alias and its input references. The installed Site supplies the
/// physical connection name, current Account and signing authority.
pub struct ClientProjectHttpConnection {
  connection_alias : String
  origin : String
  ca_path : String?
  token : ClientProjectTokenReference
}

///|
#derive(Eq, Debug)
pub(all) enum ClientProjectHttpConnectionRefusal {
  Required
  Unexpected
  Invalid
  Capacity
}

///|
#derive(Eq, Debug)
pub(all) struct ClientProjectHttpConnectionIssue {
  path : String
  reason : ClientProjectHttpConnectionRefusal
}

///|
priv suberror ClientProjectHttpConnectionStop {
  ClientProjectHttpConnectionStop(ClientProjectHttpConnectionIssue)
}

///|
fn reject_project_http_connection(
  path : String,
  reason : ClientProjectHttpConnectionRefusal,
) -> Unit raise ClientProjectHttpConnectionStop {
  raise ClientProjectHttpConnectionStop({ path, reason, })
}

///|
fn project_http_fields(
  value : @decode.Cursor,
  keys : Array[String],
  path : String,
) -> @decode.ObjectView raise ClientProjectHttpConnectionStop {
  let names = @decode.object_field_names(value).unwrap_or_else(() => {
    raise ClientProjectHttpConnectionStop({ path, reason: Invalid, })
  })
  for name in names {
    if !keys.contains(name) {
      reject_project_http_connection(path + "." + name, Unexpected)
    }
  }
  @decode.open_object(value).unwrap_or_else(() => {
    raise ClientProjectHttpConnectionStop({ path, reason: Invalid, })
  })
}

///|
fn project_http_member(
  object : @decode.ObjectView,
  name : String,
  parent : String,
) -> @decode.Cursor raise ClientProjectHttpConnectionStop {
  @decode.lookup(object, name).unwrap_or_else(() => {
    raise ClientProjectHttpConnectionStop({
      path: parent + "." + name,
      reason: Required,
    })
  })
}

///|
fn project_http_text(
  value : @decode.Cursor,
  path : String,
) -> String raise ClientProjectHttpConnectionStop {
  guard @decode.text(value) is Ok(text) &&
    !text.is_empty() &&
    !text.contains("\u{0000}") else {
    raise ClientProjectHttpConnectionStop({ path, reason: Invalid, })
  }
  text
}

///|
fn project_http_token(
  object : @decode.ObjectView,
  parent : String,
  directory : String,
) -> ClientProjectTokenReference raise ClientProjectHttpConnectionStop {
  let path = parent + ".credentials"
  let credentials = project_http_fields(
    project_http_member(object, "credentials", parent),
    ["token"],
    path,
  )
  let token = project_http_fields(
    project_http_member(credentials, "token", path),
    ["env", "path"],
    path + ".token",
  )
  match (@decode.lookup(token, "env"), @decode.lookup(token, "path")) {
    (Some(value), None) => {
      let path = path + ".token.env"
      let name = project_http_text(value, path)
      if !@credential.installed_credential_environment_name(name) {
        reject_project_http_connection(path, Invalid)
      }
      Environment(name)
    }
    (None, Some(value)) =>
      File(project_http_path(value, path + ".token.path", directory))
    _ =>
      raise ClientProjectHttpConnectionStop({
        path: path + ".token",
        reason: Invalid,
      })
  }
}

///|
fn project_http_path(
  value : @decode.Cursor,
  path : String,
  directory : String,
) -> String raise ClientProjectHttpConnectionStop {
  resolve_client_project_path(directory, project_http_text(value, path)).unwrap_or_else(() => {
      raise ClientProjectHttpConnectionStop({ path, reason: Invalid, })
    },
  )
}

///|
/// Parse the exact admitted entry into references before Site construction.
/// No environment, file, signer or transport is accessed here.
pub fn[E] ClientProjectConnections::funded_http_connection(
  self : Self,
  index : Int32,
  origin_policy : @http.RestHttpsOriginPolicy,
  directory : String,
  grow : (@execution.PreparationRepresentationUnits) -> Result[Unit, E],
  invalid : (ClientProjectHttpConnectionIssue) -> E,
) -> Result[ClientProjectHttpConnection, E] {
  guard self.at(index) is Some((connection_alias, _, wire)) else {
    return Err(invalid({ path: "connections", reason: Required, }))
  }
  let path = "connections." + connection_alias
  guard client_project_connections_admission_construction_inventory(wire)
    is Some(inventory) else {
    return Err(invalid({ path, reason: Capacity, }))
  }
  guard @execution.compose_preparation_representation([
      inventory,
      {
        record_headers: 2L,
        reference_slots: 2L,
        scalar_words: 0L,
        owned_utf16_units: 2L * (directory.length().to_int64() + 1L),
        owned_wire_bytes: 0L,
      },
    ])
    is Some(inventory) else {
    return Err(invalid({ path, reason: Capacity, }))
  }
  grow(inventory).bind(_ => {
    try {
      let value = project_metadata_cursor(@utf8.encode(wire)).unwrap_or_else(() => {
        raise ClientProjectHttpConnectionStop({ path, reason: Invalid, })
      })
      let object = project_http_fields(
        value,
        ["connector", "api_origin", "ca_path", "credentials"],
        path,
      )
      let origin_path = path + ".api_origin"
      let configured_origin = @decode.lookup(object, "api_origin").map(value => {
        project_http_text(value, origin_path)
      })
      guard origin_policy.select(configured_origin) is Some(origin) else {
        raise ClientProjectHttpConnectionStop({
          path: origin_path,
          reason: if configured_origin is None && origin_policy is Configured {
            Required
          } else {
            Invalid
          },
        })
      }
      let ca_path = @decode.lookup(object, "ca_path").map(value => {
        project_http_path(value, path + ".ca_path", directory)
      })
      let token = project_http_token(object, path, directory)
      Ok({ connection_alias, origin, ca_path, token, })
    } catch {
      ClientProjectHttpConnectionStop(issue) => Err(invalid(issue))
    }
  })
}
