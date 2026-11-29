import {admitRunDefinition, originalRunPlanAdmissionEvidence, readStoredRunPlanOriginal} from './index.mjs';

const saved = JSON.parse(process.argv[2]) as {
  definition: string;
  original: NonNullable<Parameters<typeof readStoredRunPlanOriginal>[0]>;
  programCid: string;
  limits: Parameters<typeof readStoredRunPlanOriginal>[3];
  evidence: Parameters<typeof originalRunPlanAdmissionEvidence>[3];
};
const definition = admitRunDefinition(saved.definition);
const wire = readStoredRunPlanOriginal(saved.original, definition, saved.programCid, saved.limits);
let refused = false;
try {
  originalRunPlanAdmissionEvidence(saved.original as unknown as Parameters<typeof originalRunPlanAdmissionEvidence>[0],
    definition, saved.programCid, saved.evidence);
} catch (error) {
  refused = error instanceof Error && error.message === 'ForeignRunHostHandle';
}
console.log(JSON.stringify({wire, refused}));
