///|
/// One Check borrows the complete adopted registration range and the
/// independent current decision. Only the authorized projection is returned.
pub struct NativeLocalCheckNamespaceEvidence {
  priv capture : NativeLocalJournalCapture
  priv environment : @checked.CheckEnvironment
  priv publication_wire : String
  priv scope : String
  priv adoption : String
  priv account : String
  priv name : String
  priv projection : NativeLocalCheckNamespaceProjection
}

///|
priv enum NativeLocalCheckNamespaceProjection {
  QueryAlias(String)
  Selector(@local_input.ClientCheckSourceSelectorRange)
}

///|
fn NativeLocalJournalCapture::check_namespace_account(
  self : Self,
  principal : String,
  https_subject : NativeLocalConfiguredHttpsCheckSubject?,
) -> @authorization.AdmittedAccountConfiguration? {
  match https_subject {
    Some(subject) if subject.principal == principal &&
      physical_equal(subject.capture, self) => subject.account
    Some(_) => None
    None => self.configuration_in_original_read().to_option()
  }
}

///|
fn NativeLocalJournalCapture::allows_check_namespace(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  name : String,
) -> Bool {
  self.evaluate_read_account(account, {
    principal,
    connection: "actql-source-namespace",
    resource: name,
    operation: "inspect_absence",
  })
  is @authorization.Allow(_)
}

///|
fn namespace_covers_originals(
  selection : NativeLocalSourceNamespaceSelection,
  original_names : Array[String],
) -> Bool {
  selection.profiles.length() == original_names.length() &&
  selection.profiles.all(name => original_names.contains(name))
}

///|
/// Each Catalog member must come from a selected Resident binding or a
/// declared view on the original Site. The Environment can contain other
/// members, including packaged evidence which supplies no registration.
fn NativeLocalJournalCapture::check_namespace_source_views(
  self : Self,
  environment : @checked.CheckEnvironment,
  installed : NativeLocalInstalledSources,
  describe_site : NativeLocalSiteInventory?,
) -> Bool {
  let wire = @checked.checking_environment_wire(environment)
  let count = @environment.member_count(wire, SchemaSnapshots)
  let with_sites = installed.https_site() is Some(_)
  let retained = operator_metadata_price(
    operator_metadata_units(
      count.to_int64() + 4L,
      6L * count.to_int64(),
      0L,
      0L,
    ),
  ) catch {
    _ => return false
  }
  guard self.fund_saved_result_read_metadata(retained, retained) else {
    return false
  }
  let resident : Set[(String, String)] = Set(
    installed.catalog_source_bindings(),
  )
  let covered : Set[String] = Set([])
  let matched : Set[(String, String)] = Set([])
  for index in 0..<count {
    guard @environment.member_at(wire, SchemaSnapshots, index) is Some(snapshot) else {
      return false
    }
    let body = @environment.member_body(snapshot)
    let field = name => {
      @decode.lookup_original_field(body, name).bind(value => {
        @decode.text(value).to_option()
      })
    }
    guard field("source_ref") is Some(reference) &&
      field("source_contract_cid") is Some(contract) &&
      field("source_view_contract_cid") is Some(view_cid) else {
      return false
    }
    let binding = (reference, contract)
    if resident.contains(binding) {
      matched.insert(binding)
      covered.insert(view_cid)
    } else if with_sites &&
      describe_site is Some(describe) &&
      describe.checked_view(reference, view_cid)
      is Ok(Some({ profile: site, .. })) &&
      @rows.row_declaration_view(site.declaration, reference) is Some(view) &&
      view.view_cid == view_cid {
      covered.insert(view_cid)
    }
  }
  guard matched.length() == resident.length() else { return false }
  let views = @environment.member_count(wire, SourceViews)
  guard covered.length() == views else { return false }
  for index in 0..<views {
    guard @environment.member_at(wire, SourceViews, index) is Some(view) &&
      @decode.lookup_original_field(
        @environment.member_body(view),
        "contract_cid",
      ).bind(value => @decode.text(value).to_option())
      is Some(cid) &&
      covered.contains(cid) else {
      return false
    }
  }
  true
}

///|
/// Read metadata from the adopted Source owner. The normal Check keeps its
/// audience-filtered publication and never runs against the private aliases.
pub fn NativeLocalFileRun::check_namespace_evidence_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  context : NativeLocalAdoptedRequestEnvironment,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  publication_wire : String,
  principal : String,
  scope : String,
  format : @frontend.Format,
  https_subject~ : NativeLocalConfiguredHttpsCheckSubject? = None,
  describe_site~ : NativeLocalSiteInventory? = None,
) -> NativeLocalCheckNamespaceEvidence? {
  guard journal.retained_operator_settings() is Some((settings, _, _)) &&
    journal.opening is JournalAcquired(host) &&
    @source_publication.prepared_published_query_environment_publication_matches(
      publication, environment, publication_wire,
    ) &&
    physical_equal(context.environment, environment) else {
    return None
  }
  let program = format is (@frontend.Json | @frontend.Yaml)
  let (aliases, selectors) = settings.source_check_namespaces
  let selected = if program { selectors } else { aliases }
  let names = settings.source_configurations
  guard selected is Some(selection) &&
    namespace_covers_originals(selection, names) &&
    !self.has_project_source_inputs() &&
    journal.check_namespace_account(principal, https_subject) is Some(account) &&
    journal.allows_check_namespace(account, principal, selection.name) &&
    journal.check_current_in_original_read() is Ok(_) else {
    return None
  }
  let registrations = match context.source {
    None => {
      guard names.is_empty() && self.declared_sources() is None else {
        return None
      }
      []
    }
    Some(source) => {
      let retained = host.session.retained_product.bind(owner => {
        owner.operator_source
      })
      guard (
          (retained is Some(original) && physical_equal(original, source)) ||
          (
            host.session.source_originals is Some(original) &&
            physical_equal(original, source)
          )
        ) &&
        source.originals.length() == names.length() &&
        journal.read_adopted_source_material(source, principal, true) is Ok(_) else {
        return None
      }
      if names.is_empty() {
        []
      } else {
        [context.environment]
      }
    }
  }
  let projection = if program {
    guard @local_input.client_program_check_prepared_source_selector_range(
        environment, publication, registrations,
      )
      is Some(range) else {
      return None
    }
    if context.source is Some(installed) &&
      !names.is_empty() &&
      !journal.check_namespace_source_views(
        environment, installed, describe_site,
      ) {
      return None
    }
    Selector(range)
  } else {
    guard native_local_request_source_publication(
        environment,
        self.declared_sources(),
        installed=context.source,
        journal=Some(journal),
        describe_site~,
      )
      is Ok((_, complete)) else {
      return None
    }
    QueryAlias(complete)
  }
  Some({
    capture: journal,
    environment,
    publication_wire,
    scope,
    adoption: host.adoption_cid(),
    account: account.configuration_cid(),
    name: selection.name,
    projection,
  })
}

///|
/// Revalidate the same Check before releasing a report. In particular an
/// HTTPS subject can lose the permission while the original Read is lent.
pub fn NativeLocalCheckNamespaceEvidence::current(
  self : Self,
  journal : NativeLocalJournalCapture,
  principal : String,
  https_subject~ : NativeLocalConfiguredHttpsCheckSubject? = None,
) -> Bool {
  guard physical_equal(self.capture, journal) &&
    journal.check_current_in_original_read() is Ok(_) &&
    journal.check_namespace_account(principal, https_subject) is Some(account) &&
    account.configuration_cid() == self.account else {
    return false
  }
  journal.allows_check_namespace(account, principal, self.name)
}
