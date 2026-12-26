///|
test "managed Effect Model diagnostic distinguishes invocation input and driver refusals" {
  assert_eq(
    managed_effect_model_failure_reason(Driver(Configuration(InputUnavailable))),
    11,
  )
  assert_eq(
    managed_effect_model_failure_reason(
      Driver(Configuration(Execution(InputSet))),
    ),
    12,
  )
  assert_eq(
    managed_effect_model_failure_reason(
      Driver(Configuration(Execution(InputExecutionEvidencePending(0)))),
    ),
    14,
  )
  assert_eq(
    managed_effect_model_failure_reason(Driver(Execution(NotReady))),
    21,
  )
  assert_eq(managed_effect_model_failure_reason(MissingOutput), 3)
  assert_eq(managed_effect_model_failure_reason(ModelApprovalPending("")), 0)
}

///|
test "managed Effect diagnostics distinguish the fixed Compute refusal without arguments" {
  assert_eq(
    managed_effect_model_failure_reason(
      Driver(Configuration(UnsupportedInputShape)),
    ),
    32,
  )
  assert_eq(
    managed_effect_model_failure_reason(
      Driver(Configuration(ForeignRequest(1))),
    ),
    34,
  )
  assert_eq(
    managed_effect_model_failure_reason(
      Driver(Configuration(ForeignRequest(2))),
    ),
    34,
  )
  assert_eq(
    managed_effect_model_failure_reason(Driver(Configuration(InvalidLimits))),
    39,
  )
  assert_eq(
    managed_effect_model_failure_reason(
      Driver(Configuration(GraphDuplicateEdgeKey)),
    ),
    63,
  )
}
