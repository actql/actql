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
fn canonical_http_origin_ipv6(address : StringView) -> Bool {
  let compressed = address.split_once("::")
  let (before, after) = match compressed {
    Some((first, last)) => (first, last)
    None => (address, "")
  }
  let head = if before.is_empty() { [] } else { before.split(":").collect() }
  let tail = if after.is_empty() { [] } else { after.split(":").collect() }
  let missing = 8 - head.length() - tail.length()
  guard (compressed is None && missing == 0) ||
    (compressed is Some(_) && missing >= 2) else {
    return false
  }
  let groups = head.copy()
  if compressed is Some(_) {
    for _ in 0..<missing {
      groups.push("0")
    }
  }
  groups.append(tail)
  let mut longest = 1
  let mut first = -1
  let mut zeros = 0
  for index, part in groups {
    guard !part.is_empty() &&
      part.length() <= 4 &&
      (part.length() == 1 || !part.has_prefix("0")) &&
      part
      .iter()
      .all(unit => ('0' <= unit && unit <= '9') || ('a' <= unit && unit <= 'f')) else {
      return false
    }
    if part == "0" {
      zeros = zeros + 1
      if zeros > longest {
        longest = zeros
        first = index - zeros + 1
      }
    } else {
      zeros = 0
    }
  }
  match compressed {
    None => first == -1
    Some(_) => first == head.length() && longest == missing
  }
}

///|
fn canonical_http_origin_host(host : StringView) -> Bool {
  guard !host.is_empty() &&
    host
    .iter()
    .all(unit => {
      ('a' <= unit && unit <= 'z') ||
      ('0' <= unit && unit <= '9') ||
      "!\"$&'()*+,-.;=_`{}~".contains(unit.to_string())
    }) else {
    return false
  }
  let labels = host.split(".").collect()
  let trailing_dot = labels[labels.length() - 1].is_empty()
  let label_count = if trailing_dot {
    labels.length() - 1
  } else {
    labels.length()
  }
  let last = labels[label_count - 1]
  let numeric_suffix = (
      !last.is_empty() && last.iter().all(unit => '0' <= unit && unit <= '9')
    ) ||
    (
      last.has_prefix("0x") &&
      last
      .clamped_view(start=2)
      .iter()
      .all(unit => ('0' <= unit && unit <= '9') || ('a' <= unit && unit <= 'f'))
    )
  !numeric_suffix ||
  (
    !trailing_dot &&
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
  if authority.has_prefix("[") {
    guard authority.clamped_view(start=1).split_once("]")
      is Some((address, suffix)) &&
      canonical_http_origin_ipv6(address) else {
      return false
    }
    suffix.is_empty() ||
    (
      suffix.has_prefix(":") &&
      suffix.clamped_view(start=1) != "443" &&
      canonical_http_origin_decimal(suffix.clamped_view(start=1), 65535)
    )
  } else {
    match authority.split_once(":") {
      None => canonical_http_origin_host(authority)
      Some((host, port)) =>
        canonical_http_origin_host(host) &&
        port != "443" &&
        canonical_http_origin_decimal(port, 65535)
    }
  }
}
