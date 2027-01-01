///|
pub(all) struct Limits {
  max_work : Int32
  max_inputs : Int32
  max_views : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  WorkLimit
  InputLimit
  ViewLimit
  InvalidSourceReference
  DuplicateSelector(String)
  Unresolved
  Ambiguous(Array[String])
}

///|
pub(all) struct Issue {
  kind : IssueKind
  source : @decode.Cursor?
  priv unresolved_selector : UnresolvedSelector?
}

///|
#derive(Eq, Debug)
pub(all) enum Selection {
  Explicit
  SoleView
}

///|
priv struct Owner {
  inputs : @inputs.Inputs
  catalog : @environment.SourceRequestContracts
}

///|
priv struct View {
  name : String
  cid : String
  contract : @environment.SourceViewRequestContract
}

///|
struct ResolvedInput {
  owner : Owner
  declaration : @inputs.Declaration
  selected : View
  selection : Selection
}

///|
struct Resolved {
  owner : Owner
  entries : Array[ResolvedInput]
  work : Int32
}

///|
priv struct Budget {
  mut work : Int32
}

///|
priv suberror Stop {
  Stop(Issue)
}

///|
fn resource_address(
  reference : String,
  connector : String,
  view : String,
  at : @decode.Cursor?,
) -> String raise Stop {
  let prefix = "connector://" + connector + "/"
  let suffix = "#" + view
  if reference.length() <= prefix.length() + suffix.length() {
    fail(InvalidSourceReference, at)
  }
  let start = prefix.length()
  let end = reference.length() - suffix.length()
  if reference[0:start].to_owned() != prefix ||
    reference[end:reference.length()].to_owned() != suffix {
    fail(InvalidSourceReference, at)
  }
  reference[start:end].to_owned()
}

///|
fn[T] fail(kind : IssueKind, source : @decode.Cursor?) -> T raise Stop {
  raise Stop({ kind, source, unresolved_selector: None, })
}

///|
fn charge(b : Budget, n : Int32, source : @decode.Cursor?) -> Unit raise Stop {
  if n > b.work {
    fail(WorkLimit, source)
  }
  b.work -= n
}

///|
fn text(
  obj : @decode.ObjectView,
  key : String,
  b : Budget,
) -> String raise Stop {
  let c = @decode.required(obj, key).unwrap()
  let name = @decode.text(c).unwrap()
  charge(b, name.length(), Some(c))
  match @unicode.normalize_nfc_lf(name) {
    Ok(name) => name
    Err(_) => fail(InvalidSourceReference, Some(c))
  }
}

///|
fn candidate_names(
  candidates : Array[View],
  b : Budget,
  at : @decode.Cursor?,
) -> Array[String] raise Stop {
  let n = candidates.length()
  charge(b, n, at)
  charge(b, n, at)
  let mut names = candidates.map(v => v.name)
  let mut buffer = names.copy()
  let mut width = 1
  while width < n {
    let mut start = 0
    while start < n {
      let mid = start + (if width < n - start { width } else { n - start })
      let end = mid + (if width < n - mid { width } else { n - mid })
      let mut left = start
      let mut right = mid
      for out in start..<end {
        charge(b, 1, at)
        let take_left = if right == end {
          true
        } else if left == mid {
          false
        } else {
          charge(b, names[left].length(), at)
          charge(b, names[right].length(), at)
          @unicode.compare_utf16(names[left], names[right]) <= 0
        }
        if take_left {
          buffer[out] = names[left]
          left += 1
        } else {
          buffer[out] = names[right]
          right += 1
        }
      }
      start = end
    }
    let prior = names
    names = buffer
    buffer = prior
    if width > n / 2 {
      break
    }
    width *= 2
  }
  names
}

///|
/// Resolves all authored SourceView inputs against the complete supplied typed
/// Catalog view set. This does not select permissions, read modes or requests.
/// Work includes the preceding sourceview_input collection, plus this pass.
pub fn resolve(
  inputs : @inputs.Inputs,
  catalog : @environment.SourceRequestContracts,
  limits : Limits,
) -> Result[Resolved, Issue] {
  resolve_owned(inputs, catalog, limits)
}

///|
/// Observe the SAME resolver's newly charged selection work, including partial
/// typed refusal. Its existing Budget inherits the completed collection work;
/// that prefix remains in work(Resolved) but is NOT performed or debited again
/// by this observation. An inherited prefix which does not fit issues zero new
/// work. This is neither CPU, invocation counting nor a capacity grant.
pub fn observe_resolve(
  inputs : @inputs.Inputs,
  catalog : @environment.SourceRequestContracts,
  limits : Limits,
) -> (Result[Resolved, Issue], Int32) {
  let spent = Ref(0)
  let result = resolve_owned(inputs, catalog, limits, work_out=Some(spent))
  (result, spent.val)
}

///|
pub fn resolution_observation_control_extent() -> @shape.CollectionConstructionExtent {
  @shape.int_work_observation_construction_extent()
}

///|
fn resolve_owned(
  inputs : @inputs.Inputs,
  catalog : @environment.SourceRequestContracts,
  limits : Limits,
  work_out~ : Ref[Int32]? = None,
) -> Result[Resolved, Issue] {
  if resolution_limits_invalid(limits) {
    return Err({ kind: InvalidLimits, source: None, unresolved_selector: None, })
  }
  let count = @inputs.count(inputs)
  if count > limits.max_inputs {
    return Err({ kind: InputLimit, source: None, unresolved_selector: None, })
  }
  let view_count = @environment.source_request_usage(catalog).2
  if view_count > limits.max_views {
    return Err({ kind: ViewLimit, source: None, unresolved_selector: None, })
  }
  let b = { work: limits.max_work, }
  let owner = { inputs, catalog, }
  let entries = []
  let inherited = @inputs.work(inputs)
  let result = try {
    charge(b, inherited, None)
    let (groups, exact) = index_source_request_views(catalog, view_count, b)
    // No permission, request-shape, read-mode or downstream-type filtering.
    for i in 0..<count {
      let declaration = @inputs.at(inputs, i).unwrap()
      let at = Some(declaration.source)
      charge(b, 1, at)
      for name in [declaration.connector, declaration.resource] {
        charge(b, name.length(), at)
      }
      let (selected, selection) = match declaration.view {
        Some(name) => {
          charge(b, name.length(), at)
          match exact.get((declaration.connector, declaration.resource, name)) {
            Some(view) => (view, Explicit)
            None => {
              // Failure-only object indexing retains the explicit selector span.
              charge(b, @decode.object_length(declaration.source).unwrap(), at)
              let obj = @decode.open_object(declaration.source).unwrap()
              fail_unresolved_selector(
                owner,
                declaration,
                @decode.lookup(obj, "view").unwrap(),
              )
            }
          }
        }
        None => {
          let candidates = match
            groups.get((declaration.connector, declaration.resource)) {
            Some(v) => v
            None =>
              fail_unresolved_selector(owner, declaration, declaration.source)
          }
          if candidates.length() != 1 {
            fail(Ambiguous(candidate_names(candidates, b, at)), at)
          }
          (candidates[0], SoleView)
        }
      }
      entries.push({ owner, declaration, selected, selection, })
    }
    Ok({ owner, entries, work: limits.max_work - b.work, })
  } catch {
    Stop(e) => Err(e)
  }
  if work_out is Some(output) {
    output.val = if inherited <= limits.max_work {
      limits.max_work - inherited - b.work
    } else {
      0
    }
  }
  result
}

///|
fn index_source_request_views(
  catalog : @environment.SourceRequestContracts,
  view_count : Int32,
  b : Budget,
) -> (Map[(String, String), Array[View]], Map[(String, String, String), View]) raise Stop {
  let groups : Map[(String, String), Array[View]] = Map([])
  let exact : Map[(String, String, String), View] = Map([])
  let policies = @environment.value_contract_policies(
    @environment.source_view_shape_values(
      @environment.read_mode_shapes(
        @environment.carrier_schema_modes(
          @environment.source_request_carriers(catalog),
        ),
      ),
    ),
  )

  for i in 0..<view_count {
    let contract = @environment.source_request_at(catalog, i).unwrap()
    let root = @environment.member_body(
      @environment.source_request_member(contract),
    )
    charge(b, @decode.object_length(root).unwrap() + 1, Some(root))
    let obj = @decode.open_object(root).unwrap()
    let connector = text(obj, "connector_id", b)
    let name = text(obj, "view_id", b)
    let cid = text(obj, "contract_cid", b)
    let policy = @environment.source_view_data_policy(
      @environment.source_view_policy(
        policies,
        @environment.source_request_member(contract),
      ).unwrap(),
    )
    let reference = @environment.data_policy_source(policy)
    charge(b, reference.length(), Some(root))
    let resource = resource_address(reference, connector, name, Some(root))
    let view = { name, cid, contract, }
    if exact.contains((connector, resource, name)) {
      fail(DuplicateSelector(name), Some(root))
    }
    exact[(connector, resource, name)] = view
    match groups.get((connector, resource)) {
      Some(group) => group.push(view)
      None => groups[(connector, resource)] = [view]
    }
  }
  (groups, exact)
}

///|
/// Select the one published listing addressed by these connection aliases.
/// Aliases of the same admitted view do not create a second listing.
pub fn resolve_file_listing_alias(
  aliases : ArrayView[@decode.Cursor],
  catalog : @environment.SourceRequestContracts,
  limits : Limits,
) -> Result[(Int32?, Int32), Issue] {
  if resolution_limits_invalid(limits) {
    return Err({ kind: InvalidLimits, source: None, unresolved_selector: None, })
  }
  let view_count = @environment.source_request_usage(catalog).2
  if view_count > limits.max_views {
    return Err({ kind: ViewLimit, source: None, unresolved_selector: None, })
  }
  if aliases.length() > limits.max_inputs {
    return Err({ kind: InputLimit, source: None, unresolved_selector: None, })
  }
  let b = { work: limits.max_work, }
  try {
    let (groups, exact) = index_source_request_views(catalog, view_count, b)
    let mut found : (Int32, View)? = None
    for i, source in aliases {
      guard @decode.object_length(source) is Some(fields) &&
        @decode.open_object(source) is Ok(object) else {
        continue
      }
      let at = Some(source)
      charge(b, fields + 1, at)
      guard @decode.lookup(object, "connector") is Some(connector_field) &&
        @decode.text(connector_field) is Ok(_) &&
        @decode.lookup(object, "resource") is Some(resource_field) &&
        @decode.text(resource_field) is Ok(_) else {
        continue
      }
      let connector = text(object, "connector", b)
      let resource = text(object, "resource", b)
      let selected = match @decode.lookup(object, "view") {
        Some(field) if @decode.text(field) is Ok(_) =>
          exact.get((connector, resource, text(object, "view", b)))
        Some(_) => None
        None =>
          match groups.get((connector, resource)) {
            Some([view]) => Some(view)
            _ => None
          }
      }
      guard selected is Some(view) &&
        @environment.source_request_file_listing(view.contract) is Some(_) else {
        continue
      }
      match found {
        Some((_, previous)) if previous.cid != view.cid =>
          fail(Ambiguous([previous.name, view.name]), at)
        Some(_) => ()
        None => found = Some((i, view))
      }
    }
    Ok((found.map(item => item.0), limits.max_work - b.work))
  } catch {
    Stop(issue) => Err(issue)
  }
}

///|
fn resolution_limits_invalid(limits : Limits) -> Bool {
  limits.max_work < 0 || limits.max_inputs < 0 || limits.max_views < 0
}

///|
// Same original inherited-prefix convention used by construction and metadata.
// This is the maximum NEW work, never another debit of completed collection.
fn resolution_work_after_prefix(inherited : Int32, maximum : Int32) -> Int32 {
  if inherited > maximum {
    0
  } else {
    maximum - inherited
  }
}

///|
pub fn resolution_work_bound(inputs : @inputs.Inputs, maximum : Int32) -> Int32 {
  if maximum < 0 {
    0
  } else {
    resolution_work_after_prefix(@inputs.work(inputs), maximum)
  }
}

///|
pub fn inputs(v : Resolved) -> @inputs.Inputs {
  v.owner.inputs
}

///|
pub fn catalog(v : Resolved) -> @environment.SourceRequestContracts {
  v.owner.catalog
}

///|
pub fn work(v : Resolved) -> Int32 {
  v.work
}

///|
pub fn count(v : Resolved) -> Int32 {
  v.entries.length()
}

///|
pub fn at(v : Resolved, i : Int32) -> ResolvedInput? {
  v.entries.get(i)
}

///|
pub fn declaration(v : ResolvedInput) -> @inputs.Declaration {
  v.declaration
}

///|
pub fn input_owner(v : ResolvedInput) -> @inputs.Inputs {
  v.owner.inputs
}

///|
pub fn catalog_owner(v : ResolvedInput) -> @environment.SourceRequestContracts {
  v.owner.catalog
}

///|
pub fn selected_contract(
  v : ResolvedInput,
) -> @environment.SourceViewRequestContract {
  v.selected.contract
}

///|
pub fn selected_name(v : ResolvedInput) -> String {
  v.selected.name
}

///|
pub fn selected_cid(v : ResolvedInput) -> String {
  v.selected.cid
}

///|
pub fn selection(v : ResolvedInput) -> Selection {
  v.selection
}

///|
pub fn completion_rule(v : ResolvedInput) -> String? {
  match v.selection {
    Explicit => None
    SoleView => Some("actql.source.sole-view-completion")
  }
}
