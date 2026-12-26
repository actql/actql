///|
pub struct NativeLocalConnectorPublicationProfile {
  registration : String
  connector_id : String
  site_path : String
  publication_path : String
  account_wire : String
  priv effect : Bool
  priv original : @decode.Cursor
  priv original_wire : Bytes
}

///|
/// Admit the supplied configuration before the physical ports see any Site
/// path or Account. Registration comes from the same profiles used to adopt.
pub fn read_native_local_connector_publication_profile(
  wire : Bytes,
  effect : Bool,
) -> Result[NativeLocalConnectorPublicationProfile, String] {
  let invalid = if effect {
    "InvalidInstalledEffectProfile"
  } else {
    "InvalidInstalledSourceProfile"
  }
  let unsupported = if effect {
    "InstalledEffectPublicationUnsupported"
  } else {
    "InstalledSourcePublicationUnsupported"
  }
  let fields = [
    "version", "connectorId", "accountConfigurationWire", "publicationPath", "siteProfilePath",
  ]
  if effect {
    fields.push("writes")
  } else {
    fields.push("limits")
    fields.push("queryAliases")
  }
  guard decode_connector_publication_input(wire, 8 * 1024 * 1024)
    is Some(original) &&
    @decode.closed_object(original, fields) is Ok(fields) &&
    @decode.nonempty_text_field(fields, "version") is Some(version) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.nonempty_text_field(fields, "accountConfigurationWire")
    is Some(account_wire) &&
    @local.installed_http_source_absolute_path(fields, "siteProfilePath")
    is Some(site_path) &&
    @local.installed_http_source_absolute_path(fields, "publicationPath")
    is Some(publication_path) else {
    return Err(invalid)
  }
  let found = if effect {
    @builtin.installed_effect_registration(version)
  } else {
    @builtin.installed_source_registration(version)
  }
  guard found is Some(registration) else { return Err(unsupported) }
  Ok({
    registration,
    connector_id,
    site_path,
    publication_path,
    account_wire,
    effect,
    original,
    original_wire: wire,
  })
}

///|
fn decode_connector_publication_input(
  wire : Bytes,
  max_bytes : Int32,
) -> @decode.Cursor? {
  let max_nodes = 8192
  let max_depth = 32
  guard @source.parse_json_bytes_preserving(wire, {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    })
    is Ok(document) else {
    return None
  }
  @decode.admit(document, {
    max_nodes,
    max_depth,
    max_string_bytes: max_bytes,
    max_total_string_bytes: max_bytes,
  }).to_option()
}

///|
pub struct NativeLocalPreparedConnectorPublication {
  site : @local.InstalledHttpSourceSite
  publication : @local.InstalledHttpSourcePublication
  declaration : @rows.RowDeclaration
  priv profile : NativeLocalConnectorPublicationProfile
  priv principal : String
  priv account : @authorization.AdmittedAccountConfiguration
  priv mappings : Array[@rows.RowMapping]?
  priv site_wire : Bytes
}

///|
/// Borrow the physical request and codec from the registered Source. An Effect
/// uses the same declaration and the Create handler selected by its profile.
pub fn NativeLocalConnectorPublicationProfile::prepare(
  self : Self,
  site_wire : Bytes,
  principal : String,
) -> Result[NativeLocalPreparedConnectorPublication, String] {
  let unsupported = if self.effect {
    "InstalledEffectPublicationUnsupported"
  } else {
    "InstalledSourcePublicationUnsupported"
  }
  guard @http_sources.installed_http_source_registration(
      @http_sources.installed_http_source_profile_version(self.registration),
    )
    is Some(source) &&
    source.publication is Some(publish) &&
    source.reader.prepare() is Ok(reader) else {
    return Err(unsupported)
  }
  guard decode_connector_publication_input(site_wire, 1024 * 1024)
    is Some(site_document) &&
    @local.admit_installed_http_source_site_with_fields(
      site_document,
      source.site_version,
      source.site_fields,
      origin=reader.origin,
    )
    is Ok(site) else {
    return Err("InvalidInstalledPublicationSite")
  }
  guard @authorization.admit_account_configuration_json(self.account_wire)
    is Ok(account) else {
    return Err("InvalidInstalledPublicationAccount")
  }
  publish(self.connector_id, site.origin, site_document).bind(publication => {
    guard @rows.restore_relation_row_declaration(
        self.connector_id,
        self.registration,
        publication.revision,
        publication.views,
        None,
      )
      is Ok(declaration) else {
      return Err("InstalledSourcePublicationUnavailable")
    }
    let mappings = if self.effect {
      guard @http_effects.installed_create_registration(self.registration)
        is Some(effect) &&
        effect.site_version == source.site_version &&
        effect.site_fields == source.site_fields else {
        return Err("RowSourceMappingInvalidSpecification")
      }
      match
        @http_effects.publish_installed_http_create_mappings(
          self.registration,
          self.original,
          declaration,
        ) {
        Ok(mappings) => Some(mappings)
        Err(NotWritable) => return Err("RowSourceMappingNotWritable")
        Err(_) => return Err("RowSourceMappingInvalidSpecification")
      }
    } else {
      None
    }
    Ok({
      site,
      publication,
      declaration,
      profile: self,
      principal,
      account,
      mappings,
      site_wire,
    })
  })
}

///|
pub fn NativeLocalPreparedConnectorPublication::account_wire(
  self : Self,
) -> String {
  self.profile.account_wire
}

///|
pub fn NativeLocalPreparedConnectorPublication::originals_current(
  self : Self,
  profile : Bytes,
  site : Bytes,
) -> Bool {
  profile == self.profile.original_wire && site == self.site_wire
}

///|
priv struct NativeLocalConnectorPublicationPorts[Failure] {
  send : async (@local.InstalledHttpSourceSite, @connector_io.Request) -> Result[
    @connector_io.Response,
    Failure,
  ]
  current : async (String) -> Result[Unit, Failure]
  save : async (String, Bytes) -> Result[Unit, Failure]
  close : async () -> Result[Unit, Failure]
  retain : async (Failure) -> Result[Failure, Failure]
  refusal : (String) -> Failure
}

///|
async fn[Failure] NativeLocalPreparedConnectorPublication::publish(
  self : Self,
  ports : NativeLocalConnectorPublicationPorts[Failure],
) -> Result[Json, Failure] {
  let publication = self.publication
  let refusal = () => (ports.refusal)("ExecutionAuthorizationDenied")
  @source_publication.publish_http_source(
    {
      authorize: () => {
        match
          @authorization.evaluate_account(self.account, {
            principal: self.principal,
            connection: publication.connection,
            resource: publication.resource,
            operation: "read",
          }) {
          Allow(_) => Ok(Some(()))
          _ => Ok(None)
        }
      },
      send: _ => {
        match (ports.current)(self.profile.account_wire) {
          Ok(_) => (ports.send)(self.site, publication.request)
          Err(cause) => Err(cause)
        }
      },
      observe: response => {
        (publication.observe)(self.declaration.catalog_cid, response).map_err(
          ports.refusal,
        )
      },
      save: (_, observation) => {
        match (ports.current)(self.profile.account_wire) {
          Err(cause) => Err(cause)
          Ok(_) => {
            let document = self.document(observation.document)
            (ports.save)(self.profile.publication_path, observation.original).map(_ =>
                document,
            )
          }
        }
      },
      close: ports.close,
      retain: ports.retain,
    },
    refusal,
    (cause, _) => cause,
  )
}

///|
pub async fn[PhysicalIssue, Failure] NativeLocalPreparedConnectorPublication::publish_http(
  self : Self,
  physical : NativeLocalConnectorPublicationHttp[PhysicalIssue, Failure],
  current : async (String) -> Result[Unit, Failure],
  write : async (String, Bytes) -> Result[Unit, Failure],
  close : async () -> Result[Unit, Failure],
  retain : async (Failure, () -> Bool) -> Result[Failure, Failure],
) -> Result[Json, Failure] {
  let cleanup = NativeLocalHttpSourceCleanup::new()
  let return_http = () => cleanup.close()
  self.publish({
    send: (_, request) => self.send_metadata(request, physical, cleanup),
    current,
    save: write,
    close: () => {
      if return_http() {
        close()
      } else {
        Err((physical.refusal)("ConnectorPublicationCleanupPending"))
      }
    },
    retain: issue => retain(issue, return_http),
    refusal: physical.refusal,
  })
}

///|
fn NativeLocalPreparedConnectorPublication::document(
  self : Self,
  original : Json,
) -> Json {
  guard self.mappings is Some(mappings) && original is Object(fields) else {
    return original
  }
  let output = fields.copy()
  output["mappings"] = @http_effects.published_http_create_mappings(
    self.declaration.connector_id,
    mappings,
  )
  Json::object(output)
}
