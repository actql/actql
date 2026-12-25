///|
pub(all) enum RestHttpsOriginPolicy {
  Configured
  Default(String)
  Fixed(String)
}

///|
pub fn RestHttpsOriginPolicy::select(
  self : Self,
  configured : String?,
) -> String? {
  let origin = match self {
    Configured => configured
    Default(value) => Some(configured.unwrap_or(value))
    Fixed(value) =>
      if configured.map_or(true, actual => actual == value) {
        Some(value)
      } else {
        None
      }
  }
  origin.filter(rest_https_origin_valid)
}

///|
/// A credential targets an HTTPS authority. The operation supplies its path.
pub fn rest_https_authority_valid(value : String) -> Bool {
  value.length() > 8 &&
  value.length() <= 2048 &&
  value.has_prefix("https://") &&
  value
  .clamped_view(start=8)
  .iter()
  .all(character => {
    character != '/' &&
    character != '@' &&
    character != '#' &&
    character != '?' &&
    character != '\u{0}' &&
    !character.is_whitespace()
  })
}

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
fn canonical_http_origin_ipv6_groups(part : StringView) -> Array[StringView] {
  if part.is_empty() {
    []
  } else {
    part.split(":").collect()
  }
}

///|
fn http_origin_ipv6_zero_run(groups : Array[StringView]) -> Int32 {
  let mut longest = 0
  let mut run = 0
  for group in groups {
    run = if group == "0" { run + 1 } else { 0 }
    longest = Int32::max(longest, run)
  }
  longest
}

///|
fn canonical_http_origin_ipv6(host : StringView) -> Bool {
  let parts = host.split_once("::")
  let (left, right) = match parts {
    None => (canonical_http_origin_ipv6_groups(host), [])
    Some((left, right)) =>
      (
        canonical_http_origin_ipv6_groups(left),
        canonical_http_origin_ipv6_groups(right),
      )
  }
  for groups in [left, right] {
    guard groups
      .iter()
      .all(group => {
        group.length() >= 1 &&
        group.length() <= 4 &&
        (group.length() == 1 || !group.has_prefix("0")) &&
        group
        .iter()
        .all(unit => {
          ('0' <= unit && unit <= '9') || ('a' <= unit && unit <= 'f')
        })
      }) else {
      return false
    }
  }
  let omitted = 8 - left.length() - right.length()
  if parts is None {
    omitted == 0 && http_origin_ipv6_zero_run(left) < 2
  } else {
    // URL serialization compresses the first longest run of zero groups.
    omitted >= 2 &&
    left.last() != Some("0") &&
    right.get(0) != Some("0") &&
    http_origin_ipv6_zero_run(left) < omitted &&
    http_origin_ipv6_zero_run(right) <= omitted
  }
}

///|
/// A Site binds the serialized HTTPS authority bytes across the two physical
/// HTTP ports. Reject spellings that a transport would rewrite before sending.
pub fn rest_https_origin_valid(origin : String) -> Bool {
  guard rest_https_authority_valid(origin) else { return false }
  let authority = origin.clamped_view(start=8)
  if authority.has_prefix("[") {
    guard authority.clamped_view(start=1).split_once("]")
      is Some((host, suffix)) &&
      canonical_http_origin_ipv6(host) else {
      return false
    }
    return suffix.is_empty() ||
      (
        suffix.has_prefix(":") &&
        suffix.clamped_view(start=1) != "443" &&
        canonical_http_origin_decimal(suffix.clamped_view(start=1), 65535)
      )
  }
  match authority.split_once(":") {
    None => canonical_http_origin_host(authority)
    Some((host, port)) =>
      canonical_http_origin_host(host) &&
      port != "443" &&
      canonical_http_origin_decimal(port, 65535)
  }
}
