///|
test "Model terminal observation defers held File children and retains no stop proof on exit" {
  assert_eq(native_model_file_stop_proof(None), Some(true))
  assert_eq(native_model_file_stop_proof(Some(true)), Some(true))
  assert_eq(native_model_file_stop_proof(Some(false)), None)
  assert_eq(
    native_model_file_stop_proof(Some(false), at_file_exit=true),
    Some(false),
  )
  assert_eq(native_model_file_stop_proof(Some(true), at_file_exit=true), None)
  assert_eq(native_model_file_stop_proof(None, at_file_exit=true), None)
}

///|
test "the selected Model task returns its original Entry before physical wait" {
  let events : Array[String] = []
  let confirmed = Ref(false)
  let response = Ref(false)
  let settled = Ref(false)
  let run = () => {
    advance_original_model_task_turn(
      () => {
        events.push("observe")
        Ok(())
      },
      () => {
        events.push("advance")
        Ok(@local_driver.LocalManagedAdvance::{
          complete: settled.val,
          waiting: false,
          await_io: !response.val,
          settlement: if response.val && !settled.val {
            Some(0)
          } else {
            None
          },
          progress: 0L,
          work: 0L,
        })
      },
      () => {
        if confirmed.val {
          None
        } else {
          Some(() => {
            events.push("entry acknowledged")
            confirmed.val = true
            Ok(())
          })
        }
      },
      () => {
        events.push("response settled")
        settled.val = true
        Ok(())
      },
      () => {
        Ok(
          @local.ModelAwaitPhysical(() => {
            events.push("physical poll")
            response.val = true
            Ok(())
          }),
        )
      },
      () => Err(@local.UnsupportedGraph),
      () => events.push("terminal failure"),
    )
  }
  assert_true(run() is Ok(@local.ModelYield))
  assert_eq(events, ["observe", "advance", "entry acknowledged"])
  guard run() is Ok(@local.ModelAwaitPhysical(poll)) else {
    fail("the original task did not yield its physical wait")
  }
  assert_eq(events, [
    "observe", "advance", "entry acknowledged", "observe", "advance",
  ])
  assert_true(poll() is Ok(_))
  assert_true(run() is Ok(@local.ModelYield))
  assert_true(run() is Ok(@local.ModelComplete))
  assert_eq(events, [
    "observe", "advance", "entry acknowledged", "observe", "advance", "physical poll",
    "observe", "advance", "response settled", "observe", "advance",
  ])
}

///|
test "the selected Model task refuses a lost Entry acknowledgement before polling" {
  let waits = Ref(0)
  let advances = Ref(0)
  let turn = advance_original_model_task_turn(
    () => Ok(()),
    () => {
      advances.val += 1
      Ok(@local_driver.LocalManagedAdvance::{
        complete: false,
        waiting: false,
        await_io: true,
        settlement: None,
        progress: 0L,
        work: 0L,
      })
    },
    () => Some(() => Err(@local.Fenced)),
    () => Err(@local.UnsupportedGraph),
    () => {
      waits.val += 1
      Err(@local.UnsupportedGraph)
    },
    () => Err(@local.UnsupportedGraph),
    () => (),
  )
  assert_true(turn is Err(@local.Fenced))
  assert_eq(advances.val, 1)
  assert_eq(waits.val, 0)
}

///|
test "the selected Model task reports authorization refusal before entry and physical wait" {
  let unexpected_steps : Array[String] = []
  let turn = advance_original_model_task_turn(
    () => Ok(()),
    () => Err(Configuration(ComputeAuthorizationDenied)),
    () => {
      unexpected_steps.push("Entry")
      None
    },
    () => {
      unexpected_steps.push("settlement")
      Ok(())
    },
    () => {
      unexpected_steps.push("physical wait")
      Ok(@local.ModelYield)
    },
    () => {
      unexpected_steps.push("checkpoint")
      Ok(@local.ModelYield)
    },
    () => unexpected_steps.push("transport terminal"),
  )
  assert_true(turn is Err(@local.ModelActivationRefused))
  assert_eq(unexpected_steps, [])
}
