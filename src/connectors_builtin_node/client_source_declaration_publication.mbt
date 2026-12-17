///|
#external
pub type NodeSourceDeclarationSelection

///|
extern "js" fn node_source_declaration_profile_wire(
  selection : NodeSourceDeclarationSelection,
) -> String = "selection => selection.profileWire"

///|
extern "js" fn node_source_declaration_binding(
  selection : NodeSourceDeclarationSelection,
) -> NodeRunRequestValue = "selection => selection.binding"

///|
extern "js" fn node_source_declaration_own_fields(
  value : NodeRunRequestValue,
) -> NodeRunRequestValue = "value => value === null || typeof value !== 'object' ? undefined : Object.getOwnPropertyDescriptors(value)"

///|
extern "js" fn node_source_declaration_field_matches(
  binding : NodeRunRequestValue,
  fields : NodeRunRequestValue,
  name : String,
) -> Bool =
  #|(binding, fields, name) => {
  #|  const observed = fields[name];
  #|  const original = binding.originals[name];
  #|  return observed === undefined ? original === undefined
  #|    : Object.hasOwn(observed, 'value') && observed.value === original;
  #|}

///|
fn node_source_declaration_issue(
  issue : @source_publication.SourceDeclarationPublicationIssue,
) -> String {
  match issue {
    Closed => "InstalledSourcePublicationClosed"
    ForeignBinding => "ForeignInstalledSourcePublicationBinding"
    ChangedProfile => "InstalledSourcePublicationChanged"
  }
}

///|
#export_name("clientOpenSourceDeclarationPublication")
pub fn client_open_source_declaration_publication(
  request_id : String,
) -> @source_publication.SourceDeclarationPublication[NodeRunRequestValue] {
  @source_publication.new_source_declaration_publication(request_id)
}

///|
#export_name("clientSourceDeclarationPublicationId")
pub fn client_source_declaration_publication_id(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
) -> String {
  request.request_id()
}

///|
#export_name("clientRequireSourceDeclarationPublication")
pub fn client_require_source_declaration_publication(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
  before_check : () -> Unit,
  observed : NodeRunRequestValue,
) -> String {
  let current = request.require_current(before_check, binding => {
    let fields = node_source_declaration_own_fields(observed)
    !node_run_request_missing(fields) &&
    @source_publication.source_declaration_bindings_match(name => {
      node_source_declaration_field_matches(binding, fields, name)
    })
  })
  match current {
    Ok(_) => ""
    Err(issue) => node_source_declaration_issue(issue)
  }
}

///|
#export_name("clientObserveSourceDeclarationProfile")
pub fn client_observe_source_declaration_profile(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
  profile_wire : String,
) -> String {
  match request.observe_profile(profile_wire) {
    Ok(_) => ""
    Err(issue) => node_source_declaration_issue(issue)
  }
}

///|
#export_name("clientInvalidateSourceDeclarationObservation")
pub fn client_invalidate_source_declaration_observation(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
) -> Unit {
  request.observation_failed()
}

///|
#export_name("clientRetireSourceDeclarationPublication")
pub fn client_retire_source_declaration_publication(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
) -> Unit {
  request.retire()
}

///|
async fn[T] await_node_source_declaration(
  action : () -> @js_async.Promise[T],
) -> Result[T, @node_journal.HostError] noraise {
  let unavailable = @node_journal.coded_error(
    node_source_declaration_issue(Closed),
  )
  @node_journal.await_value(action, error => error, unavailable) catch {
    _ => Err(unavailable)
  }
}

///|
extern "js" fn reject_node_source_declaration(
  cause : @node_journal.HostError,
) -> NodeRunRequestValue = "cause => Promise.reject(cause)"

///|
#export_name("clientRunSourceDeclarationPublication")
pub fn client_run_source_declaration_publication(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
  prepare : () -> @js_async.Promise[NodeSourceDeclarationSelection],
  publish : (NodeRunRequestValue) -> @js_async.Promise[NodeRunRequestValue],
  observe : (NodeRunRequestValue) -> @js_async.Promise[Unit],
) -> @js_async.Promise[NodeRunRequestValue] {
  @js_async.Promise::from_async(() => {
    let outcome = request.execute(
      () => {
        await_node_source_declaration(prepare).map(selection => {
          (
            node_source_declaration_profile_wire(selection),
            node_source_declaration_binding(selection),
          )
        })
      },
      binding => await_node_source_declaration(() => publish(binding)),
      binding => await_node_source_declaration(() => observe(binding)),
      () => @node_journal.coded_error(node_source_declaration_issue(Closed)),
    )
    match outcome {
      Ok(value) => value
      Err(cause) => reject_node_source_declaration(cause)
    }
  })
}
