///|
pub const CONNECTOR_PUBLICATION_PROFILE_MAX_BYTES : Int32 = 8 * 1024 * 1024

///|
pub const CONNECTOR_PUBLICATION_SITE_MAX_BYTES : Int32 = 1024 * 1024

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
  guard decode_connector_publication_input(
      wire,
      CONNECTOR_PUBLICATION_PROFILE_MAX_BYTES,
    )
    is Some(original) &&
    @decode.lookup_original_field(original, "version").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(version) else {
    return Err(invalid)
  }
  let found = if effect {
    @builtin.installed_effect_registration(version)
  } else {
    @builtin.installed_source_registration(version)
  }
  guard found is Some(registration) &&
    @http_sources.installed_http_source_registration(
      @http_sources.installed_http_source_profile_version(registration),
    )
    is Some(source) &&
    source.publication is Some(_) else {
    return Err(unsupported)
  }
  if effect {
    if @http_effects.installed_published_effect_mutation(registration)
      is Some(handler) {
      fields.append(handler.write_fields)
    } else {
      fields.push("writes")
    }
  } else {
    fields.push("limits")
    fields.push("queryAliases")
    if source.publication is Some(@local.Observed(_)) {
      fields.push("resources")
      fields.push("metadataResources")
      fields.append(source.publication_profile_fields)
    }
  }
  guard @decode.closed_object(original, fields) is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.nonempty_text_field(fields, "accountConfigurationWire")
    is Some(account_wire) &&
    @local.installed_http_source_absolute_path(fields, "siteProfilePath")
    is Some(site_path) &&
    @local.installed_http_source_absolute_path(fields, "publicationPath")
    is Some(publication_path) else {
    return Err(invalid)
  }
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
  priv profile : NativeLocalConnectorPublicationProfile
  priv principal : String
  priv account : @authorization.AdmittedAccountConfiguration
  priv plan : NativeLocalConnectorPublicationPlan
  priv site_wire : Bytes
}

///|
priv enum NativeLocalConnectorPublicationPlan {
  Static(
    @local.InstalledHttpSourcePublication,
    @rows.RowDeclaration,
    Array[@rows.RowMapping]?,
  )
  Observed(@local.InstalledHttpProfilePublication, @checked.CheckEnvironment?)
}

///|
/// Borrow the physical request and codec from the registered Source. An Effect
/// uses the declaration and command mappings selected by its profile.
pub fn NativeLocalConnectorPublicationProfile::prepare(
  self : Self,
  site_wire : Bytes,
  principal : String,
  environment_wire~ : Bytes = b"",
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
    source.reader.prepare() is Ok(reader) else {
    return Err(unsupported)
  }
  guard decode_connector_publication_input(
      site_wire,
      CONNECTOR_PUBLICATION_SITE_MAX_BYTES,
    )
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
  let plan : NativeLocalConnectorPublicationPlan = if source.publication
    is Some(@local.Observed(publish)) {
    guard @decode.open_object(site_document) is Ok(site_fields) else {
      return Err("InvalidInstalledPublicationSite")
    }
    let publication = match
      publish({
        connector_id: self.connector_id,
        principal,
        profile: self.original,
        effect: self.effect,
        site,
        site_fields,
      }) {
      Ok(publication) => publication
      Err(cause) => return Err(cause)
    }
    let environment = if self.effect {
      let body = @utf8.decode(environment_wire) catch {
        _ => return Err("InstalledEffectPublicationEnvironmentUnavailable")
      }
      let maximum = 4000000
      guard decode_connector_publication_input(environment_wire, maximum)
        .bind(value => {
          @decode.lookup_original_field(value, "evidence_bundle_cid")
        })
        .bind(value => @decode.text(value).to_option())
        is Some(evidence) &&
        admit_native_local_check_environment(
          body.trim_end().to_owned(),
          evidence,
        )
        is Some(environment) else {
        return Err("InstalledEffectPublicationEnvironmentUnavailable")
      }
      Some(environment)
    } else {
      None
    }
    Observed(publication, environment)
  } else {
    guard source.publication is Some(@local.Static(publish)) else {
      return Err(unsupported)
    }
    let publication = match
      publish(self.connector_id, site.origin, site_document) {
      Ok(publication) => publication
      Err(cause) => return Err(cause)
    }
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
    Static(publication, declaration, mappings)
  }
  Ok({ site, profile: self, principal, account, plan, site_wire, })
}

///|
pub fn NativeLocalConnectorPublicationProfile::needs_check_environment(
  self : Self,
) -> Bool {
  self.effect &&
  @http_sources.installed_http_source_registration(
    @http_sources.installed_http_source_profile_version(self.registration),
  )
  is Some({ publication: Some(@local.Observed(_)), .. })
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
  send : async (
    @connector_io.Request,
    @local.InstalledHttpProfilePublicationOccurrence,
    Int32,
    String,
    @local.InstalledHttpSourceCommandCredential?,
  ) -> Result[@connector_io.Receipt, Failure]
  occurrence : () -> Result[
    @local.InstalledHttpProfilePublicationOccurrence,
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
  let (connection, revision, reads, limit, command) = match self.plan {
    Static(publication, _, _) =>
      (
        publication.connection,
        publication.revision,
        FixedArray::from_array([
          @local.InstalledHttpProfilePublicationRead::{
            resource: publication.resource,
            request: publication.request,
          },
        ]),
        publication.request.max_response_bytes.to_int64(),
        None,
      )
    Observed(publication, _) =>
      (
        publication.connection,
        publication.revision,
        publication.reads,
        publication.max_retained_response_bytes,
        publication.command,
      )
  }
  let refusal = () => (ports.refusal)("ExecutionAuthorizationDenied")
  @source_publication.publish_http_source(
    {
      authorize: () => {
        for read in reads {
          match
            @authorization.evaluate_account(self.account, {
              principal: self.principal,
              connection,
              resource: read.resource,
              operation: "read",
            }) {
            Allow(_) => ()
            _ => return Ok(None)
          }
        }
        (ports.occurrence)().map(occurrence => Some(occurrence))
      },
      send: occurrence => {
        let mut remaining = limit
        let receipts = []
        for index, read in reads {
          if (ports.current)(self.profile.account_wire) is Err(cause) {
            return Err(cause)
          }
          guard remaining > 0L else {
            return Err((ports.refusal)("ConnectorPublicationResponseLimit"))
          }
          let maximum = Int64::min(
            remaining,
            read.request.max_response_bytes.to_int64(),
          ).to_int()
          let request = { ..read.request, max_response_bytes: maximum, }
          match (ports.send)(request, occurrence, index, revision, command) {
            Ok(receipt) => {
              guard receipt.response.body.length() <= maximum else {
                return Err((ports.refusal)("ConnectorPublicationResponseLimit"))
              }
              remaining -= receipt.response.body.length().to_int64()
              receipts.push(receipt)
            }
            Err(cause) => return Err(cause)
          }
        }
        Ok((occurrence, FixedArray::from_array(receipts)))
      },
      observe: observed => {
        let (occurrence, receipts) = observed
        self.observe_publication(occurrence, receipts).map_err(ports.refusal)
      },
      save: (_, observation) => {
        match (ports.current)(self.profile.account_wire) {
          Err(cause) => Err(cause)
          Ok(_) =>
            (ports.save)(self.profile.publication_path, observation.original).map(_ => {
                observation.document
              },
            )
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
  let issuer : Ref[@credential_resource.NativeSourceReadCredentialIssuer?] = Ref(
    None,
  )
  let return_http = () => cleanup.close()
  self.publish({
    occurrence: () => {
      guard physical.crypto.random_bytes(32) is Ok(nonce) else {
        return Err((physical.refusal)("InstalledSourcePublicationUnavailable"))
      }
      let invocation = http_source_binding_cid([
        "actql-connector-publication-exchange/0.1",
        physical.runtime_cid,
        @sha.hex(self.profile.original_wire),
        @sha.hex(self.site_wire),
        @sha.hex(nonce),
      ])
      Ok({
        run_invocation_cid: invocation,
        dispatch_request_cid: http_source_binding_cid([
          invocation, "publication",
        ]),
        occurrence: "publish-" + @sha.hex(nonce),
      })
    },
    send: (request, occurrence, ordinal, revision, command) => {
      self.send_metadata(
        request, occurrence, ordinal, revision, command, physical, cleanup, issuer,
      )
    },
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
fn NativeLocalPreparedConnectorPublication::observe_publication(
  self : Self,
  occurrence : @local.InstalledHttpProfilePublicationOccurrence,
  receipts : FixedArray[@connector_io.Receipt],
) -> Result[@local.InstalledHttpSourcePublicationObservation, String] {
  match self.plan {
    Static(publication, declaration, mappings) =>
      (publication.observe)(declaration.catalog_cid, receipts[0].response).map(observation => {
        guard mappings is Some(mappings) &&
          observation.document is Object(fields) else {
          return observation
        }
        let output = fields.copy()
        output["mappings"] = @http_effects.published_http_create_mappings(
          declaration.connector_id,
          mappings,
        )
        { ..observation, document: Json::object(output), }
      })
    Observed(publication, base) =>
      (publication.observe)(occurrence, receipts).bind(generation => {
        let cid = match base {
          None => None
          Some(base) => {
            guard native_local_effect_publication_environment_cid(
                base,
                generation.declaration,
                generation.mappings,
              )
              is Some(cid) else {
              return Err("InstalledEffectPublicationEnvironmentUnavailable")
            }
            Some(cid)
          }
        }
        (generation.seal)(cid)
      })
  }
}

///|
fn native_local_effect_publication_environment_cid(
  base : @checked.CheckEnvironment,
  declaration : @rows.RowDeclaration,
  mappings : Array[String],
) -> String? {
  native_local_file_check_environment(base, [], None, linked=[
    (declaration, mappings),
  ])
  .to_option()
  .map(environment => {
    @environment.cid(@checked.checking_environment_wire(environment))
  })
}
