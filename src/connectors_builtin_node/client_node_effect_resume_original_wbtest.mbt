///|
extern "js" fn original_effect_preparation_fixture() -> NodeEffectResumePrepared = "() => ({})"

///|
extern "js" fn refuse_effect_preparation_finish() -> Unit = "() => { throw new Error('cleanup still owns its original child') }"

///|
extern "js" fn live_effect_preparations_fixture() -> NodeEffectResumeReference = "() => new Set([{}]).values()"

///|
test "effect restoration reads live handles and recognizes the end of the registry" {
  let runs = live_effect_preparations_fixture()
  assert_false(next_live_effect_resume_run(runs).absent())
  assert_true(next_live_effect_resume_run(runs).absent())
  assert_true(
    next_live_effect_resume_run(no_effect_resume_reference()).absent(),
  )
}

///|
test "effect restoration retries the original preparation finish without starting another retirement" {
  let custody = client_own_node_effect_restoration()
  let original = original_effect_preparation_fixture()
  let starts = Ref(0)
  let finishes = Ref(0)
  let same_preparation = Ref(false)
  let retire = prepared => {
    same_preparation.val = physical_equal(prepared, original)
    starts.val += 1
    () => {
      finishes.val += 1
      if finishes.val == 1 {
        refuse_effect_preparation_finish()
      }
    }
  }
  inspect(
    retire_node_effect_preparation(Some(custody), retire) is Ok(_),
    content="true",
  )
  inspect(starts.val, content="0")
  custody.state = RetainPreparation(original)
  inspect(
    retire_node_effect_preparation(Some(custody), retire) is Err(_),
    content="true",
  )
  inspect(
    retire_node_effect_preparation(Some(custody), retire) is Ok(_),
    content="true",
  )
  inspect(
    retire_node_effect_preparation(Some(custody), retire) is Ok(_),
    content="true",
  )
  inspect(same_preparation.val, content="true")
  inspect(starts.val, content="1")
  inspect(finishes.val, content="2")
}
