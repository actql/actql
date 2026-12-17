///|
test "Installed Source retains seventeen rates with original slot and coefficient rules" {
  let profile = "{\"work_slots\":[0],\"fixed_ms\":1}"
  let wire = "[" + Array::make(17, profile).join(",") + "]"
  let rates = source_rates(native_local_operator_settings_cursor(None, wire))
  assert_eq(rates.length(), 17)
  for rate in rates {
    assert_eq(rate.work_slots, [0])
    assert_eq(rate.fixed_ms, Some(1L))
    assert_eq(rate.per_row_ms, None)
  }
  for slots in ["[8]", "[0,0]"] {
    let refused = try {
      ignore(
        source_rates(
          native_local_operator_settings_cursor(
            None,
            "[{\"work_slots\":" + slots + "}]",
          ),
        ),
      )
      "unexpected acceptance"
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    }
    assert_eq(refused, "InvalidLocalSourceInstallation")
  }
}
