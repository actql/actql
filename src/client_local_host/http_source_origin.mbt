///|
fn canonical_http_origin_decimal(value : StringView, ceiling : Int32) -> Bool {
  guard !value.is_empty() &&
    value.length() <= 5 &&
    (value.length() == 1 || !value.has_prefix("0")) &&
    value.iter().all(unit => '0' <= unit && unit <= '9') else {
    return false
  }
  let number = @string.parse_int(value) catch { _ => return false }
  number <= ceiling
}

///|
fn canonical_http_origin_host(host : StringView) -> Bool {
  guard !host.is_empty() &&
    host
    .iter()
    .all(unit => {
      ('a' <= unit && unit <= 'z') ||
      ('0' <= unit && unit <= '9') ||
      unit == '.' ||
      unit == '-'
    }) else {
    return false
  }
  let rooted = host.has_suffix(".")
  let name = if rooted {
    host.clamped_view(end=host.length() - 1)
  } else {
    host
  }
  let labels = name.split(".").collect()
  guard labels
    .iter()
    .all(label => {
      !label.is_empty() && !label.has_prefix("-") && !label.has_suffix("-")
    }) else {
    return false
  }
  let last = labels[labels.length() - 1]
  // Numeric tails can be rewritten by a URL parser as IPv4. Accept only
  // the canonical dotted-decimal form for those names.
  let numeric_suffix = last.iter().all(unit => '0' <= unit && unit <= '9') ||
    (
      last.has_prefix("0x") &&
      last
      .clamped_view(start=2)
      .iter()
      .all(unit => ('0' <= unit && unit <= '9') || ('a' <= unit && unit <= 'f'))
    )
  !numeric_suffix ||
  (
    !rooted &&
    labels.length() == 4 &&
    labels.iter().all(label => canonical_http_origin_decimal(label, 255))
  )
}

///|
/// A Site binds the serialized HTTPS authority bytes across the two physical
/// HTTP ports. Reject spellings that a transport would rewrite before sending.
fn canonical_installed_http_source_origin(origin : String) -> Bool {
  guard @credential.valid_origin(origin) else { return false }
  let authority = origin.clamped_view(start=8)
  match authority.split_once(":") {
    None => canonical_http_origin_host(authority)
    Some((host, port)) =>
      canonical_http_origin_host(host) &&
      port != "443" &&
      canonical_http_origin_decimal(port, 65535)
  }
}
