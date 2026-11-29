///|
/// Existing Host publication interpretation shared by Node and embedded Hosts.
/// Publication is trusted installation metadata, never a Client read grant.
pub(all) enum PublicationIssue {
  Publication
  Limit
  UnsupportedCarrier
  Declarations
  Alias(@source_frontend.AliasIssue)
}

///|
pub fn bind_published_query_context(
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
) -> Result[@query_program.Context, PublicationIssue] {
  Ok(client_source_context(environment, publication, declarations)) catch {
    PublicationStop(issue) => Err(issue)
  }
}

///|
/// Interpret one original publication for the ordinary Source lowerer. The
/// returned installation metadata is not a capture, grant or currentness proof.
pub fn bind_published_query_parts(
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
) -> Result[
  (
    @query_program.Context,
    Array[@query_program.TableWriteBinding],
    @query_program.UpdateTargetPublication?,
    @query_program.StoreTargetPublication?,
    @query_program.CommandTargetPublication?,
  ),
  PublicationIssue,
] {
  bind_published_query_parts_with_reader(
    environment,
    publication,
    declarations,
    wire => source_publication_cursor(wire),
  ).map(parts => {
    let (context, table, update, store, command, _) = parts
    (context, table, update, store, command)
  })
}

///|
/// Retain the original Catalog interpretation for the subsequent checker.
/// Its configured Environment and current compilation bounds still apply.
pub fn bind_published_query_parts_with_catalog(
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
) -> Result[
  (
    @query_program.Context,
    Array[@query_program.TableWriteBinding],
    @query_program.UpdateTargetPublication?,
    @query_program.StoreTargetPublication?,
    @query_program.CommandTargetPublication?,
    @program_check.PreparedSourceCatalog,
  ),
  PublicationIssue,
] {
  bind_published_query_parts_with_reader(
    environment,
    publication,
    declarations,
    wire => source_publication_cursor(wire),
  )
}

///|
// Keep the one original read at this boundary. The private reader parameter
// permits a work counter around the actual parser without a public test port.
fn bind_published_query_parts_with_reader(
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
  read : (String) -> @decode.Cursor raise PublicationStop,
  admission? : PublicationEnvironmentAdmission? = None,
) -> Result[
  (
    @query_program.Context,
    Array[@query_program.TableWriteBinding],
    @query_program.UpdateTargetPublication?,
    @query_program.StoreTargetPublication?,
    @query_program.CommandTargetPublication?,
    @program_check.PreparedSourceCatalog,
  ),
  PublicationIssue,
] {
  try {
    let root = read(publication)
    // Preserve the complete unused-section checks and their original order.
    if admission is Some(original) && original.construction is Some(scope) {
      let extent = publication_root_validation_extent(root).unwrap_or_else(() => {
        raise PublicationStop(Limit)
      })
      scope.require(extent)
    }
    source_publication_closed(root)
    let admission = Some(
      admission.unwrap_or_else(() => {
        publication_environment_admission(environment)
      }),
    )
    let store = match
      published_store_targets_from_root(environment, root, admission~) {
      Ok(value) => value
      Err(issue) => raise PublicationStop(issue)
    }
    let command = match
      published_command_targets_from_root(environment, root, admission~) {
      Ok(value) => value
      Err(issue) => raise PublicationStop(issue)
    }
    let construction = admission.bind(a => a.construction)
    let root_live = construction.map(scope => scope.live)
    let (context, catalog) = client_source_context_from_root(
      environment,
      root,
      declarations,
      admission~,
    )
    if construction is Some(scope) && root_live is Some(root_live) {
      // Source's two lookup indexes are local to the returned binder frame.
      scope.live = root_live
    }
    let table = table_write_publication_from_root(environment, root, admission~)
    let update = match
      published_update_targets_from_root(environment, root, admission~) {
      Ok(value) => value
      Err(_) => raise PublicationStop(Publication)
    }
    Ok((context, table, update, store, command, catalog))
  } catch {
    PublicationStop(issue) => Err(issue)
  }
}

///|
priv suberror PublicationStop {
  PublicationStop(PublicationIssue)
}

///|
/// Bounded original publication DATA for downstream Host projection. Successful
/// parsing is not environment/currentness validation, namespace custody or a grant.
pub fn read_publication_data(
  wire : String,
) -> Result[@decode.Cursor, PublicationIssue] {
  Ok(source_publication_cursor(wire)) catch {
    PublicationStop(issue) => Err(issue)
  }
}

///|
fn source_publication_cursor(
  wire : String,
  construction? : PublicationConstruction? = None,
  retain_index? : Bool = false,
) -> @decode.Cursor raise PublicationStop {
  let (source_limits, tree_limits) = source_publication_input_limits()
  let (node, quote) = parse_source_publication(
    wire, source_limits, construction,
  )
  if construction is Some(scope) && quote is Some(quote) {
    scope.require(
      quote.decoder,
      retained=if retain_index { quote.returned } else { publication_no_extent },
    )
  }
  let root = @decode.admit(node, tree_limits).unwrap_or_else(() => {
    raise PublicationStop(Publication)
  })
  if !retain_index && construction is Some(scope) && quote is Some(quote) {
    scope.live = add_publication_extent(scope.live, quote.returned)
  }
  root
}

///|
fn parse_source_publication(
  wire : String,
  limits : @source.ParseLimits,
  construction : PublicationConstruction?,
) -> (@source.Node, PublicationRootQuote?) raise PublicationStop {
  let (parser, quote) = match construction {
    None =>
      (
        @source.start_json_parse(wire, limits).unwrap_or_else(() => {
          raise PublicationStop(Publication)
        }),
        None,
      )
    Some(scope) => {
      let preflight = @source.start_json_source_preflight(wire, limits).unwrap_or_else(() => {
          raise PublicationStop(Publication)
        },
      )
      errdefer @source.cancel_json_source_preflight(preflight)
      let geometry = while true {
        match @source.advance_json_source_preflight(preflight, 4096).unwrap() {
          @source.JsonSourceContinue(..) => continue
          @source.JsonSourceReady(geometry, ..) => break geometry
          @source.JsonSourceFailed(_, ..) => raise PublicationStop(Publication)
        }
      } nobreak {
        raise PublicationStop(Publication)
      }
      let quote = publication_root_quote(geometry, limits).unwrap_or_else(() => {
        raise PublicationStop(Limit)
      })
      scope.require(quote.grammar)
      (@source.take_json_source_parser(preflight).unwrap(), Some(quote))
    }
  }
  while true {
    match @source.advance_json_parse(parser, 4096).unwrap() {
      @source.JsonParseContinue(..) => continue
      @source.JsonParseComplete(parsed, ..) => break (parsed.node, quote)
      @source.JsonParseFailed(_, ..) => raise PublicationStop(Publication)
    }
  } nobreak {
    raise PublicationStop(Publication)
  }
}

///|
fn source_publication_field(
  value : @decode.Cursor,
  name : String,
) -> @decode.Cursor raise PublicationStop {
  guard source_publication_child(value, name) is Some(field) &&
    !@decode.is_null(field) else {
    raise PublicationStop(Publication)
  }
  field
}

///|
fn source_publication_child(
  value : @decode.Cursor,
  name : String,
) -> @decode.Cursor? {
  // Admission supplies unique field names. The original required/non-null
  // rule needs a single indexed child, without a second field Map.
  guard @decode.object_length(value) is Some(count) else { return None }
  for index in 0..<count {
    let (key, field) = @decode.field_at(value, index).unwrap()
    if key == name {
      return Some(field)
    }
  }
  None
}

///|
fn source_publication_text(
  value : @decode.Cursor,
  name : String,
) -> String raise PublicationStop {
  @decode.text(source_publication_field(value, name)).unwrap_or_else(() => {
    raise PublicationStop(Publication)
  })
}

///|
fn source_publication_members(
  environment : @check_environment.WireEnvironment,
  section : @check_environment.Section,
  key : String,
  construction? : PublicationConstruction? = None,
) -> Map[String, @decode.Cursor] raise PublicationStop {
  let count = @check_environment.member_count(environment, section)
  if count > 32768 {
    raise PublicationStop(Limit)
  }
  if construction is Some(scope) {
    let extent = publication_members_extent(count).unwrap_or_else(() => {
      raise PublicationStop(Limit)
    })
    scope.require(extent)
    scope.live = add_publication_extent(scope.live, extent)
  }
  let entries : Map[String, @decode.Cursor] = Map([])
  for index in 0..<count {
    let body = @check_environment.member_body(
      @check_environment.member_at(environment, section, index).unwrap(),
    )
    let identity = source_publication_text(body, key)
    if entries.contains(identity) {
      raise PublicationStop(Publication)
    }
    entries[identity] = body
  }
  entries
}

///|
fn source_publication_contract(
  registry : Map[String, @decode.Cursor],
  reference : @decode.Cursor,
  kind : String,
) -> @decode.Cursor raise PublicationStop {
  let identity = source_publication_text(reference, "cid")
  guard registry.get(identity) is Some(envelope) else {
    raise PublicationStop(Publication)
  }
  if source_publication_text(envelope, "kind") != kind ||
    source_publication_text(envelope, "id") !=
    source_publication_text(reference, "id") ||
    source_publication_text(envelope, "version") !=
    source_publication_text(reference, "version") {
    raise PublicationStop(Publication)
  }
  source_publication_field(envelope, "body")
}

///|
fn client_source_context(
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
) -> @query_program.Context raise PublicationStop {
  let root = source_publication_cursor(publication)
  source_publication_closed(root)
  match published_store_targets_from_root(environment, root) {
    Ok(_) => ()
    Err(issue) => raise PublicationStop(issue)
  }
  match published_command_targets_from_root(environment, root) {
    Ok(_) => ()
    Err(issue) => raise PublicationStop(issue)
  }
  client_source_context_from_root(environment, root, declarations).0
}

///|
fn source_publication_closed(
  root : @decode.Cursor,
) -> Unit raise PublicationStop {
  @decode.closed_object(root, [
    "environmentCid", "aliases", "tableWrites", "updateTargets", "storeTargets",
    "commandTargets",
  ]).unwrap_or_else(() => raise PublicationStop(Publication))
  |> ignore
}

///|
fn client_source_context_from_root(
  environment : @program_check.CheckEnvironment,
  root : @decode.Cursor,
  declarations : String?,
  admission? : PublicationEnvironmentAdmission? = None,
) -> (@query_program.Context, @program_check.PreparedSourceCatalog) raise PublicationStop {
  let environment_cid = @program_check.checking_environment_cid(environment)
  if source_publication_text(root, "environmentCid") != environment_cid {
    raise PublicationStop(Publication)
  }
  let aliases = source_publication_field(root, "aliases")
  guard @decode.array_length(aliases) is Some(alias_count) else {
    raise PublicationStop(Publication)
  }
  if alias_count > 1024 {
    raise PublicationStop(Limit)
  }
  let wire = @program_check.checking_environment_wire(environment)
  let construction = admission.bind(a => a.construction)
  let views = source_publication_members(
    wire,
    @check_environment.SourceViews,
    "contract_cid",
    construction~,
  )
  let registry = source_publication_members(
    wire,
    @check_environment.ContractRegistry,
    "cid",
    construction~,
  )
  let mut field_count = 0
  let prepared_catalog = match admission {
    Some(admission) => publication_admission_catalog(admission)
    None =>
      match
        @program_check.prepare_source_catalog(environment, {
          max_work: 10000000,
          max_bytes: 1048576,
          max_nodes: 65536,
          max_depth: 64,
        }) {
        Ok(value) => value
        Err(@program_check.EnvironmentFailure::BudgetExceeded) =>
          raise PublicationStop(Limit)
        Err(_) => raise PublicationStop(Publication)
      }
  }

  if construction is Some(scope) {
    scope.prepare_alias_collection(alias_count)
  }
  let published : Array[@source_frontend.PublishedAlias] = []
  let input_schemas = []
  let mut schema_work = 1000000
  for index in 0..<alias_count {
    let entry = @decode.element_at(aliases, index).unwrap()
    if construction is Some(scope) {
      let extent = @decode.closed_object_construction_extent(entry, 5, 2).unwrap_or_else(() => {
          raise PublicationStop(Limit)
        },
      )
      scope.require(publication_collection_extent(extent))
    }
    @decode.closed_object(entry, [
      "name", "sourceRef", "sourceViewContractCid", "schemaContractCid", "request",
    ]).unwrap_or_else(() => raise PublicationStop(Publication))
    |> ignore
    let name = parse_publication_relation_path(
      source_publication_text(entry, "name"),
      construction,
    )
    let source_ref = source_publication_text(entry, "sourceRef")
    guard views.get(source_publication_text(entry, "sourceViewContractCid"))
      is Some(view) else {
      raise PublicationStop(Publication)
    }
    let output = source_publication_field(view, "output")
    if source_publication_text(output, "carrier") != "relation" {
      raise PublicationStop(UnsupportedCarrier)
    }
    let schema_ref = source_publication_field(output, "schema")
    if source_publication_text(schema_ref, "cid") !=
      source_publication_text(entry, "schemaContractCid") {
      raise PublicationStop(Publication)
    }
    let schema = source_publication_contract(
      registry, schema_ref, "carrier_schema",
    )
    let policy = source_publication_contract(
      registry,
      source_publication_field(output, "data_policy"),
      "data_policy",
    )
    if source_publication_text(policy, "source_ref") != source_ref {
      raise PublicationStop(Publication)
    }
    let root = source_publication_field(schema, "fields")
    guard @decode.object_length(root) is Some(count) else {
      raise PublicationStop(Publication)
    }
    if count > 8192 || count > 65536 - field_count {
      raise PublicationStop(Limit)
    }
    field_count += count
    if construction is Some(scope) {
      scope.prepare_alias_schema(root, count)
    }
    let fields = @decode.object_field_names(root).unwrap()
    let (checked_schema, used_work) = @check_environment.read_relation_schema_fields(
      root, 65536, 8192, 64, schema_work,
    ).unwrap_or_else(() => raise PublicationStop(Publication))
    schema_work -= used_work
    let input_name = "source_\{index}"
    input_schemas.push((input_name, checked_schema))
    let input = source_publication_alias_input(
      view, entry, source_ref, construction,
    )
    published.push({
      name,
      source_ref,
      environment_cid,
      input: @source_frontend.Relation({
        relation: name,
        name: input_name,
        source: @query_program.Captured(input),
        visible_fields: fields,
        graph_bindings: [],
      }),
    })
  }
  let parameter_declarations = client_source_declarations(declarations)
  if construction is Some(scope) {
    scope.prepare_alias_context(alias_count)
  }
  match
    @source_frontend.bind_query_context(
      published,
      environment_cid,
      parameter_declarations~,
      input_schemas~,
      source_catalog=Some(
        @program_check.source_catalog_contracts(prepared_catalog),
      ),
      model_tasks=@program_check.checking_environment_model_tasks(environment),
      calendar_profile=@program_check.checking_environment_calendar_profile(
        environment,
      ),
    ) {
    Ok(value) => (value, prepared_catalog)
    Err(issue) => raise PublicationStop(Alias(issue))
  }
}

///|
fn source_publication_alias_input(
  view : @decode.Cursor,
  entry : @decode.Cursor,
  source_ref : String,
  construction : PublicationConstruction?,
) -> @decode.Cursor raise PublicationStop {
  let connector = source_publication_text(view, "connector_id")
  let view_id = source_publication_text(view, "view_id")
  let previous = construction.map(scope => scope.live)
  defer (if construction is Some(scope) && previous is Some(original) {
    scope.live = original
  })
  if construction is Some(scope) {
    // Two connector concatenations, the suffix and the detached resource
    // slice may still coexist with the original input construction.
    let text = {
      ..publication_no_extent,
      record_headers: 5L,
      reference_slots: 2L,
      scalar_words: 7L,
      owned_utf16_units: 2L * connector.length().to_int64() +
      view_id.length().to_int64() +
      source_ref.length().to_int64() +
      26L,
    }
    scope.require(text)
    scope.live = add_publication_extent(scope.live, text)
  }
  let prefix = "connector://" + connector + "/"
  let suffix = "#" + view_id
  if !source_ref.has_prefix(prefix) ||
    !source_ref.has_suffix(suffix) ||
    source_ref.length() <= prefix.length() + suffix.length() {
    raise PublicationStop(Publication)
  }
  let resource = source_ref[prefix.length():source_ref.length() -
  suffix.length()].to_owned()
  let request = source_publication_request(entry)
  source_publication_input(connector, resource, view_id, request, construction~)
}

///|
fn client_source_declarations(
  declarations : String?,
) -> @parameter_binding.Declarations? raise PublicationStop {
  match declarations {
    None => None
    Some(body) => {
      let cursor = source_publication_cursor(body) catch {
        _ => raise PublicationStop(Declarations)
      }
      Some(
        read_source_parameter_declarations(cursor).unwrap_or_else(() => {
          raise PublicationStop(Declarations)
        }),
      )
    }
  }
}

///|
/// The existing publication JSON/index limits; these DATA do not grant backing.
/// Both native declarations and the textual publication reader use this owner.
pub fn source_publication_input_limits() -> (
  @source.ParseLimits,
  @decode.Limits,
) {
  (
    { max_input_bytes: 1048576, max_nodes: 16384, max_depth: 32, },
    {
      max_nodes: 16384,
      max_depth: 32,
      max_string_bytes: 65536,
      max_total_string_bytes: 1048576,
    },
  )
}

///|
fn read_source_parameter_declarations(
  cursor : @decode.Cursor,
) -> Result[@parameter_binding.Declarations, @parameter_binding.Issue] {
  @parameter_binding.read_declarations(Some(cursor), {
    max_parameters: 1024,
    max_nodes: 8192,
    max_depth: 64,
    max_text_bytes: 65536,
  })
}

///|
/// Admit detached native declaration DATA under the same existing limits and
/// label semantics. The Request retains this original index and typed result;
/// no document serialization or second declaration admission is required.
pub fn[T] admit_captured_query_declarations(
  input : T,
  reader : @source.JsonDataReader[T],
) -> Result[(@decode.Cursor, @parameter_binding.Declarations), PublicationIssue] {
  let (source_limits, tree_limits) = source_publication_input_limits()
  let source = match @source.admit_captured_json(input, reader, source_limits) {
    Err(_) => return Err(Declarations)
    Ok(value) => value
  }
  let indexed = match @decode.admit(source.node, tree_limits) {
    Err(_) => return Err(Declarations)
    Ok(value) => value
  }
  read_source_parameter_declarations(indexed)
  .map(value => (indexed, value))
  .map_err(_ => Declarations)
}

///|
// Installation request values are literal DATA. Only the existing direct-field
// reference forms are excluded; nested business keys are never templates.
fn source_publication_request(
  entry : @decode.Cursor,
) -> @decode.Cursor? raise PublicationStop {
  if @decode.object_length(entry) is None {
    raise PublicationStop(Publication)
  }
  let request = source_publication_child(entry, "request")
  if request is Some(value) {
    guard @decode.object_length(value) is Some(count) else {
      raise PublicationStop(Publication)
    }
    for index in 0..<count {
      let (_, field) = @decode.field_at(value, index).unwrap()
      if @decode.object_length(field) == Some(1) {
        let (name, _) = @decode.field_at(field, 0).unwrap()
        if name == "$param" || name == "$binding" {
          raise PublicationStop(Publication)
        }
      }
    }
  }
  request
}

///|
// The existing admitted-source emitter preserves keys, order, nulls and values.
// No schema defaults, correlation keys, Parameters or policy are synthesized.
fn emit_source_publication_input(
  writer : @encode.Writer,
  connector : String,
  resource : String,
  view : String,
  request : @decode.Cursor?,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for
    (key, value) in [
      ("connector", connector),
      ("resource", resource),
      ("view", view),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  if request is Some(value) {
    @encode.key(writer, "request")
    @stage_syntax.emit_admitted_source_value(value, writer)
  }
  @encode.end_object(writer)
}

///|
// Bound the exact original emission before allocating its text and index. The
// installing Host must fund that complete overlap before entering this constructor;
// writer limits are not a Resource reservation or physical backing receipt.
fn source_publication_input(
  connector : String,
  resource : String,
  view : String,
  request : @decode.Cursor?,
  max_bytes? : Int = 1048576,
  construction? : PublicationConstruction? = None,
) -> @decode.Cursor raise PublicationStop {
  let wire = source_publication_input_wire(
    connector, resource, view, request, max_bytes, construction,
  )
  if construction is Some(scope) {
    let previous = scope.live
    defer {
      scope.live = previous
    }
    // The completed writer has returned. Only its actual String stays alive
    // beside the next preflight, grammar and decoder stages.
    let held_wire = {
      ..publication_no_extent,
      record_headers: 1L,
      scalar_words: 1L,
      owned_utf16_units: wire.length().to_int64(),
    }
    scope.require(
      add_publication_extent(held_wire, publication_preflight_extent),
    )
    scope.live = add_publication_extent(previous, held_wire)
    return source_publication_cursor(wire, construction~, retain_index=true)
  }
  source_publication_cursor(wire)
}

///|
fn source_publication_input_wire(
  connector : String,
  resource : String,
  view : String,
  request : @decode.Cursor?,
  max_bytes : Int,
  construction : PublicationConstruction?,
) -> String raise PublicationStop {
  // The exact subtree size borrows the existing cursor and allocates only the
  // fixed result. Retain no scanner tree or second request representation.
  let request_nodes = if construction is Some(_) && request is Some(original) {
    @decode.observe_subtree_size(original).0
  } else {
    0
  }
  let emitter = if construction is Some(_) {
    publication_input_emitter_extent(request_nodes).unwrap_or_else(() => {
      raise PublicationStop(Limit)
    })
  } else {
    publication_no_extent
  }
  try {
    // Preserve the old absent-request bounds, including its failure behavior.
    let (bytes, nodes, depth) = if request is None {
      (Int::min(max_bytes, 16384), 32, 8)
    } else {
      if construction is Some(scope) {
        let extent = publication_input_measure_extent(request_nodes, emitter).unwrap_or_else(() => {
            raise PublicationStop(Limit)
          },
        )
        scope.require(extent)
      }
      let measure = @encode.measuring_writer(max_bytes, 16384, 32)
      emit_source_publication_input(measure, connector, resource, view, request)
      @encode.finish_measurement_usage(measure)
    }
    if construction is Some(scope) {
      let (bytes, nodes, depth) = if request is None {
        let mut width = "{\"connector\":,\"resource\":,\"view\":}"
          .length()
          .to_int64()
        for value in [connector, resource, view] {
          guard @encode.quoted_string_construction_extent(value)
            is Some((quoted, _)) else {
            raise PublicationStop(Publication)
          }
          width += quoted
        }
        if width > bytes.to_int64() {
          raise PublicationStop(Publication)
        }
        (width.to_int(), 4, 1)
      } else {
        (bytes, nodes, depth)
      }
      let extent = publication_input_writer_extent(bytes, nodes, depth, emitter).unwrap_or_else(() => {
          raise PublicationStop(Limit)
        },
      )
      scope.require(extent)
    }
    let writer = @encode.writer(bytes, nodes, depth)
    emit_source_publication_input(writer, connector, resource, view, request)
    @encode.finish(writer)
  } catch {
    PublicationStop(issue) => raise PublicationStop(issue)
    _ => raise PublicationStop(Publication)
  }
}

///|
/// One original textual declaration read for a funded native Request. The
/// caller holds the actual parser/index/typed-declaration coexistence before
/// entry. These selected syntax limits supply no capacity or authority.
pub fn admit_query_declarations_document(
  document : String,
  source_limits : @source.ParseLimits,
  tree_limits : @decode.Limits,
) -> Result[(@decode.Cursor, @parameter_binding.Declarations), PublicationIssue] {
  let source = match
    @source.parse_json_bytes(@utf8.encode(document), source_limits) {
    Err(_) => return Err(Declarations)
    Ok(value) => value
  }
  let indexed = match @decode.admit(source, tree_limits) {
    Err(_) => return Err(Declarations)
    Ok(value) => value
  }
  read_source_parameter_declarations(indexed)
  .map(value => (indexed, value))
  .map_err(_ => Declarations)
}
