///|
pub(all) struct NativeLocalHttpSourceSelectedDocument {
  path : String
  bytes : Bytes
}

///|
pub struct NativeLocalHttpSourceOriginal {
  principal : String
  site : @local.InstalledHttpSourceSite
  registration : String
  revision : String
  max_secret_bytes : Int32
  max_ca_bytes : Int64?
  priv budget : NativeLocalHttpSourceBudget
  priv metadata_resources : Map[String, String]
  definition : @local.InstalledHttpSourceDefinition
  describe : NativeLocalSiteProfile
  credential_capacity : @execution.ExecutionCapacity
  command : @local.InstalledHttpSourceCommandCredential?
  key_pair : @local.InstalledHttpSourceKeyPair?
  discovery : @local.InstalledDiscoveryQueryDefinition?
  discovery_files : FixedArray[NativeLocalHttpSourceSelectedDocument]
  priv published_catalog_cid : String
  priv resource_operations : Map[
    String,
    FixedArray[@local.InstalledHttpSourceOperation],
  ]
  priv reference : @local.InstalledHttpSourceReference?
  priv listing_resource : String?
  priv keyed_content : @local.InstalledHttpKeyedContent?
  priv collection : @source_publication.AdoptedPublishedStoreCommand?
  priv project_signer : NativeLocalProjectSourceSigner?
  priv selected_site_file : NativeLocalSelectedFile?
  priv keyless_resource : String?
}

///|
priv struct NativeLocalHttpSourceOperation {
  name : String
  request : (String) -> @credential_resource.NativeCredentialOperation
  route : @local.InstalledHttpSourceRoute
  metadata : @local.InstalledHttpSourceMetadataAuthorization
}

///|
/// The connector supplies its checked request and page projection. A trusted
/// physical installer supplies only the adopted key, Journal and transport.
pub fn[PhysicalIssue] NativeLocalHttpSourceOriginal::site_source(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  issuer : @credential_resource.NativeSourceReadCredentialIssuer,
  credential_material : @credential_resource.NativeCredentialMaterial,
  transport : () -> NativeLocalHttpSourceTransport[PhysicalIssue],
  yield_turn : async () -> Bool noraise,
  site_current~ : () -> Bool,
  retain_discovery~ : ((NativeLocalHttpDiscoverySite) -> Unit)? = None,
  retain_cleanup~ : (() -> Bool) -> Unit = _ => (),
) -> Result[NativeLocalSiteSources, NativeLocalAdoptionIssue] {
  guard runtime.runtime_bundle_cid() is Ok(runtime_bundle_cid) &&
    issuer.authority.issuer_authority == self.site.credential.issuer &&
    issuer.authority.key_id == self.site.credential.signing_key else {
    return Err(CustodyLost)
  }
  let selected_site_current = self.selected_site_file.map(file => {
    () => site_current() && journal.http_source_site_file_current(file)
  })
  let views = self.definition.declaration.views
  let operations = if self.definition.operations.is_empty() &&
    !views.is_empty() &&
    self.resource_operations.length() == views.length() &&
    views.all(view => self.resource_operations.contains(view.resource)) {
    []
  } else {
    match
      self.bind_operations(self.definition.operations, credential_material) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  let resource_operations = Map([])
  for resource, overrides in self.resource_operations {
    let prepared = match self.bind_operations(overrides, credential_material) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    resource_operations[resource] = prepared
  }
  let reference = self.reference.map(original => {
    let issuer = @values.bind_reference_issuer(
      (contract, wire) => {
        contract.shape is ResourceRef(resource_kind~) &&
        resource_kind == original.kind &&
        wire == original.wire
      },
      _ => site_current(),
    )
    (issuer, original)
  })
  let dynamic_reference = self.keyed_content.map(keyed => {
    @values.bind_scoped_resource_reference_issuer(keyed.reference_scope, _ => {
      site_current()
    })
  })
  let file_listing = match (self.listing_resource, dynamic_reference) {
    (Some(resource), Some(issuer)) =>
      Some(
        (
          resource,
          @local.InstalledHttpFileListingReceiver::{
            issuer,
            monotonic_ms: native_file_monotonic_now,
          },
        ),
      )
    _ => None
  }
  let source = prepare_native_local_http_site_source(
    self.describe,
    self.budget.bounds,
    (input, selected) => {
      let invocation_cid = http_source_invocation_cid(input)
      let access = input.http_access()
      let selection = @local.installed_http_source_read_selection(
        selected,
        input.source,
        invocation_cid,
        reference~,
      )
      let reader : @local.InstalledHttpSourceReader[
        @local.InstalledHttpSourceCodecIssue,
      ] = match self.definition.reader {
        Pages(prepare) =>
          match prepare(selection) {
            Ok(codec) => Pages(codec)
            Err(issue) =>
              return Err(Some(installed_http_source_codec_failure(issue)))
          }
        AsyncQuery(prepare) => {
          let record = match
            prepare_original_http_async_query(input, invocation_cid) {
            Ok(record) => record
            Err(issue) => return Err(Some(issue))
          }
          match prepare(selection) {
            Err(issue) =>
              return Err(Some(installed_http_source_codec_failure(issue)))
            Ok((codec, capacity)) => AsyncQuery(codec, record, capacity)
          }
        }
      }
      let routes = []
      let resource = selection.target_resource()
      let selected_operations = resource
        .bind(name => resource_operations.get(name))
        .unwrap_or(operations)
      guard !selected_operations.is_empty() else {
        return Err(Some(HttpInvalidResponse))
      }
      for operation in selected_operations {
        let (path, route) = match operation.route {
          FixedPath(path, route) => (path, route)
          SelectedExactPath(paths) => {
            guard resource.bind(value => paths.get(value)) is Some(path) else {
              return Err(Some(HttpInvalidResponse))
            }
            (path, @connector_io.CredentialReadRoute::ExactPath)
          }
        }
        let metadata_resource = match operation.metadata {
          NoMetadataAuthorization => None
          ConfiguredMetadataResource =>
            self.metadata_resources.get(operation.name)
          SelectedMetadataResource => resource
        }
        guard operation.metadata is NoMetadataAuthorization ||
          metadata_resource is Some(_) else {
          return Err(Some(HttpInvalidResponse))
        }
        routes.push((operation, path, route, metadata_resource))
      }
      let reader = reader.map_response_capacity(quote => {
        (request, response) => {
          quote(request, response).bind(capacity => {
            match
              add_http_source_credential_capacity(
                capacity,
                self.credential_capacity,
              ) {
              Some(required) => Ok(required)
              None => Err(@local.ResponseCapacity)
            }
          })
        }
      })
      let physical = transport()
      let credential : Ref[NativeLocalHttpSourceToken?] = Ref(None)
      let exchanges = []
      let grants : Map[String, Ref[@credential_resource.NativeSourceReadGrant?]] = Map([],
      )
      for selected_route in routes {
        let (operation, path, route, metadata_resource) = selected_route
        let scope = self.read_scope(
          invocation_cid,
          runtime_bundle_cid,
          operation.name,
        )
        let original = (operation.request)(path)
        let grant = match grants.get(operation.name) {
          Some(value) => value
          None => {
            let value = Ref(None)
            grants[operation.name] = value
            value
          }
        }
        let exchange = prepare_native_local_http_source_exchange(
          journal,
          issuer,
          original,
          scope,
          route,
          // The Reader spends one shared allowance before every exchange,
          // including retries of the same request under this operation.
          self.budget.bounds.max_responses,
          access,
          selected_site_current~,
          grant_original=Some(grant),
          metadata=metadata_resource.map(resource => {
            resource,
            authority: self.describe.source_authority(),
          }),
          native_local_http_source_send(physical, scope, access, credential),
        )
        exchanges.push((original, route, exchange))
      }
      let for_request = (name, path) => {
        guard @connector_io.credential_request_target(path) is Some(target) else {
          return None
        }
        exchanges
        .iter()
        .find_first(entry => {
          let (operation, route, _) = entry
          operation.operation == name &&
          @connector_io.CredentialReadTarget::{ route, target, }.matches_path(
            operation.path,
          )
        })
      }
      Ok({
        reader,
        gzip: physical.gzip,
        bind_request: request => {
          guard for_request(request.operation, request.path)
            is Some((operation, _, _)) else {
            return None
          }
          let verb = match operation.verb {
            Get => @connector_io.Get
            Post => @connector_io.Post
            _ => return None
          }
          Some({
            operation: request.operation,
            verb,
            path: request.path,
            headers: [],
            response_headers: [],
            body: request.body,
            max_request_bytes: operation.max_request_bytes,
            max_response_bytes: self.budget.bounds.page.max_bytes,
          })
        },
        exchange: async fn(request, ordinal, enter, charge) noraise {
          guard for_request(request.operation, request.path)
            is Some((_, _, exchange)) else {
            return Err(InvalidSourceRequest)
          }
          observe_native_local_http_source_row(
            exchange, request, ordinal, enter, charge, credential,
          )
        },
        close: () => {
          guard (physical.close)() && reader.retire() else { return false }
          clear_native_local_http_source_token(credential)
          true
        },
        returned_credentials: () => {
          let returned : Set[String] = Set([])
          for (original, _, operation) in exchanges {
            if !returned.contains(original.operation) &&
              (operation.returned_grant)() is Some(grant) {
              returned.insert(original.operation)
              (input.read_scope.retain_returned_credential)(grant)
            }
          }
        },
        wait: delay => (physical.wait)(delay).map_err(issue => Wait(issue)),
        codec_failure: installed_http_source_codec_failure,
        exchange_failure: issue => issue.source_failure(physical.failure),
      })
    },
    yield_turn,
    describe_source=source => self.describe_source(source),
    keyless_resource?=self.keyless_resource,
    file_listing?,
    reference_issuer?=dynamic_reference,
  )
  let source = {
    ..source,
    collections: match self.collection {
      None => []
      Some(collection) => {
        guard collection.issue(site_current) is Some(issued) else {
          return Err(CustodyLost)
        }
        [issued]
      }
    },
  }
  if retain_discovery is Some(retain) && self.discovery is Some(discovery) {
    retain(
      self.discovery_site(
        journal,
        issuer,
        operations,
        transport,
        discovery,
        runtime_bundle_cid,
        retain_cleanup,
        selected_site_current~,
      ),
    )
  }
  match (self.keyed_content, dynamic_reference) {
    (Some(definition), Some(reference)) =>
      Ok({
        ..source,
        read_keyed: self.keyed_content_reader(
          definition,
          reference,
          journal,
          issuer,
          credential_material,
          runtime_bundle_cid,
          transport,
          yield_turn,
          selected_site_current~,
        ),
      })
    _ => Ok(source)
  }
}

///|
fn NativeLocalHttpSourceOriginal::bind_operations(
  self : Self,
  declared_operations : FixedArray[@local.InstalledHttpSourceOperation],
  credential_material : @credential_resource.NativeCredentialMaterial,
) -> Result[Array[NativeLocalHttpSourceOperation], NativeLocalAdoptionIssue] {
  let operations : Array[NativeLocalHttpSourceOperation] = []
  let declarations : Map[String, Array[@local.InstalledHttpSourceOperation]] = Map([],
  )
  let (credential_header, _) = self.definition.authentication.header()
  guard !declared_operations.is_empty() else {
    return Err(HttpSourceConfiguration(Profile))
  }
  for declared in declared_operations {
    guard !declared.name.is_empty() &&
      declared.name.length() <= 512 &&
      admissible_http_source_route(declared.route) else {
      return Err(HttpSourceConfiguration(Profile))
    }
    let prior = declarations.get(declared.name).unwrap_or([])
    if prior.any(original => {
        self.definition.reader is Pages(_) ||
        !disjoint_installed_http_query_routes(original, declared)
      }) {
      return Err(HttpSourceConfiguration(Profile))
    }
    let (verb, max_request_bytes) = match declared.verb {
      Get => (@http.NativeHttpMethod::Get, 0)
      JsonPost if self.budget.max_request_bytes > 0 &&
        self.budget.max_request_bytes <=
        @connector_io.CREDENTIAL_MAX_REQUEST_BYTES =>
        (@http.NativeHttpMethod::Post, self.budget.max_request_bytes)
      JsonPost => return Err(HttpSourceConfiguration(Limits))
    }
    let response_names = declared.response_headers.copy()
    if !response_names.contains("retry-after") {
      response_names.push("retry-after")
    }
    guard !declared.request_headers.any(header => header.0 == credential_header) &&
      @connector_io.credential_request_headers(declared.request_headers)
      is Ok(headers) &&
      @connector_io.credential_response_header_names(response_names)
      is Some(response_headers) else {
      return Err(HttpSourceConfiguration(Profile))
    }
    prior.push(declared)
    declarations[declared.name] = prior
    operations.push({
      name: declared.name,
      request: path => {
        resource_origin: self.site.origin,
        operation: declared.name,
        path,
        verb,
        max_request_bytes,
        request_headers: Some(headers),
        response_headers: Some(response_headers),
        credential: credential_material,
      },
      route: declared.route,
      metadata: declared.metadata,
    })
  }
  Ok(operations)
}

///|
fn disjoint_installed_http_query_routes(
  left : @local.InstalledHttpSourceOperation,
  right : @local.InstalledHttpSourceOperation,
) -> Bool {
  guard left.metadata is NoMetadataAuthorization &&
    right.metadata is NoMetadataAuthorization &&
    left.route is FixedPath(left_path, left_route) &&
    right.route is FixedPath(right_path, right_route) &&
    @connector_io.credential_request_target(left_path) is Some(left_path) &&
    @connector_io.credential_request_target(right_path) is Some(right_path) else {
    return false
  }
  !@connector_io.credential_read_routes_overlap(
    left_route, left_path, right_route, right_path,
  )
}

///|
fn admissible_http_source_route(
  route : @local.InstalledHttpSourceRoute,
) -> Bool {
  let exact = (path : String) => {
    !path.contains("?") &&
    @connector_io.credential_request_target(path) is Some(_)
  }
  match route {
    FixedPath(path, _) => exact(path)
    SelectedExactPath(paths) =>
      !paths.is_empty() &&
      paths.iter().all(entry => !entry.0.is_empty() && exact(entry.1))
  }
}

///|
fn http_source_invocation_cid(input : NativeLocalSiteReadRequest) -> String {
  http_source_binding_cid([
    "actql-row-source-acquisition/0.1",
    @publication.publication_contract_identity(input.definition),
    @host.client_request_scope_cid(input.identity),
    input.source,
    input.occurrence.index().to_string(),
  ])
}

///|
fn http_source_binding_cid(parts : Array[String]) -> String {
  "sha256:" +
  @sha.hex(
    @utf8.encode(
      Json::array(parts.map(value => Json::string(value))).stringify(),
    ),
  )
}

///|
fn NativeLocalHttpSourceOriginal::read_scope(
  self : Self,
  invocation_cid : String,
  runtime_bundle_cid : String,
  operation : String,
) -> @credential_resource.NativeCredentialScope {
  {
    principal: self.principal,
    namespace_id: self.site.credential.namespace_id,
    environment: self.site.credential.environment,
    site_key: self.site.credential.site_key,
    site_generation: self.site.credential.site_generation,
    runtime_bundle_cid,
    connector_registration: self.registration,
    connector_revision: self.revision,
    resource_origin: self.site.origin,
    operation,
    run_invocation_cid: invocation_cid,
    task_attempt: 1,
    dispatch_request_cid: http_source_binding_cid([
      "actql-row-source-acquisition-dispatch/0.1", invocation_cid, operation,
    ]),
  }
}

///|
type NativeLocalSourceFileSelector = (@local.InstalledHttpSourceProfile) -> Result[
  Array[String],
  @local.InstalledHttpSourceInstallationIssue,
]

///|
fn registered_local_source_file_selector(
  version : String,
) -> NativeLocalSourceFileSelector? {
  @http_sources.installed_http_source_registration(version).bind(registration => {
    registration.selected_files
  })
}

///|
// Only a registered Source can select an additional document. The roster and
// Root were chosen by the operator; a codec cannot add another path.
fn NativeLocalHttpsSiteSourceOriginal::additional_configuration_names(
  self : Self,
  source_path : String,
  names : Array[String],
  fund : (Int64, Int64) -> Bool,
  resolve~ : (String) -> NativeLocalSourceFileSelector? = registered_local_source_file_selector,
) -> Result[Array[String], NativeLocalAdoptionIssue] {
  let additional : Array[String] = []
  let prefix = source_path + "/"
  for site in self.sites {
    guard site.profile_version.bind(resolve) is Some(select) else { continue }
    let profile = native_local_operator_settings_cursor(
      Some(fund),
      site.profile_wire,
      max_input_bytes=65536,
    ) catch {
      NativeLocalOperatorSettingsIssue(
        "LocalCommandPreparationLayoutUnavailable",
      ) => return Err(ConfigurationLimit)
      _ => return Err(HttpSourceConfiguration(Profile))
    }
    let paths = match select(@local.installed_http_source_profile(profile)) {
      Ok(value) => value
      Err(issue) => return Err(HttpSourceConfiguration(issue))
    }
    for path in paths {
      guard path.strip_prefix(prefix) is Some(relative) else {
        return Err(HttpSourceConfiguration(Profile))
      }
      let name = relative.to_owned()
      guard local_adoption_name(name) &&
        names.contains(name) &&
        name != self.name &&
        !self.sites.any(original => original.site_file == name) else {
        return Err(HttpSourceConfiguration(Profile))
      }
      if !additional.contains(name) {
        additional.push(name)
      }
    }
  }
  Ok(additional)
}

///|
/// The same adopted document Read lends the catalog, configuration and
/// provider limits. The opener may bind trusted physical ports afterwards.
fn NativeLocalJournalCapture::prepare_http_source_in_original_read(
  self : Self,
  document : NativeLocalAdoptedHttpsSiteDocuments,
  adopted_environment : @checked.CheckEnvironment,
  bindings : NativeLocalPublishedEffectSites,
  adopted_relation_catalog : @rows.AdoptedRelationCatalogRead?,
  original_registry~ : @environment.ContractRegistry? = None,
  store_commands~ : @source_publication.PreparedAdoptedStoreCommands? = None,
) -> Result[NativeLocalHttpSourceOriginal, NativeLocalAdoptionIssue] {
  guard physical_equal(self, document.capture) &&
    self.opening is JournalAcquired(host) &&
    self.check_current_in_original_read() is Ok(_) else {
    return Err(CustodyLost)
  }
  let fund = (retained, execution) => {
    self.fund_saved_result_read_metadata(retained, execution)
  }
  let site = @utf8.decode(document.site) catch {
    _ => return Err(HttpSourceConfiguration(Site))
  }
  let profile_cursor = native_local_operator_settings_cursor(
    Some(fund),
    document.profile,
    max_input_bytes=65536,
  ) catch {
    NativeLocalOperatorSettingsIssue("LocalCommandPreparationLayoutUnavailable") =>
      return Err(ConfigurationLimit)
    _ => return Err(HttpSourceConfiguration(Profile))
  }
  let site_cursor = native_local_operator_settings_cursor(
    Some(fund),
    site,
    max_input_bytes=65536,
  ) catch {
    NativeLocalOperatorSettingsIssue("LocalCommandPreparationLayoutUnavailable") =>
      return Err(ConfigurationLimit)
    _ => return Err(HttpSourceConfiguration(Site))
  }
  guard document.profile_version is Some(version) &&
    @http_sources.installed_http_source_registration(version)
    is Some(registration) &&
    version.rev_find("/") is Some(version_separator) &&
    @decode.lookup_original_field(profile_cursor, "siteProfilePath")
    is Some(path_text) &&
    @decode.text(path_text) is Ok(site_path) &&
    @decode.lookup_original_field(profile_cursor, "accountConfigurationWire")
    is Some(account_text) &&
    @decode.text(account_text) is Ok(account_wire) else {
    return Err(HttpSourceConfiguration(Profile))
  }
  guard site_path == host.session.source_path + "/" + document.site_file else {
    return Err(HttpSourceConfiguration(Site))
  }
  let reader = match registration.reader.prepare() {
    Ok(value) => value
    Err(issue) => return Err(HttpSourceConfiguration(issue))
  }
  let site = match
    @local.admit_installed_http_source_site_with_fields(
      site_cursor,
      registration.site_version,
      registration.site_fields,
      origin=reader.origin,
    ) {
    Ok(value) => value
    Err(issue) => return Err(HttpSourceConfiguration(issue))
  }
  let profile = @local.installed_http_source_profile(
    profile_cursor,
    origin_units=site.origin.length(),
  )
  let max_ca_bytes = match
    @decode.lookup_original_field(profile_cursor, "limits").bind(limits => {
      @decode.lookup_original_field(limits, "maxCaBytes")
    }) {
    None => None
    Some(value) => {
      guard @decode.safe_integer(value) is Ok(bytes) && bytes > 0L else {
        return Err(HttpSourceConfiguration(Limits))
      }
      Some(bytes)
    }
  }
  let site_fields = adopted_http_source_site_field_values(
    site_cursor,
    registration.site_fields,
  )
  let files = match registration.selected_files {
    None => []
    Some(select) =>
      match select(profile) {
        Ok(value) => value
        Err(issue) => return Err(HttpSourceConfiguration(issue))
      }
  }
  let selected_files = Map([])
  let discovery_files = []
  let prefix = host.session.source_path + "/"
  for path in files {
    guard path.strip_prefix(prefix) is Some(name) &&
      local_adoption_name(name.to_owned()) &&
      !selected_files.contains(path) else {
      return Err(HttpSourceConfiguration(Profile))
    }
    let bytes = match
      self.selected_configuration_in_original_read(name.to_owned()) {
      Ok(bytes) => bytes
      Err(issue) => return Err(issue)
    }
    let text_extent = operator_metadata_price(
      operator_metadata_units(1L, 1L, 1L, bytes.length().to_int64()),
    ) catch {
      _ => return Err(ConfigurationLimit)
    }
    guard fund(text_extent, text_extent) else { return Err(ConfigurationLimit) }
    let wire = @utf8.decode(bytes) catch {
      _ => return Err(HttpSourceConfiguration(Profile))
    }
    let cursor = native_local_operator_settings_cursor(
      Some(fund),
      wire,
      max_input_bytes=bytes.length(),
    ) catch {
      NativeLocalOperatorSettingsIssue(
        "LocalCommandPreparationLayoutUnavailable",
      ) => return Err(ConfigurationLimit)
      _ => return Err(HttpSourceConfiguration(Profile))
    }
    discovery_files.push({ path, bytes, })
    selected_files[path] = @local.InstalledHttpSourceSelectedFile::{
      wire,
      cursor,
    }
  }
  let admitted = match
    profile.with_adopted_relation_catalog(adopted_relation_catalog, profile => {
      (reader.admit)(
        {
          profile,
          origin: site.origin,
          site_fields,
          files: selected_files,
          project_store_command: Some((target, mapping, project) => {
            match store_commands {
              Some(commands) => commands.project(target, mapping, project)
              None =>
                @source_publication.prepare_adopted_published_store_command(
                  adopted_environment,
                  target,
                  mapping,
                  project,
                  original_registry~,
                )
            }
          }),
          fund,
        },
        {
          principal: document.principal,
          site,
          managed_root: host.session.managed_root_path(),
        },
      )
    }) {
    Ok(value) => value
    Err(issue) => return Err(HttpSourceConfiguration(issue))
  }
  guard host.session.settings.files
    .iter()
    .find_first(file => {
      file.name == document.site_file &&
      !file.unavailable &&
      file.body == document.site
    })
    is Some(selected_site_file) else {
    return Err(HttpSourceConfiguration(Site))
  }
  let prepared = finish_native_local_http_source_preparation(admitted, {
    registration,
    site,
    profile,
    profile_cursor,
    project_signer: None,
    selected_site_file: Some(selected_site_file),
    installation: Some(document.installation),
    principal: document.principal,
    revision: registration.name + version[version_separator:].to_owned(),
    max_ca_bytes,
    site_fields,
    discovery_files,
    account: () => {
      match
        @authorization.admit_account_configuration_json_prepared(account_wire, construction => {
          local_account_construction_cost(construction.retained)
          is Some(retained) &&
          local_account_construction_cost(construction.execution)
          is Some(execution) &&
          self.fund_saved_result_read_metadata(retained, execution)
        }) {
        Some(Ok(value)) => Ok(value)
        Some(Err(issue)) => Err(Configuration(issue))
        None => Err(ConfigurationLimit)
      }
    },
  })
  prepared.bind(source => {
    source.check_published_effect_sites(site_fields, bindings).map(_ => source)
  })
}

///|
priv struct NativeLocalHttpSourcePreparation {
  registration : @http_sources.InstalledHttpSourceRegistration
  site : @local.InstalledHttpSourceSite
  profile : @local.InstalledHttpSourceProfile
  profile_cursor : @decode.Cursor
  project_signer : NativeLocalProjectSourceSigner?
  selected_site_file : NativeLocalSelectedFile?
  installation : NativeLocalSourceInstallation?
  principal : String
  revision : String
  max_ca_bytes : Int64?
  site_fields : Map[String, @decode.Cursor]
  discovery_files : Array[NativeLocalHttpSourceSelectedDocument]
  account : () -> Result[
    @authorization.AdmittedAccountConfiguration,
    NativeLocalAdoptionIssue,
  ]
}

///|
/// Bind the already admitted connector declaration to its adopted Site.
/// Both read and publication use these same budgets and authority.
fn finish_native_local_http_source_preparation(
  admitted : @local.InstalledHttpSourceAdmission,
  input : NativeLocalHttpSourcePreparation,
) -> Result[NativeLocalHttpSourceOriginal, NativeLocalAdoptionIssue] {
  let {
    registration,
    site,
    profile,
    profile_cursor,
    max_ca_bytes,
    site_fields,
    discovery_files,
    ..
  } = input
  guard profile.dimensions is Some(dimensions) &&
    profile.secret_bytes() is Some(max_secret_bytes) else {
    return Err(HttpSourceConfiguration(Limits))
  }
  let definition = admitted.definition
  guard adopted_http_source_connection_subject(
      registration.connection,
      site,
      site_fields,
      definition.connector_id,
      profile_cursor,
    )
    is Some(connection_subject) else {
    return Err(HttpSourceConfiguration(Site))
  }
  let command = if site.secret is Resolver { admitted.command } else { None }
  guard admitted.key_pair is None ||
    (site.secret is Resolver && command is None) else {
    return Err(HttpSourceConfiguration(Site))
  }
  guard native_local_http_source_metadata_resources(profile_cursor, definition)
    is Some(metadata_resources) else {
    return Err(HttpSourceConfiguration(Profile))
  }
  let account = match (input.account)() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard native_local_http_source_credential_capacity(
      max_secret_bytes,
      command=command is Some(_),
      key_pair=admitted.key_pair is Some(_),
    )
    is Some(credential_capacity) &&
    add_http_source_credential_capacity(
      definition.capacity,
      credential_capacity,
    )
    is Some(provider) else {
    return Err(HttpSourceConfiguration(Limits))
  }
  let columns = definition.declaration.views
    .iter()
    .fold(init=1, (width, view) => Int32::max(width, view.fields.length()))
  let budget = native_local_http_source_budget(dimensions, columns)
  let describe : NativeLocalSiteProfile = {
    connection: registration.name + ":" + connection_subject,
    account: Some(account),
    standard_account: None,
    declaration: definition.declaration,
    provider: Some(provider),
    listing_report: admitted.listing.map(listing => listing.1),
    installation: input.installation,
    http_reader: Some(definition.reader),
    file_geometry: None,
    input_limits: budget.input,
    transfer_bytes: budget.bounds.transfer_bytes,
    execution_bytes: budget.bounds.execution_bytes,
  }
  if describe.query_capacity() is Err(issue) {
    return Err(issue)
  }
  Ok({
    principal: input.principal,
    site,
    registration: registration.name,
    revision: input.revision,
    max_secret_bytes,
    max_ca_bytes,
    budget,
    metadata_resources,
    definition,
    credential_capacity,
    command,
    key_pair: admitted.key_pair,
    discovery: admitted.discovery,
    discovery_files: FixedArray::from_array(discovery_files),
    published_catalog_cid: admitted.published_catalog_cid,
    resource_operations: admitted.resource_operations,
    reference: admitted.reference,
    listing_resource: admitted.listing.map(listing => listing.0),
    keyed_content: admitted.keyed_content,
    collection: admitted.collection,
    project_signer: input.project_signer,
    selected_site_file: input.selected_site_file,
    keyless_resource: match admitted.keyless_resource {
      Some(_) as selected => selected
      None => registration.keyless_resource
    },
    describe,
  })
}

///|
/// Reobserve only the selected Site on the Source Work's original Read.
/// Exact bytes also catch edits that preserve the original inode and extent.
fn NativeLocalJournalCapture::http_source_site_file_current(
  self : Self,
  file : NativeLocalSelectedFile,
) -> Bool {
  guard self.opening is JournalAcquired(host) &&
    self.check_original_read_lifetime() is Ok(_) else {
    return false
  }
  let session = host.session
  let root = session.source_root
  guard root.private_ownership() is Ok(ownership) &&
    ownership == session.source_ownership else {
    return false
  }
  match
    local_adoption_read_observed(
      root,
      file.name,
      Some(file.generation.size),
      prepare=Some(bytes => {
        self.fund_saved_result_read_metadata(
          2L * bytes,
          3L * bytes,
          retain_output=false,
        )
      }),
    ) {
    Ok((body, generation)) =>
      body == file.body &&
      generation == file.generation &&
      root.verify_generation(file.name, file.generation)
    Err(issue) => {
      ignore(session.retain_read_issue(issue))
      false
    }
  }
}

///|
fn adopted_http_source_site_field_values(
  site : @decode.Cursor,
  names : Array[String],
) -> Map[String, @decode.Cursor] {
  let fields = Map([])
  for name in names {
    if @decode.lookup_original_field(site, name) is Some(value) {
      fields[name] = value
    }
  }
  fields
}

///|
/// Connection facts come from the admitted Site cursor, before a reader can
/// choose any operation. The registration supplies only the assembly rule.
fn adopted_http_source_connection_subject(
  rule : @local.InstalledHttpSiteConnection,
  site : @local.InstalledHttpSourceSite,
  fields : Map[String, @decode.Cursor],
  connector_id : String,
  profile : @decode.Cursor,
) -> String? {
  let field = name => {
    fields
    .get(name)
    .bind(value => @decode.text(value).to_option())
    .filter(value => !value.is_empty())
  }
  match rule {
    ConnectorId => Some(connector_id)
    SiteField(name) => field(name)
    ProfilePair(first, second) => {
      let text = name => {
        @decode.lookup_original_field(profile, name)
        .bind(value => @decode.text(value).to_option())
        .filter(value => !value.is_empty())
      }
      guard text(first) is Some(first) && text(second) is Some(second) else {
        return None
      }
      Some(first + "/" + second)
    }
    HttpsAuthorityAndSiteFields(names) =>
      adopted_https_site_authority_path(site.origin, fields, names)
  }
}

///|
fn adopted_https_site_authority_path(
  origin : String,
  fields : Map[String, @decode.Cursor],
  path_fields : Array[String],
) -> String? {
  guard origin.strip_prefix("https://") is Some(authority) else { return None }
  let path = StringBuilder()
  path.write_view(authority)
  for name in path_fields {
    guard fields.get(name).bind(value => @decode.text(value).to_option())
      is Some(value) &&
      !value.is_empty() else {
      return None
    }
    path.write_char('/')
    path.write_string(value)
  }
  Some(path.to_string())
}

///|
fn installed_http_source_codec_failure(
  issue : @local.InstalledHttpSourceCodecIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    ProviderQuotaExhausted => HttpProviderQuotaExhausted
    RowBound => RowLimit("Source read exceeded its row limit")
    ResponseCapacity => HttpResponseLimit
    InvalidResponse => HttpInvalidResponse
    DuplicateIdentity => HttpDuplicateKey
    IdentityMismatch => HttpIdentityMismatch
    OrderReadRefused(_) => SourceUnavailable
    OrderPlanningRefused(issue) => source_order_planning_failure(issue)
    ProjectDecodePageRequired(connection) =>
      ProjectDecodePageRequired(connection)
  }
}

///|
pub fn local_http_source_configuration_code(
  issue : @local.InstalledHttpSourceInstallationIssue,
) -> String {
  match issue {
    Profile => "InvalidInstalledSourceProfile"
    Limits => "InvalidInstalledSourceLimits"
    Site => "InvalidInstalledSourceSite"
  }
}

///|
/// Match the exact admitted Catalog and Source views before lending the Site.
/// The signed adoption remains the authority for the surrounding Environment.
pub fn NativeLocalHttpSourceOriginal::matches_catalog(
  self : Self,
  environment : @checked.CheckEnvironment,
) -> Bool {
  let wire = @checked.checking_environment_wire(environment)
  let declaration = self.definition.declaration
  let has_entry = (section, canonical_body) => {
    // Environment members hash the complete canonical object, including its
    // declared identity. Catalog and SourceView identities omit that field.
    let cid = "sha256:" + @sha.hex(@utf8.encode(canonical_body))
    for position in 0..<@environment.member_count(wire, section) {
      if @environment.member_at(wire, section, position) is Some(entry) &&
        @environment.member_cid(entry) == cid {
        return true
      }
    }
    false
  }
  if self.published_catalog_cid == declaration.catalog_cid {
    return has_entry(ConnectorCatalogs, declaration.catalog) &&
      declaration.view_bodies.all(body => has_entry(SourceViews, body))
  }
  let section = @environment.ConnectorCatalogs
  for position in 0..<@environment.member_count(wire, section) {
    if @environment.member_at(wire, section, position) is Some(entry) {
      let body = @environment.member_body(entry)
      let text = name => {
        @decode.lookup_original_field(body, name).bind(value => {
          @decode.text(value).to_option()
        })
      }
      if text("connector_id") == Some(declaration.connector_id) &&
        text("catalog_cid") == Some(self.published_catalog_cid) {
        return declaration.view_bodies.all(body => has_entry(SourceViews, body))
      }
    }
  }
  false
}

///|
pub fn NativeLocalJournalCapture::bind_http_source_credential_in_original_read(
  self : Self,
  source : NativeLocalHttpSourceOriginal,
  crypto : @crypto.Library,
  key : @filesystem.PrivateFileProjection,
  public_key_pem : String,
) -> Result[
  (@credential_resource.NativeSourceReadCredentialIssuer, () -> Bool),
  NativeLocalAdoptionIssue,
] {
  self.bind_read_credential_in_original_read(
    source.site.credential,
    crypto,
    key,
    public_key_pem,
  )
}

///|
fn NativeLocalJournalCapture::bind_read_credential_in_original_read(
  self : Self,
  site : @credential.InstalledCredentialSite,
  crypto : @crypto.Library,
  key : @filesystem.PrivateFileProjection,
  public_key_pem : String,
) -> Result[
  (@credential_resource.NativeSourceReadCredentialIssuer, () -> Bool),
  NativeLocalAdoptionIssue,
] {
  guard self.opening is JournalAcquired(host) &&
    self.check_current_in_original_read() is Ok(_) else {
    return Err(CustodyLost)
  }
  @credential_resource.bind_native_source_read_original_key(
    host.database,
    crypto,
    {
      issuer_authority: site.issuer,
      key_id: site.signing_key,
      public_key_pem,
      admit_new_grants: true,
    },
    key,
  ).map_err(issue => {
    match issue {
      @credential_resource.Signature(issue) => Crypto(issue)
      _ => CustodyLost
    }
  })
}

///|
pub fn NativeLocalAdoptedHttpsSiteDocuments::uses_shared_http_source(
  self : Self,
) -> Bool {
  installed_shared_http_source_profile(self.profile_version)
}

///|
fn installed_shared_http_source_profile(version : String?) -> Bool {
  version.bind(@http_sources.installed_http_source_registration) is Some(_)
}

///|
fn NativeLocalJournalCapture::shared_http_site_documents_in_original_read(
  self : Self,
  context : NativeLocalAdoptedRequestEnvironment,
) -> Result[
  Array[NativeLocalAdoptedHttpsSiteDocuments]?,
  NativeLocalAdoptionIssue,
] {
  if context.https_sites is Some(_) {
    return Ok(context.https_sites)
  }
  guard context.source is Some(source) && source.https_site() is Some(_) else {
    return Ok(None)
  }
  guard self.opening is JournalAcquired(host) &&
    host.session.source_originals is Some(original) &&
    physical_equal(original, source) else {
    return Err(CustodyLost)
  }
  self.read_adopted_site_material(
    source,
    () => {
      guard self.retained_operator_settings() is Some((settings, _, _)) else {
        return Err(CustodyLost)
      }
      Ok(settings.principal)
    },
    installed_shared_http_source_profile,
  )
}

///|
/// Only an original wire selects the Runtime catalog. A Project projection
/// is not the bound file. The actual loan still validates owner and generation.
fn NativeLocalJournalCapture::selected_catalog_runtime(
  self : Self,
  environment : @checked.CheckEnvironment,
  effects : NativeLocalHttpSourceEffects,
) -> NativeLocalRuntimeBinding? {
  guard effects is Checked(_) &&
    self.opening is JournalAcquired(host) &&
    host.packaged_runtime is Some(binding) &&
    binding.files.get(0) is Some(file) &&
    @environment.original_content_cid(
      @checked.checking_environment_wire(environment),
    ) ==
    file.content_cid else {
    return None
  }
  Some(binding)
}

///|
/// This capability is confined to Site construction on the current adopted
/// settings Read. A checked projection or a similarly named file cannot
/// substitute for the original bytes and generation.
fn NativeLocalJournalCapture::adopted_relation_catalog_in_original_read(
  self : Self,
  environment : @checked.CheckEnvironment,
  selected_runtime : NativeLocalRuntimeBinding?,
) -> Result[@rows.AdoptedRelationCatalogRead?, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) else { return Ok(None) }
  let settings = host.session.retained_product.bind(owner => {
    owner.operator_settings
  })
  guard settings is Some(_) || selected_runtime is Some(_) else {
    return Ok(None)
  }
  match self.authorize_source_access(RequireSourceOriginal) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let wire = @checked.checking_environment_wire(environment)
  let selected = if settings is Some((_, name, evidence)) {
    self
    .selected_configuration_in_original_read(name)
    .bind(original => {
      guard host.session.settings.files
        .iter()
        .find_first(file => file.name == name)
        is Some(file) &&
        file.body == original &&
        @environment.cid(wire) == evidence &&
        local_runtime_check_environment_is_original(wire, file) else {
        return Err(CustodyLost)
      }
      Ok(original)
    })
  } else {
    self.with_runtime_binding_access((original_host, access, _) => {
      guard selected_runtime is Some(selected) &&
        original_host.packaged_runtime is Some(binding) &&
        physical_equal(selected, binding) &&
        local_runtime_binding_current_with_access(binding, access) else {
        return Err(AuthorizationDenied)
      }
      // The Runtime bound the Environment, Run, and manifest in that order.
      guard binding.files.get(0) is Some(file) &&
        local_runtime_check_environment_is_original(wire, file) else {
        return Err(RuntimeBinding(EnvironmentMismatch))
      }
      Ok(file.body)
    })
  }
  selected.map(original => {
    Some(
      @rows.adopted_relation_catalog_read(wire, original, (
        retained,
        execution,
        survives,
      ) => {
        self.fund_saved_result_read_metadata(
          retained,
          execution,
          retain_output=survives,
        )
      }),
    )
  })
}

///|
/// Check supplies its exact publication selection. An installation has
/// no prior Check and supplies the original co-installed documents instead.
pub(all) enum NativeLocalHttpSourceEffects {
  Checked(NativeLocalRegisteredEffectCheck)
  Installing(NativeLocalAdoptedHttpEffectRead, NativeLocalPackagedRuntime)
}

///|
// Only the adopted StoreCommand installer borrows the now-current Registry.
// Its same-Read reservation covers the retained index and per-member scratch.
fn NativeLocalJournalCapture::prepare_adopted_store_registry_in_original_read(
  self : Self,
  name : String,
  environment : @checked.CheckEnvironment,
) -> Result[@environment.ContractRegistry?, NativeLocalAdoptionIssue] {
  let wire = @checked.checking_environment_wire(environment)
  guard @environment.member_count(wire, MappingContracts) > 0 &&
    @source_publication.adopted_store_registry_extent_limits(wire)
    is Some(limits) else {
    return Ok(None)
  }
  self
  .read_adopted_store_registry(name, wire, limits)
  .map(registry => Some(registry))
}

///|
fn NativeLocalJournalCapture::read_adopted_store_registry(
  self : Self,
  name : String,
  wire : @environment.WireEnvironment,
  limits : @environment.Limits,
) -> Result[@environment.ContractRegistry, NativeLocalAdoptionIssue] {
  let bytes = match self.selected_configuration_in_original_read(name) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  guard self.opening is JournalAcquired(host) &&
    host.session.settings.files.iter().find_first(file => file.name == name)
    is Some(file) &&
    file.body == bytes &&
    local_runtime_check_environment_is_original(wire, file) else {
    return Err(CustodyLost)
  }
  let geometry = @environment.observe_registry_construction_geometry(wire)
  guard self.fund_adopted_store_extent(
    @environment.registry_retained_construction_extent(geometry.members),
    @environment.registry_construction_extent(geometry),
  ) else {
    return Err(ConfigurationLimit)
  }
  @environment.check_contract_registry(wire, limits).map_err(_ => {
    HttpSourceConfiguration(Profile)
  })
}

///|
fn NativeLocalJournalCapture::fund_adopted_store_extent(
  self : Self,
  retained : @environment.RegistryConstructionExtent?,
  execution : @environment.RegistryConstructionExtent?,
) -> Bool {
  let cost = extent => {
    @execution.preparation_representation_cost(
      native_model_http_metadata_units(extent),
    )
  }
  retained.bind(cost) is Some(retained_bytes) &&
  execution.bind(cost) is Some(execution_bytes) &&
  self.fund_saved_result_read_metadata(retained_bytes, execution_bytes)
}

///|
fn NativeLocalJournalCapture::prepare_adopted_site_catalog_in_original_read(
  self : Self,
  name : String,
  environment : @checked.CheckEnvironment,
) -> Result[@environment.CatalogContents?, NativeLocalAdoptionIssue] {
  let wire = @checked.checking_environment_wire(environment)
  guard @source_publication.adopted_store_catalog_extent_limits(wire)
    is Some(limits) else {
    return Ok(None)
  }
  if self.authorize_source_access(RequireSourceOriginal) is Err(issue) {
    return Err(issue)
  }
  let registry_limits = @source_publication.adopted_store_registry_extent_limits(
    wire,
  ).unwrap_or(@source_publication.publication_catalog_contents_limits)
  let registry = match
    self.read_adopted_store_registry(name, wire, registry_limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let geometry = @environment.observe_catalog_construction_geometry(registry)
  guard self.fund_adopted_store_extent(
    @environment.catalog_contents_retained_extent(geometry),
    @environment.catalog_contents_construction_extent(geometry),
  ) else {
    return Err(ConfigurationLimit)
  }
  @environment.check_catalog_contents(registry, limits)
  .map(contents => Some(contents))
  .map_err(_ => HttpSourceConfiguration(Profile))
}

///|
priv struct NativeLocalAdoptedSiteCatalogs {
  original_catalog : @environment.CatalogContents?
  original_registry : @environment.ContractRegistry?
  store_commands : @source_publication.PreparedAdoptedStoreCommands?
}

///|
fn NativeLocalJournalCapture::prepare_adopted_site_catalogs_in_original_read(
  self : Self,
  name : String,
  environment : @checked.CheckEnvironment,
) -> Result[NativeLocalAdoptedSiteCatalogs, NativeLocalAdoptionIssue] {
  let wire = @checked.checking_environment_wire(environment)
  self
  .prepare_adopted_site_catalog_in_original_read(name, environment)
  .bind(catalog => {
    if @environment.member_count(wire, MappingContracts) == 0 {
      return Ok({
        original_catalog: catalog,
        original_registry: None,
        store_commands: None,
      })
    }
    match catalog {
      Some(contents) =>
        @source_publication.prepare_adopted_store_commands(
          environment, contents,
        )
        .map(commands => {
          original_catalog: catalog,
          original_registry: None,
          store_commands: Some(commands),
        })
        .map_err(_ => HttpSourceConfiguration(Profile))
      None =>
        self
        .prepare_adopted_store_registry_in_original_read(name, environment)
        .map(registry => {
          original_catalog: None,
          original_registry: registry,
          store_commands: None,
        })
    }
  })
}

///|
/// A projected Check has the visible write declarations. Only its original
/// Environment can attest the adopted Site catalog.
fn NativeLocalRegisteredEffectCheck::source_for_catalog(
  self : Self,
  context : NativeLocalAdoptedRequestEnvironment,
) -> Result[@checked.CheckEnvironment, NativeLocalAdoptionIssue] {
  if context.registered_effect is Some(check) {
    guard physical_equal(check, self) &&
      physical_equal(context.environment, self.environment) else {
      return Err(CustodyLost)
    }
  } else if !physical_equal(context.environment, self.source_environment) &&
    !physical_equal(context.environment, self.environment) {
    return Err(CustodyLost)
  }
  Ok(self.source_environment)
}

///|
pub fn NativeLocalJournalCapture::prepare_shared_http_sources_in_original_read(
  self : Self,
  context : NativeLocalAdoptedRequestEnvironment,
  effects : NativeLocalHttpSourceEffects,
) -> Result[Array[NativeLocalHttpSourceOriginal], NativeLocalAdoptionIssue] {
  let environment = match effects {
    Checked(check) =>
      match check.source_for_catalog(context) {
        Ok(original) => original
        Err(issue) => return Err(issue)
      }
    Installing(_, _) => context.environment
  }
  let documents = match
    self.shared_http_site_documents_in_original_read(context) {
    Ok(documents) => documents
    Err(issue) => return Err(issue)
  }
  guard documents is Some(documents) &&
    documents.any(NativeLocalAdoptedHttpsSiteDocuments::uses_shared_http_source) else {
    return Ok([])
  }
  let selected = match effects {
    Checked(check) => check.sites_for_source_read(self.effect_site_read_owner())
    Installing(documents, runtime) =>
      self.installation_published_effect_sites(documents, runtime)
  }
  let bindings = match selected {
    Ok(bindings) => bindings
    Err(issue) => return Err(issue)
  }
  if bindings is PublishedSites(material, _) {
    guard self.read_operation.may_reuse() &&
      self.read_material is Some(current) &&
      physical_equal(material, current) else {
      return Err(CustodyLost)
    }
  }
  let catalogs = if effects is Installing(_, _) &&
    self.opening is JournalAcquired(host) &&
    host.session.retained_product.bind(owner => owner.operator_settings)
    is Some((_, name, _)) {
    match
      self.prepare_adopted_site_catalogs_in_original_read(name, environment) {
      Ok(catalogs) => catalogs
      Err(issue) => return Err(issue)
    }
  } else {
    { original_catalog: None, original_registry: None, store_commands: None, }
  }
  let adopted_relation_catalog = match
    self.adopted_relation_catalog_in_original_read(
      environment,
      self.selected_catalog_runtime(environment, effects),
    ) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  let sources = []
  for document in documents {
    if document.uses_shared_http_source() {
      let original = match
        self.prepare_http_source_in_original_read(
          document,
          environment,
          bindings,
          adopted_relation_catalog,
          original_registry=catalogs.original_registry,
          store_commands=catalogs.store_commands,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard original.matches_catalog(environment) else {
        return Err(CustodyLost)
      }
      sources.push(original)
    }
  }
  if self.async_read is Some(installing) &&
    installing.entry.ownership is HostInstallation &&
    catalogs.original_catalog is Some(original_catalog) {
    self
    .retain_adopted_sdk_site_check_wire_in_original_read(
      environment,
      original_catalog~,
    )
    .map(_ => sources)
  } else {
    Ok(sources)
  }
}

///|
pub fn NativeLocalHttpSourceOriginal::describe_source(
  self : Self,
  reference : String,
) -> NativeLocalSiteProfile? {
  @rows.row_declaration_view(self.describe.declaration, reference).map(view => {
    native_http_source_profile_for_resource(
      self.describe,
      self.listing_resource,
      view.resource,
    )
  })
}

///|
fn native_http_source_profile_for_resource(
  profile : NativeLocalSiteProfile,
  listing_resource : String?,
  resource : String,
) -> NativeLocalSiteProfile {
  if listing_resource == Some(resource) {
    profile
  } else {
    { ..profile, listing_report: None, }
  }
}
