// Give the loader and sequence tests the real HTTP state owner. Each test
// still supplies its own original-read, credential and transport fixtures.
const runtime = await import(new URL(
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);
export const kintoneManagedHttpFixturePorts = Object.freeze({
  clientProgramKintoneOpenManagedHttpRead: runtime.clientProgramKintoneOpenManagedHttpRead,
  clientProgramKintoneRequireManagedHttpRead: runtime.clientProgramKintoneRequireManagedHttpRead,
  clientProgramKintoneManagedHttpColumns: runtime.clientProgramKintoneManagedHttpColumns,
  clientProgramKintoneManagedHttpRequest: runtime.clientProgramKintoneManagedHttpRequest,
  clientProgramKintoneProjectManagedHttpRead: runtime.clientProgramKintoneProjectManagedHttpRead,
  clientProgramKintoneRetireManagedHttpRead: runtime.clientProgramKintoneRetireManagedHttpRead,
  clientProgramKintoneManagedHttpCapacity: runtime.clientProgramKintoneManagedHttpCapacity,
  clientProgramKintoneRunManagedHttpRead: runtime.clientProgramKintoneRunManagedHttpRead,
  clientProgramKintoneRequireHttpReadStatus: runtime.clientProgramKintoneRequireHttpReadStatus,
  clientProgramKintoneHttpTarget: runtime.clientProgramKintoneHttpTarget,
  clientProgramKintoneOpenFormHttpOccurrences: runtime.clientProgramKintoneOpenFormHttpOccurrences,
  clientProgramKintoneTakeSourceFormIndex: runtime.clientProgramKintoneTakeSourceFormIndex,
});
