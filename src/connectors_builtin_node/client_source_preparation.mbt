///|
priv enum InstalledEffectCapture {
  NativeQuery
  RowQuery
  Row
}

///|
/// The installation has already bound the declaration to its original adapter.
/// Compare the exact key again before projecting the three Host ports.
#export_name("clientProgramInstalledEffectCapturePorts")
pub fn client_program_installed_effect_capture_ports(
  installed_key : String?,
  declared_key : String,
  capture : String,
) -> FixedArray[Bool]? {
  let selected : InstalledEffectCapture? = if installed_key !=
    Some(declared_key) ||
    declared_key.is_empty() {
    None
  } else {
    match capture {
      "native_query" => Some(NativeQuery)
      "row_query" => Some(RowQuery)
      "row" => Some(Row)
      _ => None
    }
  }
  // Native Query getter, multiple captures, whole-input capture.
  match selected {
    Some(NativeQuery) => Some([true, true, false])
    Some(Row) => Some([false, true, true])
    Some(RowQuery) => Some([false, false, false])
    None => None
  }
}

///|
/// Host-local source preparation. Publication input is installation metadata,
/// not Client-supplied schema, an acquisition receipt or a read grant.
pub(all) enum ClientSourcePreparationIssue {
  Publication
  Limit
  UnsupportedCarrier
  CommandTargetOriginalsUnavailable
  RecordTargetOriginalsUnavailable
  Declarations
  Alias(@source_frontend.AliasIssue)
  Frontend(@source_frontend.Issue)
  ArrayProfile(@source_frontend.ArrayProfileIssue)
}

///|
fn client_source_preparation_issue_code(
  issue : ClientSourcePreparationIssue,
) -> String {
  match issue {
    Publication | Alias(_) => "source_rejected"
    Limit => "source_limit"
    UnsupportedCarrier
    | CommandTargetOriginalsUnavailable
    | RecordTargetOriginalsUnavailable => "source_unsupported"
    Declarations => "source_declarations"
    ArrayProfile(BudgetExceeded) => "source_limit"
    ArrayProfile(UnsupportedNestedArray(_, _, _))
    | ArrayProfile(UnsupportedNestedArrayColumn(_, _, _)) =>
      "source_unsupported"
    ArrayProfile(_) => "source_invalid_input"
    Frontend(issue) if @local_preparation.client_query_order_problem(issue)
      is Some((code, _)) => code
    Frontend(issue) =>
      match issue {
        MissingQueryContext => "source_missing_input"
        Encoding => "source_encoding"
        QueryLowering(issue) =>
          match issue {
            CommandTargetBinding(WorkLimit) => "source_limit"
            CommandTargetBinding(_) => "source_unresolved"
            UnknownRelation | UnresolvedRelation(_) => "source_unresolved"
            UnsupportedProjection
            | UnsupportedGrouping
            | UnsupportedAggregate
            | UnsupportedHaving
            | UnsupportedOrdering
            | UnsupportedAnalytic
            | UnsupportedSet
            | UnsupportedJoin
            | UnsupportedCte
            | UnsupportedGraph
            | Expression({ issue: UnsupportedFunction | UnsupportedCast, .. }) =>
              "source_implementation_limit"
            // The same checked selector cause survives Local or published-Catalog
            // preparation; the wrapper does not change its support category.
            // Malformed Graph bodies and incomplete bindings retain rejection.
            BindingPreparation(
              LocalProgram(
                Pipeline(
                  _,
                  { kind: GraphMatch(Structure(UnsupportedGraphOperation)), .. },
                ),
              ),
            )
            | BindingPreparationSource(
              LocalProgram(
                Pipeline(
                  _,
                  { kind: GraphMatch(Structure(UnsupportedGraphOperation)), .. },
                ),
              ),
              _,
            )
            | BindingPreparation(
              SourceProgram(
                Program(
                  Pipeline(
                    _,
                    {
                      kind: GraphMatch(Structure(UnsupportedGraphOperation)),
                      ..
                    },
                  ),
                ),
              ),
            )
            | BindingPreparationSource(
              SourceProgram(
                Program(
                  Pipeline(
                    _,
                    {
                      kind: GraphMatch(Structure(UnsupportedGraphOperation)),
                      ..
                    },
                  ),
                ),
              ),
              _,
            ) => "source_implementation_limit"
            // Only the original frontend's typed construction/admission
            // budget is an analysis limit. Opaque Source/array limits above
            // retain their existing protected fallback.
            Construction(
              InputLimit
              | NodeLimit
              | DepthLimit
              | StringLimit
              | OriginLimit
              | OutputLimit
              | Admission({ kind: BudgetExceeded, .. }),
            )
            | Admission(
              Structure(StageLimit, ..)
              | RetentionLimit(_, ..)
              | Decode({ kind: BudgetExceeded, .. }),
            ) => "source_analysis_limit"
            // Closed strategy values are authored DATA, not case-folded field
            // names. Preserve the Common owner's exact invalid-input cause.
            BindingPreparation(
              LocalProgram(
                Pipeline(_, { kind: Graph(InvalidPropertyStrategy(_)), .. }),
              ),
            )
            | BindingPreparationSource(
              LocalProgram(
                Pipeline(_, { kind: Graph(InvalidPropertyStrategy(_)), .. }),
              ),
              _,
            )
            | BindingPreparation(
              SourceProgram(
                Program(
                  Pipeline(_, { kind: Graph(InvalidPropertyStrategy(_)), .. }),
                ),
              ),
            )
            | BindingPreparationSource(
              SourceProgram(
                Program(
                  Pipeline(_, { kind: Graph(InvalidPropertyStrategy(_)), .. }),
                ),
              ),
              _,
            ) => "source_invalid_input"
            // The published-Catalog wrapper retains this exact authored
            // missing Event field from the common pipeline owner.
            BindingPreparation(
              SourceProgram(
                Program(Pipeline(_, { kind: Event(Decode(MissingField)), .. })),
              ),
            )
            | BindingPreparationSource(
              SourceProgram(
                Program(Pipeline(_, { kind: Event(Decode(MissingField)), .. })),
              ),
              _,
            ) => "source_invalid_input"
            // These typed facts come from the existing lowerer. The public
            // submission projection must still establish audience disclosure.
            InvalidQuery
            | GraphExpected(_)
            | InferKeyLabel(
              EmptyOrAmbiguousLabel
              | ReservedRole
              | DuplicateLabel,
              _,
            )
            | RangeAliasRequiresRelation
            | UnknownColumn
            | AmbiguousColumn
            | AmbiguousRelation
            | DuplicateOutput
            | ExpressionTyping(
              {
                kind: UnknownField(_)
                | UnknownParameter(_)
                | TypeMismatch(_)
                | MissingJoinScope(_)
                | ForbiddenConstructorValue
                | InvalidStaticOption(_)
                | InvalidJsonLiteral(_)
                | NullTypeUnresolved,
                ..
              },
            )
            | Expression(
              { issue: UnknownReference | InvalidArguments | InvalidNumber, .. },
            ) => "source_invalid_input"
            // Incomplete internal correspondence is not an authored label
            // conflict, even when the lowerer retains the INFER token origin.
            InferKeyLabel(MissingCorrespondence | DuplicateSlot, _) =>
              "source_rejected"
            _ => "source_rejected"
          }
        QuerySyntax({ issue: Limit(_), .. }) => "source_analysis_limit"
        _ => "source_invalid_input"
      }
  }
}

///|
priv suberror ClientSourceStop {
  ClientSourceStop(ClientSourcePreparationIssue)
}

///|
fn client_source_context(
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
) -> @query_program.Context raise ClientSourceStop {
  match
    @source_publication.bind_published_query_context(
      environment, publication, declarations,
    ) {
    Ok(context) => context
    Err(issue) =>
      raise ClientSourceStop(
        match issue {
          Publication => Publication
          Limit => Limit
          UnsupportedCarrier => UnsupportedCarrier
          Declarations => Declarations
          Alias(issue) => Alias(issue)
        },
      )
  }
}

///|
#export_name("clientProgramCheckingEnvironmentCid")
pub fn client_program_checking_environment_cid(
  environment : @program_check.CheckEnvironment,
) -> String {
  @program_check.checking_environment_cid(environment)
}

///|
#export_name("clientProgramSourcePublicationValid")
pub fn client_program_source_publication_valid(
  environment : @program_check.CheckEnvironment,
  publication : String,
) -> Bool {
  match
    @source_publication.bind_published_query_parts(
      environment,
      publication,
      None,
    ) {
    Ok(_) => true
    Err(_) => false
  }
}

///|
#export_name("clientProgramPrepareSourceWithParameters")
pub fn client_program_prepare_source_with_parameters(
  document : String,
  format : String,
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
  parameters : String?,
) -> ClientProgramBridgeOutcome {
  let catalogs : Array[@program_check.PreparedSourceCatalog] = []
  let lowered = match
    client_program_lower_source(
      document,
      format,
      environment,
      publication,
      declarations,
      source_catalog_out=Some(catalogs),
    ) {
    Ok(value) => value
    Err(issue) => return Rejected(issue)
  }
  guard catalogs.length() == 1 && catalogs.get(0) is Some(source_catalog) else {
    return Rejected(SourcePreparation(Publication))
  }
  let (_, supplied) = match client_program_input("json", parameters) {
    Ok(value) => value
    Err(issue) => return Rejected(issue)
  }
  let parsed = match client_source_program(lowered) {
    Ok(value) => value
    Err(issue) => return Rejected(issue)
  }
  let prepared = match
    @publication_host.prepare_parsed_effect_free_client_program(
      parsed,
      environment,
      supplied,
      client_program_standard_limits(),
      source_catalog=Some(source_catalog),
    ) {
    Ok(value) => Prepared(value)
    Err(issue) => Rejected(Preparation(issue))
  }
  client_source_checked_array_profile(prepared)
}

///|
fn client_source_checked_array_profile(
  outcome : ClientProgramBridgeOutcome,
) -> ClientProgramBridgeOutcome {
  match outcome {
    Prepared(value) =>
      match
        @source_frontend.check_array_profile(
          @strategy.graph_program(
            @publication_host.prepared_client_graph(value),
          ),
          max_work=1000000,
          max_slots=100000,
        ) {
        Ok(_) => outcome
        Err(issue) => Rejected(SourcePreparation(ArrayProfile(issue)))
      }
    _ => outcome
  }
}

///|
fn client_program_lower_source(
  document : String,
  format : String,
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
  public_primary~ : Bool = false,
  source_catalog_out~ : Array[@program_check.PreparedSourceCatalog]? = None,
) -> Result[@source_frontend.Lowered, ClientProgramBridgeIssue] {
  let selected = match @source_frontend.select_format(format) {
    Ok(Text) => @source_frontend.Text
    Ok(Sql) => @source_frontend.Sql
    _ => {
      // Retain the original context-before-format refusal on this invalid
      // input path. The ordinary supported path binds every part once below.
      let _ = client_source_context(environment, publication, declarations) catch {
        ClientSourceStop(issue) => return Err(SourcePreparation(issue))
      }
      return Err(InvalidFormat)
    }
  }
  let (
    context,
    table_writes,
    update_targets,
    store_targets,
    command_targets,
    catalog,
  ) = match
    @source_publication.bind_published_query_parts_with_catalog(
      environment, publication, declarations,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        SourcePreparation(
          match issue {
            Publication => Publication
            Limit => Limit
            UnsupportedCarrier => UnsupportedCarrier
            Declarations => Declarations
            Alias(issue) => Alias(issue)
          },
        ),
      )
  }
  if source_catalog_out is Some(output) {
    output.push(catalog)
  }
  // Both authored forms carry the same admitted publication into the ordinary
  // checked Effect owner. Selection is retained material, never a permission.
  match
    @source_frontend.lower(
      document,
      selected,
      Some(context),
      table_writes~,
      update_targets~,
      store_targets~,
      command_targets~,
      public_primary~,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(SourcePreparation(Frontend(issue)))
  }
}

///|
// Query lowering already admitted this exact Program and its authored spans.
// The existing parsed checker applies current limits and semantic checks;
// emitted JSON is not another input to admit during the same preparation.
fn client_source_program(
  lowered : @source_frontend.Lowered,
) -> Result[@stage_syntax.Program, ClientProgramBridgeIssue] {
  match lowered.program {
    Some(program) => Ok(program)
    None => Err(SourcePreparation(Frontend(Encoding)))
  }
}

///|
/// Select an existing computation owner from the parser's Effect inventory,
/// before semantic checking. Neither branch is a fallback for the other.
pub(all) enum ClientSourceComputationBridgeOutcome {
  SourcePure(ClientProgramBridgeOutcome)
  SourceEffect(ClientEffectProgramBridgeOutcome)
}

///|
pub fn client_program_prepare_source_computation_with_parameters(
  document : String,
  format : String,
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
  parameters : String?,
  allow_effects : Bool,
  evidence : Array[@context.StageCapacityInput],
) -> ClientSourceComputationBridgeOutcome {
  client_prepare_source_computation(
    document, format, environment, publication, declarations, parameters, allow_effects,
    evidence,
  )
}

///|
/// A new public Source selects its primary in the same Common frontend.
/// The original entry above retains the explicit historical answer recipe;
/// neither entry renames an admitted or saved Program.
pub fn client_program_prepare_public_source_computation_with_parameters(
  document : String,
  format : String,
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
  parameters : String?,
  allow_effects : Bool,
  evidence : Array[@context.StageCapacityInput],
) -> ClientSourceComputationBridgeOutcome {
  client_prepare_source_computation(
    document,
    format,
    environment,
    publication,
    declarations,
    parameters,
    allow_effects,
    evidence,
    public_primary=true,
  )
}

///|
fn client_prepare_source_computation(
  document : String,
  format : String,
  environment : @program_check.CheckEnvironment,
  publication : String,
  declarations : String?,
  parameters : String?,
  allow_effects : Bool,
  evidence : Array[@context.StageCapacityInput],
  public_primary~ : Bool = false,
) -> ClientSourceComputationBridgeOutcome {
  let catalogs : Array[@program_check.PreparedSourceCatalog] = []
  let lowered = match
    client_program_lower_source(
      document,
      format,
      environment,
      publication,
      declarations,
      public_primary~,
      source_catalog_out=Some(catalogs),
    ) {
    Ok(value) => value
    Err(issue) => return SourcePure(Rejected(issue))
  }
  guard catalogs.length() == 1 && catalogs.get(0) is Some(source_catalog) else {
    return SourcePure(Rejected(SourcePreparation(Publication)))
  }
  client_program_finish_source_computation(
    lowered, environment, source_catalog, parameters, allow_effects, evidence,
  )
}

///|
fn client_program_finish_source_computation(
  lowered : @source_frontend.Lowered,
  environment : @program_check.CheckEnvironment,
  source_catalog : @program_check.PreparedSourceCatalog,
  parameters : String?,
  allow_effects : Bool,
  evidence : Array[@context.StageCapacityInput],
) -> ClientSourceComputationBridgeOutcome {
  let (_, supplied) = match client_program_input("json", parameters) {
    Ok(value) => value
    Err(issue) => return SourcePure(Rejected(issue))
  }
  let limits = client_program_standard_limits()
  let parsed = match client_source_program(lowered) {
    Ok(value) => value
    Err(issue) => return SourcePure(Rejected(issue))
  }
  for stage in @stage_syntax.stages(parsed) {
    if !@stage_syntax.effect_names(stage).is_empty() {
      if !allow_effects {
        return SourcePure(Rejected(Preparation(EffectNotSupported(stage.id))))
      }
      // The static publication is not installed target custody. Until the
      // existing Effect owner consumes that exact original selection, refuse
      // rather than discard it or reconstruct authority from canonical text.
      if lowered.command_selection is Some(_) {
        return SourcePure(
          Rejected(SourcePreparation(CommandTargetOriginalsUnavailable)),
        )
      }
      if lowered.keyed_effect_kind is Some(Upsert | Delete) ||
        lowered.insert_effect {
        // This Source caller has not connected original record capture yet.
        // Keep its explicit refusal distinct from canonical DELETE selection.
        return SourcePure(
          Rejected(SourcePreparation(RecordTargetOriginalsUnavailable)),
        )
      }
      let value = match
        @publication_host.prepare_parsed_client_effect_computation(
          parsed,
          environment,
          supplied,
          evidence,
          client_program_effect_limits(),
          update_targets=lowered.update_targets,
          store_targets=lowered.store_targets,
          command_targets=lowered.command_targets,
          source_catalog=Some(source_catalog),
        ) {
        Ok(value) => value
        Err(issue) => return SourceEffect(EffectRejected(Preparation(issue)))
      }
      match
        @source_frontend.check_array_profile(
          @program_check.effect_program_static_checked_computation(
            @publication_host.prepared_client_effect_computation_candidate(
              value,
            ),
          ),
          max_work=1000000,
          max_slots=100000,
        ) {
        Ok(_) => return SourceEffect(EffectPrepared(value))
        // Source rejection has the parser/lowerer's typed input classification.
        // It never prepares a second computation owner.
        Err(issue) =>
          return SourcePure(Rejected(SourcePreparation(ArrayProfile(issue))))
      }
    }
  }
  SourcePure(
    client_source_checked_array_profile(
      match
        @publication_host.prepare_parsed_effect_free_client_program(
          parsed,
          environment,
          supplied,
          limits,
          source_catalog=Some(source_catalog),
        ) {
        Ok(value) => Prepared(value)
        Err(issue) => Rejected(Preparation(issue))
      },
    ),
  )
}

///|
#export_name("clientProgramSourceComputationPure")
pub fn client_program_source_computation_pure(
  outcome : ClientSourceComputationBridgeOutcome,
) -> ClientProgramBridgeOutcome? {
  match outcome {
    SourcePure(value) => Some(value)
    SourceEffect(_) => None
  }
}

///|
#export_name("clientProgramSourceComputationEffect")
pub fn client_program_source_computation_effect(
  outcome : ClientSourceComputationBridgeOutcome,
) -> ClientEffectProgramBridgeOutcome? {
  match outcome {
    SourcePure(_) => None
    SourceEffect(value) => Some(value)
  }
}

///|
#export_name("clientProgramPrepareSourceComputationWithParameters")
pub fn client_program_prepare_source_computation_with_parameters__js(
  js_arg_0 : String,
  js_arg_1 : String,
  js_arg_2 : @program_check.CheckEnvironment,
  js_arg_3 : String,
  js_arg_4 : String?,
  js_arg_5 : String?,
  js_arg_6 : Bool,
  js_arg_7 : FixedArray[@context.StageCapacityInput],
) -> ClientSourceComputationBridgeOutcome {
  let js_boundary_export_result = client_program_prepare_source_computation_with_parameters(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    Array::from_fixed_array(js_arg_7),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPreparePublicSourceComputationWithParameters")
pub fn client_program_prepare_public_source_computation_with_parameters__js(
  js_arg_0 : String,
  js_arg_1 : String,
  js_arg_2 : @program_check.CheckEnvironment,
  js_arg_3 : String,
  js_arg_4 : String?,
  js_arg_5 : String?,
  js_arg_6 : Bool,
  js_arg_7 : FixedArray[@context.StageCapacityInput],
) -> ClientSourceComputationBridgeOutcome {
  let js_boundary_export_result = client_program_prepare_public_source_computation_with_parameters(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    Array::from_fixed_array(js_arg_7),
  )
  js_boundary_export_result
}

///|
#external
pub type NodePreparedSourceMember

///|
#external
pub type NodePreparedKeyedSource

///|
#external
pub type NodePreparedSourceOriginals

///|
#external
pub type NodePreparedSourceInputs

///|
pub(all) struct NodeSourceInputPreparationPorts {
  prepare : (Int32) -> @js_async.Promise[NodePreparedSourceMember]
  plan_keyed : () -> (NodePreparedSourceMember) -> @js_async.Promise[
    NodePreparedKeyedSource,
  ]
  validate : (NodePreparedSourceMember) -> Unit
  retire : (NodePreparedSourceMember) -> Unit
  retirement_failed : (@node_journal.HostError) -> Unit
  capture : (FixedArray[NodePreparedSourceMember], NodePreparedKeyedSource) -> NodePreparedSourceOriginals
}

///|
extern "js" fn node_prepared_source_has_selection(
  prepared_source : NodePreparedSourceMember,
) -> Bool = "prepared_source => prepared_source.prepared.selection !== undefined"

///|
extern "js" fn node_prepared_source_inputs_empty() -> NodePreparedSourceInputs = "() => ({})"

///|
extern "js" fn node_absent_prepared_keyed_source() -> NodePreparedKeyedSource = "() => undefined"

///|
extern "js" fn node_absent_prepared_source_originals() -> NodePreparedSourceOriginals = "() => undefined"

///|
extern "js" fn node_prepared_source_inputs_one(
  prepared_source : NodePreparedSourceMember,
  keyed : NodePreparedKeyedSource,
  originals : NodePreparedSourceOriginals,
) -> NodePreparedSourceInputs =
  #|(prepared_source, keyed, originals) => ({preparedSource: prepared_source.prepared, preparedSourceAccess: prepared_source.sourceAccess,
  #|  ...(keyed === undefined ? {} : {keyedSource: keyed.dispatch}),
  #|  ...(originals === undefined ? {} : {sourceOriginals: originals})})

///|
extern "js" fn node_prepared_source_inputs_many(
  members : FixedArray[NodePreparedSourceMember],
  originals : NodePreparedSourceOriginals,
) -> NodePreparedSourceInputs =
  #|(members, originals) => ({preparedSources: Object.freeze(members),
  #|  ...(originals === undefined ? {} : {sourceOriginals: originals})})

///|
extern "js" fn reject_node_prepared_source_inputs(
  cause : @node_journal.HostError,
) -> NodePreparedSourceInputs = "cause => Promise.reject(cause)"

///|
priv suberror NodeSourceInputPreparationFailure {
  NodeSourceInputPreparationHostFailure(@node_journal.HostError)
}

///|
fn[T] node_source_input_step(
  action : () -> T,
) -> T raise NodeSourceInputPreparationFailure {
  match @node_journal.attempt(action) {
    Ok(value) => value
    Err(cause) => raise NodeSourceInputPreparationHostFailure(cause)
  }
}

///|
async fn[T] await_node_source_input(
  action : () -> @js_async.Promise[T],
) -> T raise NodeSourceInputPreparationFailure {
  let unavailable = NodeSourceInputPreparationHostFailure(
    @node_journal.coded_error("InstalledSourcePreparationMismatch"),
  )
  let result = @node_journal.await_value(
    action,
    cause => NodeSourceInputPreparationHostFailure(cause),
    unavailable,
  ) catch {
    _ => raise unavailable
  }
  match result {
    Ok(value) => value
    Err(issue) => raise issue
  }
}

///|
fn retire_node_prepared_source(
  ports : NodeSourceInputPreparationPorts,
  prepared_source : NodePreparedSourceMember,
) -> Unit raise NodeSourceInputPreparationFailure {
  if @node_journal.attempt(() => (ports.retire)(prepared_source)) is Err(cause) {
    node_source_input_step(() => (ports.retirement_failed)(cause))
  }
}

///|
#export_name("clientNodePrepareConfiguredSourceInputs")
pub fn client_node_prepare_configured_source_inputs(
  count : Double,
  retain_originals : Bool,
  has_keyed : Bool,
  ports : NodeSourceInputPreparationPorts,
) -> @js_async.Promise[NodePreparedSourceInputs] {
  @js_async.Promise::from_async(() => {
    try {
      guard count == 0.0 || count == 1.0 || count == 2.0 else {
        return reject_node_prepared_source_inputs(
          @node_journal.coded_error("InstalledSourcePreparationMismatch"),
        )
      }
      let keyed = if retain_originals && has_keyed {
        Some(node_source_input_step(ports.plan_keyed))
      } else {
        None
      }
      if count == 0.0 && keyed is None {
        return node_prepared_source_inputs_empty()
      }
      let first = await_node_source_input(() => (ports.prepare)(0))
      if keyed is Some(prepare_keyed) {
        let result = await_node_source_input(() => prepare_keyed(first)) catch {
          NodeSourceInputPreparationHostFailure(cause) => {
            retire_node_prepared_source(ports, first)
            return reject_node_prepared_source_inputs(cause)
          }
        }
        let originals = (ports.capture)([first], result)
        return node_prepared_source_inputs_one(first, result, originals)
      }
      if count == 1.0 {
        let absent_keyed = node_absent_prepared_keyed_source()
        let originals = if retain_originals {
          (ports.capture)([first], absent_keyed)
        } else {
          node_absent_prepared_source_originals()
        }
        return node_prepared_source_inputs_one(first, absent_keyed, originals)
      }
      let mut second = None
      // Before admission only this preparation can retire the members it
      // opened. Preserve the original failure and unwind in reverse order.
      try {
        let prepared_source = await_node_source_input(() => (ports.prepare)(1))
        second = Some(prepared_source)
        let members : FixedArray[NodePreparedSourceMember] = [
          first, prepared_source,
        ]
        for item in members {
          if node_source_input_step(() => {
              node_prepared_source_has_selection(item)
            }) {
            node_source_input_step(() => (ports.validate)(item))
          }
        }
        let originals = if retain_originals {
          (ports.capture)(members, node_absent_prepared_keyed_source())
        } else {
          node_absent_prepared_source_originals()
        }
        node_prepared_source_inputs_many(members, originals)
      } catch {
        NodeSourceInputPreparationHostFailure(cause) => {
          if second is Some(prepared_source) {
            retire_node_prepared_source(ports, prepared_source)
          }
          retire_node_prepared_source(ports, first)
          reject_node_prepared_source_inputs(cause)
        }
      }
    } catch {
      NodeSourceInputPreparationHostFailure(cause) =>
        reject_node_prepared_source_inputs(cause)
    }
  })
}

///|
pub struct NodeSourceReadDecision {
  priv mut original : NodeSubmissionAuthorizationDecision?
}

///|
pub(all) struct NodeSourceReadDecisionKey {
  boundary : String
  subject_cid : String
  connection : String
  resource : String
  operation : String
}

///|
pub(all) struct NodeSourceReadDecisionPorts {
  check_signal : () -> Unit
  authorize : () -> @js_async.Promise[NodeSubmissionAuthorizationDecision]
  assert_account_current : (NodeSubmissionAuthorizationDecision) -> Unit
  release_settled : () -> Unit
}

///|
extern "js" fn node_source_read_decision_field(
  decision : NodeSubmissionAuthorizationDecision,
  field : String,
) -> String = "(decision, field) => decision[field]"

///|
extern "js" fn node_source_read_decision_tuple_field(
  decision : NodeSubmissionAuthorizationDecision,
  field : String,
) -> String = "(decision, field) => decision.tuple[field]"

///|
extern "js" fn reject_node_source_read_decision(
  cause : @node_journal.HostError,
) -> NodeSubmissionAuthorizationDecision = "cause => Promise.reject(cause)"

///|
#export_name("clientNodeSourceReadDecisionNew")
pub fn client_node_source_read_decision_new() -> NodeSourceReadDecision {
  { original: None, }
}

///|
#export_name("clientNodeAuthorizeSourceRead")
pub fn client_node_authorize_source_read(
  state : NodeSourceReadDecision,
  key : NodeSourceReadDecisionKey,
  ports : NodeSourceReadDecisionPorts,
) -> @js_async.Promise[NodeSubmissionAuthorizationDecision] {
  @js_async.Promise::from_async(() => {
    try {
      node_source_input_step(ports.check_signal)
      if state.original is Some(original) &&
        node_source_input_step(() => {
          node_source_read_decision_field(original, "boundary") == key.boundary &&
          node_source_read_decision_field(original, "subjectCid") ==
          key.subject_cid &&
          node_source_read_decision_tuple_field(original, "connection") ==
          key.connection &&
          node_source_read_decision_tuple_field(original, "resource") ==
          key.resource &&
          node_source_read_decision_tuple_field(original, "operation") ==
          key.operation
        }) {
        node_source_input_step(() => (ports.assert_account_current)(original))
        return original
      }
      let outcome = @node_journal.await_value(
        ports.authorize,
        cause => cause,
        @node_journal.coded_error("InstalledSourceDecisionUnavailable"),
      )
      if outcome is Ok(original) {
        state.original = Some(original)
      }
      // The retained original still supplies the live Account check. It does
      // not keep the authorization gate's completed callback cache charged.
      node_source_input_step(ports.release_settled)
      match outcome {
        Ok(original) => original
        Err(cause) => reject_node_source_read_decision(cause)
      }
    } catch {
      NodeSourceInputPreparationHostFailure(cause) =>
        reject_node_source_read_decision(cause)
      _ =>
        reject_node_source_read_decision(
          @node_journal.coded_error("InstalledSourceDecisionUnavailable"),
        )
    }
  })
}
