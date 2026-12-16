///|
#external
pub type JsRelationSampleJournalPorts

///|
#external
pub type JsRelationSampleJournalScope

///|
type RelationSampleJournalVisitor = (
  String,
  String,
  String,
  String,
  String,
  () -> Bool,
  Int32,
) -> Bool

///|
type RelationSampleJournalVisit = (
  JsDeliveryValue,
  () -> Bool,
  RelationSampleJournalVisitor,
) -> JsDeliveryValue

///|
priv struct RelationSampleLoan {
  ticket : JsDeliveryValue
  generation : String
  capture : String
  emission : String
  reference : String
  relation : String
  current : () -> Bool
  funded_bytes : Int32
  mut consumed : Bool
}

///|
extern "js" fn bind_relation_sample_journal(
  ports : JsRelationSampleJournalPorts,
  create : (
    RelationSampleJournalVisit,
    (JsDeliveryValue, String) -> JsDeliveryValue,
  ) -> JsRelationSampleJournalScope,
) -> JsRelationSampleJournalScope = "(ports, create) => create(ports.visit, ports.checkResult)"

///|
extern "js" fn relation_sample_scope_view(
  with_adoption : (JsDeliveryValue, JsDeliveryValue, JsDeliveryValue) -> Unit,
  visit_adoption : (JsDeliveryValue, (JsDeliveryValue) -> JsDeliveryValue) -> JsDeliveryValue,
) -> JsRelationSampleJournalScope = "(withAdoption, visitAdoption) => Object.freeze({withAdoption, visitAdoption})"

///|
extern "js" fn relation_sample_ticket() -> JsDeliveryValue = "() => Object.freeze({})"

///|
extern "js" fn relation_sample_loan_view(
  ticket : JsDeliveryValue,
  generation : String,
  capture : String,
  emission : String,
  reference : String,
  relation : String,
  current : () -> Bool,
  funded_bytes : Int32,
) -> JsDeliveryValue =
  #|(ticket, generation, capture, emission, reference, relation, current, fundedBytes) =>
  #|  ({ticket, generation, capture, emission, reference, relation, current, fundedBytes, consumed: true})

///|
extern "js" fn relation_sample_is_callable(value : JsDeliveryValue) -> Bool = "(value) => typeof value === 'function'"

///|
extern "js" fn relation_sample_is_undefined(value : JsDeliveryValue) -> Bool = "(value) => value === undefined"

///|
extern "js" fn relation_sample_is_true(value : JsDeliveryValue) -> Bool = "(value) => value === true"

///|
extern "js" fn relation_sample_same_ticket(
  ticket : JsDeliveryValue,
  original : JsDeliveryValue,
) -> Bool = "(ticket, original) => ticket === original"

///|
extern "js" fn relation_sample_is_thenable(value : JsDeliveryValue) -> Bool = "(value) => typeof value?.then === 'function'"

///|
extern "js" fn relation_sample_discard_promise(value : JsDeliveryValue) -> Unit = "(value) => { void Promise.resolve(value).catch(() => {}); }"

///|
extern "js" fn relation_sample_throw(
  cause : JsDeliveryValue,
) -> JsDeliveryValue = "(cause) => { throw cause; }"

///|
extern "js" fn relation_sample_foreign_loan() -> JsDeliveryValue =
  #|() => Object.assign(new Error('ClientRelationSampleForeignLoan'),
  #|  {code: 'ClientRelationSampleForeignLoan'})

///|
fn relation_sample_require_synchronous(value : JsDeliveryValue) -> Unit {
  if relation_sample_is_thenable(value) {
    relation_sample_discard_promise(value)
  }
}

///|
pub fn relation_sample_journal_scope_js(
  ports : JsRelationSampleJournalPorts,
) -> JsRelationSampleJournalScope {
  bind_relation_sample_journal(ports, (visit, check_result) => {
    let mut visiting = false
    let mut active : RelationSampleLoan? = None
    let adopt = (prefix, require_current, consume) => {
      if visiting ||
        !relation_sample_is_callable(require_current) ||
        !relation_sample_is_callable(consume) {
        return Err(
          delivery_internal_error("ClientRelationSampleVisitUnavailable"),
        )
      }
      visiting = true
      defer {
        active = None
        visiting = false
      }
      let mut entered = false
      let mut failure : Result[Unit, JsDeliveryValue] = Ok(())
      let remember = cause => {
        if failure is Ok(_) {
          failure = Err(cause)
        }
        false
      }
      let read_current : () -> JsDeliveryValue = delivery_cast(require_current)
      let accept_ticket : (JsDeliveryValue) -> JsDeliveryValue = delivery_cast(
        consume,
      )
      let authorized = () => {
        try
          delivery_sync(() => {
            let value = read_current()
            relation_sample_require_synchronous(value)
            relation_sample_is_true(value)
          })
        catch {
          JsDeliveryRefusal(cause) => remember(cause)
        } noraise {
          value => value
        }
      }
      let outcome = Ok(
        delivery_sync(() => {
          visit(prefix, authorized, (
            generation,
            capture,
            emission,
            reference,
            relation,
            current,
            funded_bytes,
          ) => {
            if entered {
              return false
            }
            entered = true
            let ticket = relation_sample_ticket()
            let loan = {
              ticket,
              generation,
              capture,
              emission,
              reference,
              relation,
              current,
              funded_bytes,
              consumed: false,
            }
            active = Some(loan)
            defer {
              active = None
            }
            try
              delivery_sync(() => {
                let value = accept_ticket(ticket)
                if !relation_sample_is_undefined(value) {
                  relation_sample_require_synchronous(value)
                  Some("ClientRelationSampleVisitMustBeSynchronous")
                } else if !loan.consumed {
                  Some("ClientRelationSampleVisitUnconsumed")
                } else {
                  None
                }
              })
            catch {
              JsDeliveryRefusal(cause) => remember(cause)
            } noraise {
              Some(code) => remember(delivery_internal_error(code))
              None => failure is Ok(_)
            }
          })
        }),
      ) catch {
        JsDeliveryRefusal(cause) => Err(cause)
      }
      match outcome {
        Err(cause) => Err(cause)
        Ok(result) =>
          match failure {
            Err(cause) => Err(cause)
            Ok(_) =>
              try
                delivery_sync(() => {
                  check_result(result, "RunHostRelationSampleJournalRejected")
                })
              catch {
                JsDeliveryRefusal(cause) => Err(cause)
              } noraise {
                _ if entered => Ok(())
                _ =>
                  Err(
                    delivery_internal_error(
                      "ClientRelationSampleVisitUnavailable",
                    ),
                  )
              }
          }
      }
    }
    let with_adoption = (prefix, require_current, consume) => {
      match adopt(prefix, require_current, consume) {
        Ok(_) => ()
        Err(cause) => ignore(relation_sample_throw(cause))
      }
    }
    let visit_adoption = (ticket, consume) => {
      match active {
        Some(loan) if !loan.consumed &&
          relation_sample_same_ticket(ticket, loan.ticket) => {
          loan.consumed = true
          consume(
            relation_sample_loan_view(
              loan.ticket,
              loan.generation,
              loan.capture,
              loan.emission,
              loan.reference,
              loan.relation,
              loan.current,
              loan.funded_bytes,
            ),
          )
        }
        _ => relation_sample_throw(relation_sample_foreign_loan())
      }
    }
    relation_sample_scope_view(with_adoption, visit_adoption)
  })
}
