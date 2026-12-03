///|
fn expression_closure_fixture(
  expression : String,
) -> @pipeline_check_context.ProgramSourceIdentity {
  let (operations, references, bindings) = program_sources_fixture(expression~)
  @pipeline_check_context.identify_program_sources(
    @pipeline_check_context.bind_program_sources(
      operations, references, bindings, 10000000,
    ).unwrap(),
    identity_limits(),
  ).unwrap()
}

///|
test "expression closure maps every obligation to its owned resolution" {
  for
    (expression, expected_count) in [
      ("regex_extract($p, '(.)', $n)", 9),
      ("regex_extract(utf8_truncate($p, $n), '(.)', 1)", 15),
      ("regex_extract(substring($p, 1, $n), '(.)', 1)", 9),
      ("if(FALSE, regex_extract($p, '(.)', $n), 'x')", 9),
      (
        "concat(format_timestamp(CAST(NULL AS TIMESTAMP), 'yyyy'), regex_extract($p, '(.)', $n))",
        18,
      ),
      ("if($p LIKE 'a%', regex_extract($p, '(.)', $n), 'x')", 12),
    ] {
    let identity = expression_closure_fixture(expression)
    let closed = @pipeline_check_context.close_program_expressions(
      identity, 10000000, 100,
    ).unwrap()
    assert_true(
      physical_equal(
        @pipeline_check_context.expression_closure_identity(closed),
        identity,
      ),
    )
    let preparation = @pipeline_check_context.operation_profiles_preparation(
      @pipeline_check_context.program_sources_operations(
        @pipeline_check_context.program_identity_sources(identity),
      ),
    )
    let bounds = @pipeline_check_context.preparation_expressions(preparation)
    let patterns = @pipeline_check_context.text_bounds_patterns(bounds)
    let context = @pipeline_check_context.pattern_context(patterns)
    let count = @pipeline_check_context.expression_closure_count(closed)
    assert_eq(
      count,
      @pipeline_check_context.expression_validation_count(context),
    )
    assert_eq(count, expected_count)
    let mut profiles = 0
    let mut pattern_entries = 0
    let mut envelopes = 0
    for i in 0..<count {
      let entry = @pipeline_check_context.expression_closure_at(closed, i).unwrap()
      assert_true(
        physical_equal(
          @pipeline_check_context.validation_site_context(entry.site),
          context,
        ),
      )
      assert_eq(
        @pipeline_check_context.validation_site_location(entry.site),
        @pipeline_check_context.validation_site_location(
          @pipeline_check_context.expression_validation_at(context, i).unwrap(),
        ),
      )
      match entry.resolution {
        Profile(name) => {
          assert_eq(name, "actql-text-time/0.1")
          assert_true(
            @pipeline_check_context.validation_site_requirement(entry.site).obligation.kind
            is @typing.ProfileAdmission(_),
          )
          profiles += 1
        }
        Pattern(p) => {
          assert_eq(
            @pipeline_check_context.validation_site_location(
              @pipeline_check_context.pattern_site(p),
            ),
            @pipeline_check_context.validation_site_location(entry.site),
          )
          assert_true(
            @pipeline_check_context.validation_site_requirement(entry.site).obligation.kind
            is @typing.PatternValidation(_),
          )
          pattern_entries += 1
        }
        Envelope(b) => {
          assert_true(
            physical_equal(
              b,
              @pipeline_check_context.text_bound_at(bounds, envelopes).unwrap(),
            ),
          )
          assert_eq(
            @pipeline_check_context.validation_site_location(
              @pipeline_check_context.text_bound_site(b),
            ),
            @pipeline_check_context.validation_site_location(entry.site),
          )
          assert_true(
            @pipeline_check_context.validation_site_requirement(entry.site).obligation.kind
            is @typing.HostEnvelope,
          )
          envelopes += 1
        }
      }
    }
    assert_eq(
      profiles,
      @pipeline_check_context.expression_profiles_count(
        @pipeline_check_context.preparation_profiles(preparation),
      ),
    )
    assert_eq(pattern_entries, @pipeline_check_context.pattern_count(patterns))
    assert_eq(envelopes, @pipeline_check_context.text_bound_count(bounds))
    let work = @pipeline_check_context.expression_closure_work(closed)
    assert_eq(
      work,
      @pipeline_check_context.program_identity_usage(identity).0 + count + 1,
    )
    assert_true(
      @pipeline_check_context.close_program_expressions(identity, work, count)
      is Ok(_),
    )
    assert_true(
      @pipeline_check_context.close_program_expressions(
        identity,
        work - 1,
        count,
      )
      is Err(BudgetExceeded),
    )
    assert_true(
      @pipeline_check_context.close_program_expressions(
        identity,
        work,
        count - 1,
      )
      is Err(BudgetExceeded),
    )
    assert_true(
      @pipeline_check_context.close_program_expressions(identity, -1, count)
      is Err(InvalidLimits),
    )
    assert_true(
      @pipeline_check_context.close_program_expressions(identity, work, -1)
      is Err(InvalidLimits),
    )
    for index in [-1, count, 2147483647] {
      assert_true(
        @pipeline_check_context.expression_closure_at(closed, index) is None,
      )
    }
  }
}

///|
test "empty expression obligation closure retains its source owner" {
  let identity = expression_closure_fixture("concat($p, to_string($n))")
  let work = @pipeline_check_context.program_identity_usage(identity).0 + 1
  let closed = @pipeline_check_context.close_program_expressions(
    identity, work, 0,
  ).unwrap()
  assert_eq(@pipeline_check_context.expression_closure_count(closed), 0)
  assert_eq(@pipeline_check_context.expression_closure_work(closed), work)
  assert_true(
    physical_equal(
      @pipeline_check_context.expression_closure_identity(closed),
      identity,
    ),
  )
  assert_true(
    @pipeline_check_context.close_program_expressions(identity, work - 1, 0)
    is Err(BudgetExceeded),
  )
}
