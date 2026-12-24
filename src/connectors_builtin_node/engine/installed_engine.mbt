///|
#external
pub type NodeInstalledEngine

///|
pub type NodeInstalledEngineLoader = (String) -> @js_async.Promise[
  NodeInstalledEngine,
]

///|
pub type InstalledEngineSourceRead = @physical.CooperativeSourceRead

///|
extern "js" fn engine_read(
  load : NodeInstalledEngineLoader,
  registration : String,
) -> @node.NodeInstalledCooperativeSourceRead =
  #| (load, registration) => limits => async (...args) =>
  #|   (await load(registration)).read(limits)(...args)

///|
extern "js" fn engine_compute(
  load : NodeInstalledEngineLoader,
  registration : String,
) -> @node.NodeInstalledCooperativeCompute =
  #| (load, registration) => limits => async (...args) =>
  #|   (await load(registration)).compute(limits)(...args)

///|
pub fn installed_engine_read(
  load : NodeInstalledEngineLoader,
  registration : String,
) -> InstalledEngineSourceRead {
  @node.node_installed_cooperative_source_read(engine_read(load, registration))
}

///|
pub fn installed_engine_compute(
  load : NodeInstalledEngineLoader,
  registration : String,
) -> @physical.CooperativeCompute {
  @node.node_installed_cooperative_compute(engine_compute(load, registration))
}
