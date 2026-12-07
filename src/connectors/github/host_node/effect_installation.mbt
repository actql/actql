///|
#external
pub type EffectInstallationPorts

///|
#external
priv type EffectSite

///|
#external
priv type EffectPublication

///|
#external
priv type EffectPreparation

///|
#external
priv type OpenedEffectSite

///|
#external
pub type InstalledCommentEffect

///|
priv suberror EffectInstallationFailure {
  EffectPortRefused(@journal.HostError)
}

///|
extern "js" fn missing_installation_value() -> @journal.HostError =
  #|() => Object.assign(new Error('InstalledGitHubInitializationUnavailable'), {code: 'InstalledGitHubInitializationUnavailable'})

///|
async fn[T] effect_installation_value(
  action : ((T) -> Unit, (@journal.HostError) -> Unit) -> @js_async.Promise[
    Unit,
  ],
) -> T raise EffectInstallationFailure {
  let result = try! @journal.await_host(
    action,
    cause => cause,
    missing_installation_value(),
  )
  match result {
    Ok(value) => value
    Err(cause) => raise EffectPortRefused(cause)
  }
}

///|
extern "js" fn EffectInstallationPorts::read_site(
  self : Self,
  done : (EffectSite) -> Unit,
  refused : (@journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, done, refused) => Promise.resolve().then(() => ports.readSite()).then(done, refused)

///|
extern "js" fn EffectInstallationPorts::read_publication(
  self : Self,
  site : EffectSite,
  done : (EffectPublication) -> Unit,
  refused : (@journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, site, done, refused) => Promise.resolve().then(() => ports.readPublication(site)).then(done, refused)

///|
extern "js" fn EffectInstallationPorts::prepare(
  self : Self,
  publication : EffectPublication,
  done : (EffectPreparation) -> Unit,
  refused : (@journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, publication, done, refused) => Promise.resolve().then((done, refused) => ports.prepare(publication, done, refused)).then(done, refused)

///|
extern "js" fn EffectInstallationPorts::open_site(
  self : Self,
  site : EffectSite,
  publication : EffectPublication,
  done : (OpenedEffectSite) -> Unit,
  refused : (@journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, site, publication, done, refused) => Promise.resolve().then(() => ports.openSite(site, publication)).then(done, refused)

///|
extern "js" fn EffectInstallationPorts::install(
  self : Self,
  site : EffectSite,
  publication : EffectPublication,
  prepared : EffectPreparation,
  opened : OpenedEffectSite,
  done : (InstalledCommentEffect) -> Unit,
  refused : (@journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, site, publication, prepared, opened, done, refused) => Promise.resolve().then((done, refused) => ports.install(site, publication, prepared, opened, done, refused)).then(done, refused)

///|
extern "js" fn EffectInstallationPorts::retain_failure(
  self : Self,
  opened : OpenedEffectSite,
  cause : @journal.HostError,
  done : (@journal.HostError) -> Unit,
  refused : (@journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, opened, cause, done, refused) => Promise.resolve().then(() => ports.retainFailure(opened, cause)).then(done, refused)

///|
extern "js" fn reject_effect_installation(
  cause : @journal.HostError,
) -> InstalledCommentEffect = "cause => Promise.reject(cause)"

///|
async fn install_comment_effect(
  ports : EffectInstallationPorts,
) -> InstalledCommentEffect raise EffectInstallationFailure {
  let site = effect_installation_value((done, refused) => {
    ports.read_site(done, refused)
  })
  let publication = effect_installation_value((done, refused) => {
    ports.read_publication(site, done, refused)
  })
  let prepared = effect_installation_value((done, refused) => {
    ports.prepare(publication, done, refused)
  })
  let opened = effect_installation_value((done, refused) => {
    ports.open_site(site, publication, done, refused)
  })
  effect_installation_value((done, refused) => {
    ports.install(site, publication, prepared, opened, done, refused)
  }) catch {
    EffectPortRefused(cause) => {
      let retained = effect_installation_value((done, refused) => {
        ports.retain_failure(opened, cause, done, refused)
      })
      raise EffectPortRefused(retained)
    }
  }
}

///|
/// Open the authorized Site only after the original profile and its published
/// mapping inputs are ready. Transfer cleanup only once a Site has been opened.
#export_name("githubInstallCommentEffect")
pub fn github_install_comment_effect(
  ports : EffectInstallationPorts,
) -> @js_async.Promise[InstalledCommentEffect] {
  @js_async.Promise::from_async(() => {
    install_comment_effect(ports) catch {
      EffectPortRefused(cause) => reject_effect_installation(cause)
    }
  })
}
