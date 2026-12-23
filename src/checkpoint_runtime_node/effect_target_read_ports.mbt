///|
#external
pub type TargetReadHostValue

///|
priv suberror TargetReadHostFailure {
  TargetReadFailed(TargetReadHostValue)
}

///|
extern "js" fn TargetReadHostValue::field(self : Self, name : String) -> Self = "(value, name) => value?.[name]"

///|
extern "js" fn TargetReadHostValue::text(self : Self) -> String = "value => value"

///|
extern "js" fn TargetReadHostValue::missing(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn TargetReadHostValue::nullish(self : Self) -> Bool = "value => value === null || value === undefined"

///|
extern "js" fn TargetReadHostValue::is_true(self : Self) -> Bool = "value => value === true"

///|
extern "js" fn TargetReadHostValue::is_false(self : Self) -> Bool = "value => value === false"

///|
extern "js" fn TargetReadHostValue::truthy(self : Self) -> Bool = "value => !!value"

///|
extern "js" fn TargetReadHostValue::callable(self : Self) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn TargetReadHostValue::index(self : Self) -> Int32 = "value => Number.isSafeInteger(value) && value >= 0 && value <= 0x7fffffff ? value : -1"

///|
extern "js" fn TargetReadHostValue::values(self : Self) -> FixedArray[Self] = "value => value"

///|
extern "js" fn TargetReadHostValue::call(
  self : Self,
  args : FixedArray[Self],
) -> Self = "(operation, args) => operation(...args)"

///|
extern "js" fn TargetReadHostValue::invoke(
  self : Self,
  name : String,
  args : FixedArray[Self],
) -> Self = "(receiver, name, args) => receiver[name](...args)"

///|
extern "js" fn target_read_string(text : String) -> TargetReadHostValue = "text => text"

///|
extern "js" fn target_read_int(index : Int32) -> TargetReadHostValue = "index => index"

///|
extern "js" fn target_read_undefined() -> TargetReadHostValue = "() => undefined"

///|
extern "js" fn target_read_parse(wire : String) -> TargetReadHostValue = "wire => JSON.parse(wire)"

///|
extern "js" fn target_read_ignore_async(value : TargetReadHostValue) -> Unit = "value => { void Promise.resolve(value).catch(() => {}); }"

///|
extern "js" fn target_read_try(
  call : () -> TargetReadHostValue,
) -> TargetReadHostValue = "call => { try { return [true, call()]; } catch (cause) { return [false, cause]; } }"

///|
extern "js" fn target_read_settle(
  call : () -> TargetReadHostValue,
) -> @js_async.Promise[TargetReadHostValue] = "async call => { try { return [true, await call()]; } catch (cause) { return [false, cause]; } }"

///|
fn[T] target_read_erase(value : T) -> TargetReadHostValue = "%identity"

///|
fn[T] target_read_restore(value : TargetReadHostValue) -> T = "%identity"

///|
fn[T] target_read_result(
  value : TargetReadHostValue,
) -> T raise TargetReadHostFailure {
  let fields = value.values()
  if fields[0].is_true() {
    target_read_restore(fields[1])
  } else {
    raise TargetReadFailed(fields[1])
  }
}

///|
fn[T] target_read_attempt(call : () -> T) -> T raise TargetReadHostFailure {
  target_read_result(target_read_try(() => target_read_erase(call())))
}

///|
async fn target_read_await(
  call : () -> TargetReadHostValue,
) -> TargetReadHostValue {
  target_read_result(target_read_settle(call).wait())
}

///|
extern "js" fn target_read_throw(
  cause : TargetReadHostValue,
) -> TargetReadHostValue = "cause => { throw cause; }"

///|
extern "js" fn target_read_reject(
  cause : TargetReadHostValue,
) -> TargetReadHostValue = "cause => Promise.reject(cause)"

///|
fn[T] target_read_sync(call : () -> T raise TargetReadHostFailure) -> T {
  call() catch {
    TargetReadFailed(cause) => target_read_restore(target_read_throw(cause))
  }
}

///|
fn target_read_async(
  call : async () -> TargetReadHostValue,
) -> @js_async.Promise[TargetReadHostValue] {
  @js_async.Promise::from_async(() => {
    call() catch {
      TargetReadFailed(cause) => target_read_reject(cause)
      other => raise other
    }
  })
}
