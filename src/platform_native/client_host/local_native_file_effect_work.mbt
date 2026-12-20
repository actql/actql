///|
// Retained by the SAME command before fallible Scope completion/adoption.
// This is a caller record, never a new Request, grant or resource owner.
pub(all) struct NativeLocalFileEffectWork {
  first : NativeLocalEffectCompilation
  _retained_prepared : @host.PreparedClientEffectComputation
  _retained_plan : @local.ClientInstalledEffectManagedPlan
  _retained_import_recipes : Array[Array[@execution.ExecutionCapacity]]
  mut source_start : NativeClientWorkFirstStart?
  mut scope : @host.ClientModelReadScope?
  mut source_started_at : String?
  mut source_completed_at : String?
  mut prefix : @local.ClientOriginalComposedKeyedPrefix?
  mut lookup : @host.ClientKeyedLookupInput?
  mut model_read : NativeLocalEffectModelRead?
  mut model_output : @execution.CompletedOutput?
  mut direct_sources : NativeLocalFileEffectEvidence?
  mut _retained_local_model_observation : @publication.CapturedEffectDependencyBody?
  mut _retained_local_model_dependencies : Array[(String, String, String)]?
  mut model_use : @infer.OutputUse?
  mut effect_host : @builtin.ConfiguredComputeHost[@strategy.RunIssue]?
  mut effect_capture : @strategy.CapturedEffectRunDAG?
  mut suffix : @local.LocalValuesExecution?
  mut suffix_failure : @local.LocalValuesExecutionFailure?
  mut proposals : NativeLocalEffectProposals?
  mut preview : NativeLocalEffectPreview?
  mut computation : NativeLocalEffectComputation?
  mut source_review : NativeMockEffectReview?
  read_lifetime : @checkpoint.EffectReadLifetime
  targets : Array[NativeLocalFileEffectTarget]
  keyed_reads : Array[
    @checkpoint.EffectReadGate[@local.ClientInstalledKeyedSourceRead],
  ]
  acquisition : NativeLocalFileEffectSources
}

///|
pub fn NativeLocalFileEffectWork::model_graph(
  self : Self,
) -> @host.ClientInferPlanGraph {
  self.first._retained_models[0].graph
}

///|
pub fn NativeLocalFileEffectWork::new(
  first : NativeLocalEffectCompilation,
  prepared : @host.PreparedClientEffectComputation,
  plan : @local.ClientInstalledEffectManagedPlan,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
) -> NativeLocalFileEffectWork {
  {
    first,
    _retained_prepared: prepared,
    _retained_plan: plan,
    _retained_import_recipes: capture_recipes,
    source_start: None,
    scope: None,
    source_started_at: None,
    source_completed_at: None,
    prefix: None,
    lookup: None,
    model_read: None,
    model_output: None,
    direct_sources: None,
    _retained_local_model_observation: None,
    _retained_local_model_dependencies: None,
    model_use: None,
    effect_host: None,
    effect_capture: None,
    suffix: None,
    suffix_failure: None,
    proposals: None,
    preview: None,
    computation: None,
    source_review: None,
    read_lifetime: @checkpoint.EffectReadLifetime::open(),
    targets: [],
    keyed_reads: [],
    acquisition: NativeLocalFileEffectSources::new(),
  }
}

///|
// Caller state on the original Model Read, not another resource or cleanup
// owner. Retain the Read before claiming its consumer, and every identity scan
// before advancing. A failed constructor leaves these same originals intact.
pub(all) struct NativeLocalEffectModelRead {
  read : @host.ClientModelReadPreparation
  mut consumer : @host.ClientModelReadConsumer?
  mut scan : @execution_query.CapturedSourceCellIdentityScan?
  identities : Array[@execution_query.CapturedSourceRelationIdentity]
  logicals : Array[@publication.RunEvidenceValue]
  observations : Array[@publication.RunEvidenceValue]
  roots : Array[NativeLocalEffectModelRoot]
  mut root_work : Int64
  mut retained : Int64
  mut execution : Int64
}

///|
// A borrowed provider child on the SAME Model Read, never another resource
// owner or Run. Its real cleanup must precede Source/Read retirement.
pub(all) struct NativeLocalEffectModelRoot {
  task : Int32
  sequence : @execution.GeneratedSequence
  inputs : Array[@compute_local.ManagedProviderInput]
  bindings : Array[(Int32, Int32, @execution.ProducerRead)]
  mut child : @compute_local.ManagedProviderExecution?
  mut output : @execution.CompletedOutput?
  mut completed : @execution.CompletedSegmentInputs?
}
