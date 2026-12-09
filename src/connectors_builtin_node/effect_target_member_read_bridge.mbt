///|
#external
pub type JsEffectTargetMember

///|
#external
pub type JsEffectTargetDecision

///|
extern "js" fn after_effect_target_decision(
  authorize : (JsEffectTargetMember, Int32) -> @js_async.Promise[
    JsEffectTargetDecision,
  ],
  selected : JsEffectTargetMember,
  index : Int32,
  read : (JsEffectTargetDecision) -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] =
  #|(authorize, member, index, read) => Promise.resolve().then(() => authorize(member, index)).then(read)

///|
extern "js" fn after_effect_target_rows(
  read : @js_async.Promise[Unit],
  next : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] = "(read, next) => read.then(next)"

///|
extern "js" fn effect_target_members_done() -> @js_async.Promise[Unit] = "() => Promise.resolve()"

///|
#export_name("clientReadEffectTargetMembers")
pub fn client_read_effect_target_members(
  count : Int32,
  select : (Int32) -> JsEffectTargetMember,
  authorize : (JsEffectTargetMember, Int32) -> @js_async.Promise[
    JsEffectTargetDecision,
  ],
  observe : (JsEffectTargetMember, JsEffectTargetDecision, Int32) -> @js_async.Promise[
    Unit,
  ],
) -> @js_async.Promise[Unit] {
  fn advance(index : Int32) -> @js_async.Promise[Unit] {
    if index >= count {
      return effect_target_members_done()
    }
    let read = @effect.read_effect_target_member(
      index,
      (selected, admitted) => {
        after_effect_target_decision(authorize, selected, index, admitted)
      },
      select,
      (selected, decision) => observe(selected, decision, index),
    )
    after_effect_target_rows(read, () => advance(index + 1))
  }
  advance(0)
}
