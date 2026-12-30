///|
/// Prepare the same checked task sequences for physical acquisition and
/// downstream Local compute. No Run or physical provider starts here.
pub fn prepare_client_local_sequences(
  prepared : @publication_host.PreparedClientProgram,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  task_count~ : Int32? = None,
  retained_input_rows~ : (@strategy.RetainedTaskProjection, Int32)? = None,
) -> Array[@execution.GeneratedSequence]? {
  prepare_client_local_sequences_owned(
    Pure(prepared),
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    task_count~,
    retained_input_rows~,
    complete_input_rows=None,
  ).to_option()
}

///|
/// The Effectful caller retains its checked Effect closure while the same
/// physical sequence preparation handles the acquired root and Local tasks.
pub fn prepare_client_effect_local_sequences(
  prepared : @publication_host.PreparedClientEffectComputation,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  task_count~ : Int32? = None,
) -> Array[@execution.GeneratedSequence]? {
  prepare_client_local_sequences_owned(
    Effect(prepared),
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    task_count~,
    complete_input_rows=None,
  ).to_option()
}

///|
priv enum ClientLocalSequenceOwner {
  Pure(@publication_host.PreparedClientProgram)
  Effect(@publication_host.PreparedClientEffectComputation)
}

///|
/// The same admitted invocation and request bind immutable sequence copies;
/// no clock is read and no selected provider or physical capacity is issued.
pub fn prepare_client_effect_local_sequences_at_query_time(
  prepared : @publication_host.PreparedClientEffectComputation,
  original : @publication_host.ClientQueryTimePreparation,
  request : @publication_host.ClientRequestIdentity,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> Array[@execution.GeneratedSequence]? {
  prepare_client_local_sequences_owned(
    Effect(prepared),
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    query_time=Some((original, request)),
    complete_input_rows=None,
  ).to_option()
}

///|
fn client_local_owner_sequence_limits(
  value : ClientLocalSequenceOwner,
) -> @lower.SequenceLimits {
  match value {
    Pure(prepared) =>
      @publication_host.prepared_client_values_sequence_limits(prepared)
    Effect(prepared) =>
      @publication_host.prepared_client_effect_sequence_limits(prepared)
  }
}

///|
/// Prepare the exact pure Relation prefix consumed by an installed Infer.
/// The acquisition remains outside the generated Compute sequence, while
/// both halves retain the original bound Program invocation.
pub fn prepare_client_infer_prefix(
  prepared : @publication_host.PreparedClientProgram,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body~ : String? = None,
  ordered_body~ : String? = None,
) -> @execution.GeneratedSequence? {
  guard @publication_host.client_infer_prefix_owner(prepared, task, step)
    is Some(_) ||
    @publication_host.client_acquired_infer_prefix_owner(prepared, task, step)
    is Some(_) else {
    return None
  }
  prepare_client_local_sequences_owned(
    Pure(prepared),
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    task_count=Some(1),
    infer_prefix=Some((task, step - 1)),
    complete_input_rows=None,
  )
  .to_option()
  .bind(sequences => sequences.get(0))
}

///|
/// Serialization uses the same registry, contexts and bounded Local prefix
/// preparation. This empty-input entry must not admit an acquired Source.
pub fn prepare_client_serialization_prefix(
  prepared : @publication_host.PreparedClientProgram,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
) -> @execution.GeneratedSequence? {
  let graph = @publication_host.prepared_client_graph(prepared)
  guard @strategy.graph_task_owner(graph, task) is Some(owner) &&
    @pipeline.input_count(@lower.pipeline(@lower.bound_preparation(owner))) == 0 else {
    return None
  }
  prepare_client_serialization_prefix_owned(
    Pure(prepared),
    task,
    step,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    query_time~,
  )
}

///|
/// Select only the checked Compute after the original acquisition capture.
/// The caller must supply that capture through exact operation input bindings.
pub fn prepare_client_acquired_serialization_prefix(
  prepared : @publication_host.PreparedClientProgram,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
) -> @execution.GeneratedSequence? {
  if @publication_host.select_client_single_keyed_acquisition(prepared)
    is Ok(Some(keyed)) {
    // A split task ordinal is not the Direct acquisition coordinate. Retain
    // the same checked JOIN-to-Serialize path and select only the prefix after
    // its actual capture; no acquisition operation is executed a second time.
    guard @publication_host.client_keyed_acquisition_reaches_serialization(
        prepared, keyed, task, step,
      ) &&
      @publication_host.client_keyed_direct_acquisition_coordinates(keyed)
      is Some((_, input, direct_task)) &&
      (match query_time {
        None =>
          @publication_host.prepare_client_query_acquisition(
            prepared, direct_task, input,
          )
        Some((original, request)) =>
          @publication_host.prepare_client_query_acquisition_at_query_time(
            prepared, direct_task, input, original, request,
          )
      })
      is Ok(query) &&
      @sourceviews.query_acquisition_capture(query) is @pipeline.Step(capture) else {
      return None
    }
    return prepare_client_serialization_prefix_from_input(
      Pure(prepared),
      task,
      step,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
      CapturedRelationRange(capture + 1),
      query_time,
    )
  }
  if task == 1 {
    // The checked Stage producer is bound at runtime by bind_captured_source;
    // this is preparation of its consumer, not replay of the Source task.
    let graph = @publication_host.prepared_client_graph(prepared)
    guard @strategy.graph_task_count(graph) == 2 &&
      @strategy.graph_captured_prefix(graph) == 1 &&
      @strategy.graph_task_input_count(graph, task) == Some(1) else {
      return None
    }
    return prepare_client_serialization_prefix_owned(
      Pure(prepared),
      task,
      step,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
      query_time~,
    )
  }
  guard (match query_time {
      None =>
        @publication_host.prepare_client_query_acquisition(prepared, task, 0)
      Some((original, request)) =>
        @publication_host.prepare_client_query_acquisition_at_query_time(
          prepared, task, 0, original, request,
        )
    })
    is Ok(query) &&
    @sourceviews.query_acquisition_capture(query) is @pipeline.Step(capture) else {
    return None
  }
  prepare_client_serialization_prefix_from_input(
    Pure(prepared),
    task,
    step,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    CapturedRelationRange(capture + 1),
    query_time,
  )
}

///|
/// Prepare the original Effect task's bounded prefix for its Content family.
/// DAG producer reads remain bound to this same receiver; this entry performs
/// no acquisition, generation, task reservation or Effect approval.
pub fn prepare_client_effect_serialization_prefix(
  prepared : @publication_host.PreparedClientEffectComputation,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> @execution.GeneratedSequence? {
  prepare_client_effect_content_prefix(
    prepared, task, step, installed_contracts, values_body, fragment_body, ordered_body,
  ).map(value => value.1)
}

///|
fn prepare_client_effect_content_prefix(
  prepared : @publication_host.PreparedClientEffectComputation,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> (@lower.PreparedSerialization, @execution.GeneratedSequence)? {
  if @publication_host.prepared_client_effect_serialization_occurrences(
      prepared,
    ) !=
    [(task, step)] {
    return None
  }
  guard @publication_host.prepare_client_effect_serialization(
      prepared,
      task,
      step,
      max_work=10000,
    )
    is Ok(barrier) else {
    return None
  }
  prepare_managed_client_serialization_prefix(
    Effect(prepared),
    task,
    barrier,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
  ).map(prefix => (barrier, prefix))
}

///|
fn prepare_client_serialization_prefix_owned(
  prepared : ClientLocalSequenceOwner,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
) -> @execution.GeneratedSequence? {
  prepare_client_serialization_prefix_from_input(
    prepared,
    task,
    step,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    CheckedRelationPrefix,
    query_time,
  )
}

///|
priv enum ClientSerializationPrefixInput {
  CheckedRelationPrefix
  CapturedRelationRange(Int32)
  CheckedRelationPredecessor(Int32)
}

///|
// This family receives the checked predecessor's completed Relation during
// execution. Independent prefixes still compute their own checked input.
fn prepare_managed_client_serialization_prefix(
  prepared : ClientLocalSequenceOwner,
  task : Int32,
  barrier : @lower.PreparedSerialization,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> @execution.GeneratedSequence? {
  let graph = installed_managed_owner_graph(prepared)
  let input = match
    @publication_host.client_serialization_relation_producer(
      graph, task, barrier,
    ) {
    Some((_, step)) => CheckedRelationPredecessor(step)
    None => CheckedRelationPrefix
  }
  prepare_bound_client_serialization_prefix(
    prepared,
    task,
    barrier,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    input,
    None,
  )
}

///|
fn prepare_client_serialization_prefix_from_input(
  prepared : ClientLocalSequenceOwner,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  input : ClientSerializationPrefixInput,
  query_time : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )?,
) -> @execution.GeneratedSequence? {
  let barrier = match prepared {
    Pure(value) =>
      @publication_host.prepare_client_serialization(
        value,
        task,
        step,
        max_work=10000,
      )
    Effect(value) =>
      @publication_host.prepare_client_effect_serialization(
        value,
        task,
        step,
        max_work=10000,
      )
  }
  guard barrier is Ok(barrier) else { return None }
  prepare_bound_client_serialization_prefix(
    prepared, task, barrier, installed_contracts, values_body, fragment_body, ordered_body,
    input, query_time,
  )
}

///|
fn prepare_bound_client_serialization_prefix(
  prepared : ClientLocalSequenceOwner,
  task : Int32,
  barrier : @lower.PreparedSerialization,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  input : ClientSerializationPrefixInput,
  query_time : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )?,
) -> @execution.GeneratedSequence? {
  let graph = installed_managed_owner_graph(prepared)
  let step = @lower.serialization_step(barrier)
  let selected = @strategy.graph_task_selected_step(graph, task)
  guard @strategy.graph_task_owner(graph, task) is Some(owner) &&
    physical_equal(owner, @lower.serialization_owner(barrier)) &&
    !(selected is Some(index) && index != step) &&
    @pipeline.serialization_order_input(@lower.serialization_order(barrier))
    is @pipeline.Step(source) &&
    source >= 0 &&
    source < step else {
    return None
  }
  let terminal = if @pipeline.serialization_sort(
      @lower.serialization_checked(barrier),
    )
    is Some(_) {
    step
  } else {
    source
  }
  let producer = match input {
    CheckedRelationPredecessor(step) => Some(step)
    CheckedRelationPrefix | CapturedRelationRange(_) => None
  }
  guard prepare_client_local_sequences_owned(
      prepared,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
      task_count=Some(task + 1),
      selected_task=Some(task),
      infer_prefix=Some((task, terminal)),
      serialization_input=Some((task, barrier, producer)),
      query_time~,
      complete_input_rows=None,
    )
    .to_option()
    .bind(sequences => sequences.get(0))
    is Some(prefix) else {
    return None
  }
  match input {
    CheckedRelationPrefix | CheckedRelationPredecessor(_) => Some(prefix)
    CapturedRelationRange(first) =>
      @execution.select_generated_sequence_range(prefix, first, terminal)
  }
}

///|
/// Prepare only the Compute suffix for the same installed Infer occurrence.
/// The acquisition marker is retained for coordinates, never selected for
/// execution. Its completed output must be supplied through exact bindings.
pub fn prepare_client_infer_suffix(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body~ : String? = None,
  ordered_body~ : String? = None,
) -> @execution.GeneratedSequence? {
  guard @publication_host.client_infer_prefix_owner(prepared, 0, step)
    is Some(_) ||
    @publication_host.client_acquired_infer_prefix_owner(prepared, 0, step)
    is Some(_) else {
    return None
  }
  prepare_client_local_sequences_owned(
    Pure(prepared),
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    task_count=Some(1),
    infer_suffix=Some((0, step)),
    complete_input_rows=None,
  )
  .to_option()
  .bind(sequences => sequences.get(0))
}

///|
pub fn prepare_client_composed_infer_prefix(
  prepared : @publication_host.PreparedClientProgram,
  occurrence : @publication_host.ClientInferOccurrence,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body~ : String? = None,
  ordered_body~ : String? = None,
) -> @execution.GeneratedSequence? {
  if !@publication_host.client_infer_occurrence_matches(occurrence, prepared) {
    return None
  }
  prepare_owned_infer_segment(
    Pure(prepared),
    occurrence,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    false,
  )
}

///|
pub fn prepare_client_composed_infer_suffix(
  prepared : @publication_host.PreparedClientProgram,
  occurrence : @publication_host.ClientInferOccurrence,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body~ : String? = None,
  ordered_body~ : String? = None,
) -> @execution.GeneratedSequence? {
  if !@publication_host.client_infer_occurrence_matches(occurrence, prepared) {
    return None
  }
  prepare_owned_infer_segment(
    Pure(prepared),
    occurrence,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    true,
  )
}

///|
fn prepare_owned_infer_segment(
  prepared : ClientLocalSequenceOwner,
  occurrence : @publication_host.ClientInferOccurrence,
  registry : ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  suffix : Bool,
) -> @execution.GeneratedSequence? {
  let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  if step < 1 {
    return None
  }
  prepare_client_local_sequences_owned(
    prepared,
    registry,
    values,
    fragment,
    ordered,
    selected_task=Some(task),
    infer_prefix=if suffix { None } else { Some((task, step - 1)) },
    infer_suffix=if suffix { Some((task, step)) } else { None },
    complete_input_rows=None,
  )
  .to_option()
  .bind(sequences => sequences.get(0))
}

///|
/// The original checked acquisition determines its input and capture prefix.
/// Other inputs and downstream consumers stay in the same Program, but are
/// neither required nor executed by this physical acquisition preparation.
fn prepare_client_query_acquisition_prefix(
  prepared : ClientLocalSequenceOwner,
  task : Int32,
  source_index : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  registered_rows~ : ClientQueryRowBound? = None,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
) -> (@execution.GeneratedSequence, @sourceviews.QueryAcquisition)? {
  let query = match (prepared, query_time) {
    (Pure(value), Some((original, request))) =>
      @publication_host.prepare_client_query_acquisition_at_query_time(
        value, task, source_index, original, request,
      )
    (Effect(value), Some((original, request))) =>
      @publication_host.prepare_client_effect_query_acquisition_at_query_time(
        value, task, source_index, original, request,
      )
    (Pure(value), None) =>
      @publication_host.prepare_client_query_acquisition(
        value, task, source_index,
      )
    (Effect(value), None) =>
      @publication_host.prepare_client_effect_query_acquisition(
        value, task, source_index,
      )
  }
  guard query is Ok(query) &&
    @sourceviews.query_acquisition_capture(query) is @pipeline.Step(capture) else {
    return None
  }
  prepare_client_local_sequences_owned(
    prepared,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    task_count=Some(task + 1),
    selected_task=Some(task),
    infer_prefix=Some((task, capture)),
    acquisition_source=Some((task, source_index)),
    registered_rows~,
    query_time~,
    complete_input_rows=None,
  )
  .to_option()
  .bind(sequences => sequences.get(0))
  .map(sequence => (sequence, query))
}

///|
/// Prepare metadata for an authenticated saved pre-INFER output. Earlier
/// producer coordinates are non-executable boundaries, not a replay prefix.
fn prepare_client_restored_serialization_sequence(
  prepared : @publication_host.PreparedClientProgram,
  occurrence : @publication_host.ClientInferOccurrence,
  serialization_step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> @execution.GeneratedSequence? {
  let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let graph = @publication_host.prepared_client_graph(prepared)
  guard @strategy.graph_task_owner(graph, task) is Some(owner) &&
    physical_equal(
      owner,
      @publication_host.client_infer_occurrence_preparation(occurrence),
    ) else {
    return None
  }
  prepare_client_local_sequences_owned(
    Pure(prepared),
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    task_count=Some(task + 1),
    selected_task=Some(task),
    infer_prefix=Some((task, step - 1)),
    serialization_restore=Some((task, serialization_step, step)),
    complete_input_rows=None,
  )
  .to_option()
  .bind(sequences => sequences.get(0))
}

///|
priv struct LocalSequenceFragmentInventory {
  sequence : @lower.PreparedSequence
  rows : Int64
  contexts : Array[@execution.FragmentRuntimeContext]
}

///|
const LOCAL_SEQUENCE_CONSTRUCTION_WORK : Int32 = 100000

///|
const LOCAL_SEQUENCE_CONSTRUCTION_ENTRIES : Int32 = 10000

///|
fn prepare_client_local_sequences_owned(
  prepared : ClientLocalSequenceOwner,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  task_count~ : Int32? = None,
  source_free_max_work~ : Int32? = None,
  infer_prefix~ : (Int32, Int32)? = None,
  infer_suffix~ : (Int32, Int32)? = None,
  selected_task~ : Int32? = None,
  acquisition_source~ : (Int32, Int32)? = None,
  registered_rows~ : ClientQueryRowBound? = None,
  compute_rows~ : InstalledComputeRows? = None,
  complete_input_rows~ : ((Int32) -> Int32?)?,
  retained_input_rows~ : (@strategy.RetainedTaskProjection, Int32)? = None,
  serialization_input~ : (Int32, @lower.PreparedSerialization, Int32?)? = None,
  serialization_restore~ : (Int32, Int32, Int32)? = None,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
  compilation_limits~ : @publication_host.ClientPureCompilationLimits? = None,
  observe_fragments~ : ((Int32) -> Unit)? = None,
) -> Result[Array[@execution.GeneratedSequence], ClientInstalledManagedRunIssue] {
  guard client_local_sequence_selection_matches(
    installed_contracts, values_body, fragment_body, ordered_body,
  ) else {
    return Err(Unsupported)
  }
  let admitted = installed_contracts.original.value
  let contracts = admitted.contracts
  let fragment_contract = match fragment_body {
    None => None
    Some(_) => admitted.fragment_contract
  }
  let ordered_contract = match ordered_body {
    None => None
    Some(_) => admitted.ordered_contract
  }
  // The Fragment consumes the same row domain admitted for this original
  // task owner. A larger Values profile must not revert to the default 100
  // after the first Values step; all other Fragment budgets stay independent.
  let owner_fragment_rows = client_local_owner_sequence_limits(prepared).max_rows.to_int64()
  let physical : @execution.RegistryLimits = match compilation_limits {
    Some(original) =>
      {
        max_body_bytes: original.max_wire_bytes,
        max_body_nodes: original.max_nodes,
        max_body_depth: original.max_depth,
      }
    None =>
      { max_body_bytes: 100000, max_body_nodes: 10000, max_body_depth: 100, }
  }
  // The Request already retains this exact compiler codec and selected work.
  // These rejection bounds allocate nothing and never replace body admission.
  let preparation_work = match compilation_limits {
    Some(_) => client_local_source_free_max_work(source_free_max_work).unwrap()
    None => 100000
  }
  // Generated-sequence and QueryTime APIs take wiring work and entry counts,
  // not artifact bytes/nodes. Keep their original independent recipe bounds.
  let graph = match prepared {
    Pure(value) => @publication_host.prepared_client_graph(value)
    Effect(value) =>
      @strategy.checked_effect_computation_graph(
        @publication_host.prepared_client_effect_computation_graph(value),
      )
  }
  let count = task_count.unwrap_or(@strategy.graph_task_count(graph))
  if count < 1 || count > @strategy.graph_task_count(graph) {
    return Err(Unsupported)
  }
  let retained_consumer_rows = match retained_input_rows {
    None => None
    Some((projection, rows)) => {
      let consumer = @strategy.retained_task_projection_consumer(projection)
      guard physical_equal(projection.original, graph) &&
        consumer < count &&
        rows >= 0 else {
        return Err(Unsupported)
      }
      Some((consumer, rows.to_int64()))
    }
  }
  let generated = []
  let inventories : Array[LocalSequenceFragmentInventory] = []
  let composed_boundaries = match prepared {
    Effect(value) =>
      @publication_host.prepared_client_effect_infer_occurrences(value).unwrap_or([],
      )
    Pure(value) =>
      @publication_host.prepared_client_composed_infer_occurrences(value).unwrap_or([],
      )
  }
  let serialization_boundaries = match prepared {
    Effect(value) =>
      @publication_host.prepared_client_effect_serialization_occurrences(value)
    Pure(value) =>
      @publication_host.prepared_client_serialization_occurrences(value)
  }
  // Each checked boundary still needs its installed provider. Retaining both
  // markers neither executes generation nor grants Model authorization.
  if serialization_boundaries.length() > 1 {
    return Err(Unsupported)
  }
  if selected_task is Some(task) && (task < 0 || task >= count) {
    return Err(Unsupported)
  }
  for task in 0..<count {
    let composed_original = composed_boundaries
      .iter()
      .find_first(occurrence => {
        @strategy.graph_task_owner(graph, task)
        .map(owner => {
          physical_equal(
            owner,
            @publication_host.client_infer_occurrence_preparation(occurrence),
          )
        })
        .unwrap_or(false)
      })
    let composed_boundary = composed_original.map(
      @publication_host.client_infer_occurrence_coordinates,
    )
    let serialization_boundary = serialization_boundaries
      .filter(boundary => {
        @strategy.graph_task_owner(graph, boundary.0) is Some(boundary_owner) &&
        @strategy.graph_task_owner(graph, task) is Some(task_owner) &&
        physical_equal(boundary_owner, task_owner)
      })
      .get(0)
      .map(boundary => boundary.1)
    if selected_task is Some(selected) && task != selected {
      continue
    }
    guard @strategy.graph_task_owner(graph, task) is Some(owner) else {
      return Err(Unsupported)
    }
    // Select the full sequence's cached original pipeline inventory ONCE for
    // this task, before the existing bounded sequence constructor. A task can
    // consume one step while its original full sequence contains many steps.
    let task_limits = match prepared {
      Pure(value) =>
        @publication_host.prepared_client_values_task_sequence_limits(
          value, task,
        )
      Effect(value) =>
        @publication_host.prepared_client_effect_task_sequence_limits(
          value, task,
        )
    }
    guard task_limits is Some(task_limits) else { return Err(Unsupported) }
    let source_index = match acquisition_source {
      Some((source_task, source_index)) if source_task == task => source_index
      _ => 0
    }
    let acquisition = match (infer_suffix, prepared) {
      // This range starts after the Model output. A Source guard for the
      // earlier part of the same task does not own these fragment inputs.
      (Some((consumer, _)), _) if consumer == task => None
      (_, Pure(value)) =>
        (match query_time {
          Some((original, request)) =>
            @publication_host.prepare_client_query_acquisition_at_query_time(
              value, task, source_index, original, request,
            )
          None =>
            @publication_host.prepare_client_query_acquisition(
              value, task, source_index,
            )
        }).to_option()
      (_, Effect(value)) =>
        (match query_time {
          Some((original, request)) =>
            @publication_host.prepare_client_effect_query_acquisition_at_query_time(
              value, task, source_index, original, request,
            )
          None =>
            @publication_host.prepare_client_effect_query_acquisition(
              value, task, source_index,
            )
        }).to_option()
    }
    // A complete Source lends its input domain before filtering. Query and
    // retained-task ceilings remain independent, even when they are lower.
    let complete_rows = complete_input_rows.bind(bound => bound(task))
    let retained_rows = retained_consumer_rows.bind(pair => {
      if pair.0 == task {
        Some(pair.1)
      } else {
        None
      }
    })
    let fragment_rows = match acquisition {
      Some(query) =>
        match
          installed_local_query_guard_rows(
            query,
            registered_rows,
            complete_rows.unwrap_or(owner_fragment_rows.to_int()),
          ) {
          Some(rows) => rows.to_int64()
          None => return Err(Unsupported)
        }
      None =>
        retained_rows.unwrap_or(
          match complete_rows {
            Some(rows) => rows.to_int64()
            None =>
              compute_rows
              .map(rows => {
                rows.intermediate
                .unwrap_or(rows.metered.unwrap_or(rows.quote))
                .to_int64()
              })
              .unwrap_or(owner_fragment_rows)
          },
        )
    }
    let fragment_rows = match complete_rows {
      Some(rows) =>
        Int64::min(
          Int64::min(fragment_rows, retained_rows.unwrap_or(fragment_rows)),
          rows.to_int64(),
        )
      None => fragment_rows
    }
    let sequence = match
      (match serialization_restore {
        Some((selected, producer, consumer)) if selected == task =>
          @lower.prepare_serialization_infer_input_sequence(
            owner, producer, consumer, task_limits,
          )
        _ =>
          match serialization_input {
            Some((serialization_task, barrier, producer)) if task ==
              serialization_task =>
              @lower.prepare_serialization_input_sequence(
                barrier,
                task_limits,
                producer~,
              )
            _ =>
              match infer_prefix {
                Some((prefix_task, terminal)) if task == prefix_task =>
                  @lower.prepare_sequence_prefix(owner, terminal, task_limits)
                _ =>
                  match infer_suffix {
                    Some((suffix_task, step)) if suffix_task == task =>
                      @lower.prepare_sequence_with_infer_boundary(
                        owner,
                        step,
                        task_limits,
                        serialization=serialization_boundary,
                      )
                    _ =>
                      match composed_boundary {
                        Some((_, _, step)) =>
                          match
                            @strategy.graph_task_selected_step(graph, task) {
                            Some(operation) =>
                              @lower.prepare_sequence_for_selected_operation(
                                owner, operation, task_limits,
                              )
                            None =>
                              @lower.prepare_sequence_with_infer_boundary(
                                owner,
                                step,
                                task_limits,
                                serialization=serialization_boundary,
                                terminal=@strategy.graph_task_prefix_end(
                                  graph, task,
                                ),
                              )
                          }
                        _ =>
                          match serialization_boundary {
                            Some(step) =>
                              @lower.prepare_sequence_with_serialization_boundary(
                                owner, step, task_limits,
                              )
                            _ =>
                              match prepared {
                                Pure(value) =>
                                  @publication_host.prepare_prepared_client_full_sequence(
                                    value, task, task_limits,
                                  ).map_err(issue => {
                                    match issue {
                                      @publication_host.Sequence(issue) => issue
                                      _ => @lower.SequenceLimit
                                    }
                                  })
                                Effect(_) =>
                                  @lower.prepare_sequence(owner, task_limits)
                              }
                          }
                      }
                  }
              }
          }
      }) {
      Ok(value) => value
      Err(issue) => return Err(Sequence(issue))
    }
    // A split physical task can use the same checked pipeline with a
    // different input domain. Share only the same lowering and row bound. Runtime budgets are made per sequence.
    let mut original = None
    for inventory in inventories {
      if physical_equal(inventory.sequence, sequence) &&
        inventory.rows == fragment_rows {
        original = Some(inventory.contexts)
        break
      }
    }
    let contexts = match original {
      Some(contexts) => contexts
      None => {
        let contexts : Array[@execution.FragmentRuntimeContext] = []
        for step in 0..<@lower.sequence_count(sequence) {
          guard @lower.sequence_step(sequence, step) is Some(operation) else {
            return Err(Unsupported)
          }
          match operation {
            @lower.RowStep(kernel) => {
              let required = match @lower.kernel_body(kernel) {
                @lower.SnapshotMap(_)
                | @lower.OrderedBindings(_)
                | @lower.Filter(_)
                | @lower.AssertAll(_) => true
                @lower.Groups(group) => {
                  let mut found = false
                  for aggregate = 0
                      aggregate < @lower.group_aggregate_count(group)
                      aggregate = aggregate + 1 {
                    if @lower.group_aggregate_requires_expression_context(
                        @lower.group_aggregate_at(group, aggregate).unwrap(),
                      ) {
                      found = true
                    }
                  }
                  found
                }
                @lower.AnalyticRows(analytic) =>
                  @lower.analytic_requires_expression_context(analytic)
                _ => false
              }
              if !required {
                continue
              }
              guard fragment_contract is Some(contract) else {
                return Err(Unsupported)
              }
              let fragment = match
                @lower.prepare_fragment_pipeline(sequence, step, {
                  max_roots: 100,
                  max_pointer_bytes: 10000,
                  max_work: preparation_work,
                }) {
                Ok(value) => value
                Err(@lower.RootWorkLimit) =>
                  return Err(RuntimeFragmentWorkLimit(step, preparation_work))
                Err(_) => return Err(Unsupported)
              }
              // The source guard supplies the row domain. Every fragment uses
              // the same value and work policy, including residual predicates.
              let (values, _, measurement) = client_local_execution_limits(
                source_free_max_work~,
              )
              let wire = local_materialization_policy.relation_wire_bytes.to_int64()
              let runtime : @lower.FragmentRowLimits = {
                max_input_rows: fragment_rows,
                max_value_bytes: wire,
                max_live_value_bytes: local_materialization_policy.execution_bytes,
                max_work: values.max_work.to_int64(),
              }
              // The initial quote covers the existing fixed workspace. The
              // original Task grows it under the admitted run policy.
              let prepaid : @lower.FragmentRowLimits = {
                ..runtime,
                max_value_bytes: Int32::min(
                  client_local_import_limits_for_rows(
                    client_local_default_row_profile(),
                    values,
                  ).row.max_bytes,
                  measurement.max_bytes,
                ).to_int64(),
                max_live_value_bytes: 100000L,
              }
              let ordered = @lower.kernel_body(kernel)
                is @lower.OrderedBindings(_)
              let request = match
                @lower.prepare_fragment_request(
                  fragment,
                  fragment_rows,
                  wire,
                  row_limits=if ordered { Some(runtime) } else { None },
                ) {
                Ok(value) => value
                Err(_) => return Err(Unsupported)
              }
              let context = match
                @execution.prepare_runtime_fragment(
                  request,
                  contract,
                  {
                    max_roots: 100,
                    max_nodes: physical.max_body_nodes,
                    max_work: preparation_work,
                    max_text_bytes: compilation_limits
                    .map(original => original.max_wire_bytes)
                    .unwrap_or(10000),
                    max_links: physical.max_body_nodes,
                  },
                  physical,
                  prepaid,
                  ordered=if ordered { ordered_contract } else { None },
                  // Preserve the existing runtime body profile independently of
                  // the wider same-Request artifact codec. The fixed constructor
                  // raises this floor to its actual checked Fragment extent.
                  runtime_body_floor=if compilation_limits is Some(_) {
                    Some({
                      max_body_bytes: 100000,
                      max_body_nodes: 10000,
                      max_body_depth: 100,
                    })
                  } else {
                    None
                  },
                ) {
                Ok(value) => value
                Err(_) => return Err(Unsupported)
              }
              guard @execution.constrain_fragment_funded_live_bytes(
                  context,
                  runtime.max_live_value_bytes,
                )
                is Ok(context) else {
                return Err(Unsupported)
              }
              contexts.push(context)
            }
            _ => ()
          }
        }
        if observe_fragments is Some(observe) {
          observe(contexts.length())
        }
        inventories.push({ sequence, rows: fragment_rows, contexts, })
        contexts
      }
    }
    let outcome = if infer_suffix is Some((suffix_task, boundary)) &&
      task == suffix_task {
      let last = @lower.sequence_count(sequence) - 1
      guard last > boundary &&
        @lower.node_at(@lower.bound_preparation(owner), last) is Some(node) else {
        return Err(Unsupported)
      }
      @execution.prepare_generated_sequence(
        contracts,
        sequence,
        contexts,
        [@lower.node_id(node)],
        LOCAL_SEQUENCE_CONSTRUCTION_WORK,
        LOCAL_SEQUENCE_CONSTRUCTION_ENTRIES,
      ).map_err(issue => {
        @publication_host.ClientTaskSequenceIssue::Generated(issue)
      })
    } else if infer_prefix is Some((prefix_task, terminal)) &&
      task == prefix_task {
      guard @lower.node_at(@lower.bound_preparation(owner), terminal)
        is Some(node) else {
        return Err(Unsupported)
      }
      @execution.prepare_generated_sequence(
        contracts,
        sequence,
        contexts,
        [@lower.node_id(node)],
        LOCAL_SEQUENCE_CONSTRUCTION_WORK,
        LOCAL_SEQUENCE_CONSTRUCTION_ENTRIES,
      ).map_err(issue => {
        @publication_host.ClientTaskSequenceIssue::Generated(issue)
      })
    } else {
      match prepared {
        Pure(value) =>
          @publication_host.prepare_client_task_sequence(
            value,
            task,
            contracts,
            contexts,
            task_limits,
            LOCAL_SEQUENCE_CONSTRUCTION_WORK,
            LOCAL_SEQUENCE_CONSTRUCTION_ENTRIES,
            prepared_sequence=Some(sequence),
          )
        Effect(value) =>
          @publication_host.prepare_client_effect_task_sequence(
            value,
            task,
            contracts,
            contexts,
            task_limits,
            LOCAL_SEQUENCE_CONSTRUCTION_WORK,
            LOCAL_SEQUENCE_CONSTRUCTION_ENTRIES,
            prepared_sequence=Some(sequence),
          )
      }
    }
    let sequence = match outcome {
      Ok(value) => value
      Err(_) => return Err(Unsupported)
    }
    let sequence = if infer_suffix is Some((suffix_task, boundary)) &&
      task == suffix_task {
      guard @execution.select_generated_sequence_range(
          sequence,
          boundary + 1,
          @strategy.graph_task_prefix_end(graph, task).unwrap_or(
            @execution.generated_sequence_step_count(sequence) - 1,
          ),
        )
        is Some(selected) else {
        return Err(Unsupported)
      }
      selected
      // A segmented graph task executes and retains only its exact operation.
      // Reserving the whole authored Stage for every selected task would count
      // unrelated siblings repeatedly and could also expose the wrong terminal.
      // Explicit prefix/suffix preparations keep their own checked ranges.
    } else if infer_prefix is None &&
      acquisition_source is None &&
      serialization_input is None &&
      serialization_restore is None &&
      @strategy.graph_task_selected_step(graph, task) is Some(step) {
      guard @execution.select_generated_sequence_step(sequence, step)
        is Some(selected) else {
        return Err(Unsupported)
      }
      selected
    } else {
      sequence
    }
    let sequence = match query_time {
      None => sequence
      Some((original, request)) => {
        let bound = match prepared {
          Pure(value) =>
            @publication_host.bind_client_query_time_sequence(
              value,
              task,
              sequence,
              original,
              request,
              LOCAL_SEQUENCE_CONSTRUCTION_WORK,
              LOCAL_SEQUENCE_CONSTRUCTION_ENTRIES,
            )
          Effect(value) =>
            @publication_host.bind_client_effect_query_time_sequence(
              value,
              task,
              sequence,
              original,
              request,
              LOCAL_SEQUENCE_CONSTRUCTION_WORK,
              LOCAL_SEQUENCE_CONSTRUCTION_ENTRIES,
            )
        }
        match bound {
          Ok(value) => value
          Err(_) => return Err(Unsupported)
        }
      }
    }
    generated.push(sequence)
  }
  Ok(generated)
}
