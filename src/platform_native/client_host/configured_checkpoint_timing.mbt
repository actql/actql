///|
// This isolated diagnostic records closed stage names only. The test process
// installs the clock for its second answer; Native acceptance has no JS probe.
#cfg(target="js")
pub extern "js" fn begin_configured_checkpoint_timing(
  stage : String,
) -> () -> Unit =
  #| (stage) => {
  #|   const start = globalThis[Symbol.for('actql.test.checkpoint-answer-timing')];
  #|   return typeof start === 'function' ? start(stage) : () => {};
  #| }

///|
#cfg(target="native")
pub fn begin_configured_checkpoint_timing(_stage : String) -> () -> Unit {
  () => ()
}
