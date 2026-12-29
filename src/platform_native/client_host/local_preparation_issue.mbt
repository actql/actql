///|
pub(all) enum NativeLocalPreparationIssue {
  InvalidSelection
  ForeignInstallation
  AuthorizationDenied
  Adoption(NativeLocalAdoptionIssue)
  Credential(@credential.RemoteCredentialIssue)
  Issuer(NativeLocalCredentialIssuerIssue)
  Journal(NativeClientRunJournalIssue)
}
