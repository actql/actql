///|
// Finite operator-selected disclosure settings only. Admission does not issue a
// grant, change Result classification, authorize an Account tuple or open data.
struct NativeLocalReadSelection {
  enabled : Bool
  principal : String
  connection : String
  result_names : Array[String]
  formats : Array[String]
  purpose : String
  sink : NativeLocalReadSink
  policy : NativeLocalReadPolicySelection
  max_bytes : Int64
  max_uses : Int32
  expiry : NativeLocalReadExpiry
}

///|
// Template DATA cannot reach the finite reader. It is narrowed only against
// the SAME authenticated committed Run/Result by the binding constructor.
struct NativeLocalReadPurpose {
  enabled : Bool
  principal : String
  connection : String
  names : NativeLocalReadNamePurpose
  formats : Array[String]
  purpose : String
  sink : NativeLocalReadSink
  policy : NativeLocalReadPolicySelection
  max_bytes : Int64
  max_uses : Int32
  expiry : NativeLocalReadExpiry
}

///|
priv enum NativeLocalReadNamePurpose {
  FiniteResultNames(Array[String])
  RequestedNamedResult
  RequestedOriginalResult
}

///|
fn NativeLocalReadPurpose::finite_selection(
  self : NativeLocalReadPurpose,
  names : Array[String],
) -> NativeLocalReadSelection {
  {
    enabled: self.enabled,
    principal: self.principal,
    connection: self.connection,
    result_names: names,
    formats: self.formats,
    purpose: self.purpose,
    sink: self.sink,
    policy: self.policy,
    max_bytes: self.max_bytes,
    max_uses: self.max_uses,
    expiry: self.expiry,
  }
}

///|
/// Syntax only, never a grant or a payload read. The returned purpose may
/// still require original-name narrowing before a finite selection exists.
pub fn NativeLocalReadPurpose::enabled(self : NativeLocalReadPurpose) -> Bool {
  self.enabled
}

///|
// Exactly one explicit selection. The Run alternative selects only the actual
// committed Result root, not every dependency in its retained Policy closure.
priv enum NativeLocalReadPolicySelection {
  ExplicitPolicyCids(Array[String])
  AcceptedRunPolicy
}

///|
/// An original destination choice only. Material still requires the actual
/// same-Host receiver and funded workspace before any read or allocation.
#derive(Eq, Debug)
pub(all) enum NativeLocalReadSink {
  Stdout
  Material
  File
  SDKRows
}

///|
priv enum NativeLocalReadExpiry {
  Absolute(String)
  AcceptedRunProfile(NativeLocalReadRunRoles)
}

///|
// Literal selectors for the original adopted files, never authorization.
priv struct NativeLocalReadRunRoles {
  profile_cid : String
  run_file : String
  retention_file : String
  store_file : String
}

///|
#derive(Eq, Debug)
pub(all) enum NativeLocalReadPolicyIssue {
  InvalidOriginal
  InvalidLimits
  UnsupportedSink
  UnsupportedFormat
  InvalidPolicyReference
}

///|
priv suberror LocalReadPolicyStop {
  LocalReadPolicyStop(NativeLocalReadPolicyIssue)
}

///|
fn[T] read_policy_decoded(
  value : Result[T, @decode.Issue],
) -> T raise LocalReadPolicyStop {
  match value {
    Ok(value) => value
    Err(_) => raise LocalReadPolicyStop(InvalidOriginal)
  }
}

///|
fn read_policy_field(
  object : @decode.ObjectView,
  key : String,
) -> @decode.Cursor raise LocalReadPolicyStop {
  read_policy_decoded(@decode.required(object, key))
}

///|
fn read_policy_text(
  object : @decode.ObjectView,
  key : String,
  maximum : Int32,
) -> String raise LocalReadPolicyStop {
  let value = read_policy_decoded(@decode.text(read_policy_field(object, key)))
  if value.is_empty() || value.length() > maximum || value.contains("\u{0000}") {
    raise LocalReadPolicyStop(InvalidOriginal)
  }
  value
}

///|
fn read_policy_cid(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for index in 7..<71 {
    let unit = value[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
fn read_policy_timestamp(value : String) -> Bool {
  // Reuse the canonical UTC timestamp Owner, including real calendar validity.
  // Parsing is not a clock, expiry decision, retention extension or grant.
  @values.timestamp_epoch_milliseconds(value) is Some(_)
}

///|
pub fn admit_native_local_read_purpose(
  text : String,
) -> Result[NativeLocalReadPurpose, NativeLocalReadPolicyIssue] {
  let original = match @local.admit_client_local_read_purpose_data(text) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        match issue {
          @local.ClientLocalReadDataIssue::InvalidOriginal => InvalidOriginal
          @local.ClientLocalReadDataIssue::InvalidLimits => InvalidLimits
          @local.ClientLocalReadDataIssue::UnsupportedSink => UnsupportedSink
          @local.ClientLocalReadDataIssue::UnsupportedFormat =>
            UnsupportedFormat
          @local.ClientLocalReadDataIssue::InvalidPolicyReference =>
            InvalidPolicyReference
        },
      )
  }
  Ok({
    enabled: original.enabled,
    principal: original.principal,
    connection: original.connection,
    names: match original.names {
      @local.ClientLocalReadNameData::FiniteResultNames(names) =>
        FiniteResultNames(names)
      @local.ClientLocalReadNameData::RequestedNamedResult =>
        RequestedNamedResult
      @local.ClientLocalReadNameData::RequestedOriginalResult =>
        RequestedOriginalResult
    },
    formats: original.formats,
    purpose: original.purpose,
    sink: match original.sink {
      @local.ClientLocalReadSinkData::Stdout => Stdout
      @local.ClientLocalReadSinkData::Material => Material
      @local.ClientLocalReadSinkData::File => File
    },
    policy: match original.policy {
      @local.ClientLocalReadPolicyData::ExplicitPolicyCids(cids) =>
        ExplicitPolicyCids(cids)
      @local.ClientLocalReadPolicyData::AcceptedRunPolicy => AcceptedRunPolicy
    },
    max_bytes: original.max_bytes,
    max_uses: original.max_uses,
    expiry: match original.expiry {
      @local.ClientLocalReadExpiryData::Absolute(expires_at) =>
        Absolute(expires_at)
      @local.ClientLocalReadExpiryData::AcceptedRunProfile(roles) =>
        AcceptedRunProfile({
          profile_cid: roles.profile_cid,
          run_file: roles.run_file,
          retention_file: roles.retention_file,
          store_file: roles.store_file,
        })
    },
  })
}

///|
/// Read-only destination DATA, never a receiver, read permit or workspace loan.
pub fn NativeLocalReadSelection::sink(
  self : NativeLocalReadSelection,
) -> NativeLocalReadSink {
  self.sink
}

///|
/// Syntax admission only; this is not an adopted configuration or read permit.
pub fn NativeLocalReadSelection::enabled(
  self : NativeLocalReadSelection,
) -> Bool {
  self.enabled
}

///|
/// Statically finite API. A requested-original template is intentionally not
/// representable as a NativeLocalReadSelection, even when syntax is valid.
pub fn admit_native_local_read_selection(
  text : String,
) -> Result[NativeLocalReadSelection, NativeLocalReadPolicyIssue] {
  match admit_native_local_read_purpose(text) {
    Err(issue) => Err(issue)
    Ok(purpose) =>
      match purpose.names {
        FiniteResultNames(names) => Ok(purpose.finite_selection(names))
        RequestedNamedResult | RequestedOriginalResult => Err(InvalidOriginal)
      }
  }
}

///|
fn NativeLocalReadPurpose::narrow_original(
  self : NativeLocalReadPurpose,
  name : String,
  original_exists : () -> Bool,
  prepare : (Int64, Int64) -> Bool,
) -> Result[NativeLocalReadSelection, NativeLocalReadBindingIssue] {
  if name.is_empty() || name.length() > 128 || name.contains("\u{0000}") {
    return Err(SelectionMismatch)
  }
  // Finite selection record1H7R4W + pinned one-name wrapper/backing2H2R2W
  // + returned Ok1H1R1W =4H10R7W. No growth or String copy occurs.
  // Use the existing pinned collection owner, not a raw-array assumption.
  guard @shape.reference_array_retained_extent(1L, 1L) is Some(array) &&
    @execution.preparation_representation_cost({
      record_headers: 2L + array.record_headers,
      reference_slots: 8L + array.reference_slots,
      scalar_words: 5L + array.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(cost) &&
    prepare(cost, cost) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  match self.names {
    FiniteResultNames(names) => {
      if !names.contains(name) || !original_exists() {
        return Err(SelectionMismatch)
      }
      // A finite list is narrowed to the selected name.
      Ok(self.finite_selection([name]))
    }
    RequestedNamedResult | RequestedOriginalResult => {
      if !original_exists() {
        return Err(SelectionMismatch)
      }
      Ok(self.finite_selection([name]))
    }
  }
}
