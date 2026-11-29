import {oracle, type Case, type Occurrence, type Oracle, type Registry} from './engine.mjs';
import {sites, type MutationVariant} from './sites.mjs';
import {connectionAnchor, connectionMismatch, type orderMismatch} from './mismatch.mjs';
type DistinctKind = 'distinct compares only first column' | 'distinct reverses surviving row order';
type DistinctAnchor = Readonly<{kind: DistinctKind; step: string; field: string; rows: readonly string[]}>;
type DistinctObservation = Parameters<typeof orderMismatch>[1];
type DistinctVariant = MutationVariant<DistinctAnchor, DistinctObservation>;
type HandoffVariant = MutationVariant<ReturnType<typeof connectionAnchor>, Parameters<typeof connectionMismatch>[1]>;

const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);
const oneDistinct = (c: Case) => c.steps.filter(s => s.op === 'distinct').length === 1;
const firstEdge = (c: Case) => c.steps.length >= 2 && c.steps.slice(0, 2).some(s => s.op === 'distinct');
function semanticMismatch(c: Case, observed: DistinctObservation, anchor: DistinctAnchor, registry: Registry): boolean {
  if (!oneDistinct(c) || !observed?.checked || !observed.registered || observed.kind !== 'complete') return false;
  const step = c.steps.find(s => s.id === anchor.step && s.op === 'distinct');
  if (!step) return false;
  const expected = oracle(c, registry), index = c.steps.indexOf(step), stage = expected.stages[index];
  const rows = anchor.rows.map(id => stage.input.find(r => r.id === id));
  if (!rows.every(row => row !== undefined)) return false;
  const field = expected.states[index + 1].fields[0];
  if (anchor.kind === 'distinct compares only first column' && (field !== anchor.field ||
    rows[0].values[field] !== rows[1].values[field] || same(rows[0].values, rows[1].values))) return false;
  // The defect must remain observable on the same two input occurrences. Do
  // not shrink it into another failure or an invisible duplicate identity.
  if (!expected.ids.includes(anchor.rows[0]) || !expected.ids.includes(anchor.rows[1])) return false;
  const wrong = registry.map(d => d.name !== 'distinct' ? d : { ...d, oracle: (input: Occurrence[]) => {
    const kept: Occurrence[] = [];
    for (const row of input) {
      const fields = Object.keys(row.values).sort();
      if (!kept.some(prior => (anchor.kind === 'distinct compares only first column' ? [fields[0]] : fields)
        .every(f => prior.values[f] === row.values[f]))) kept.push(row);
    }
    if (anchor.kind === 'distinct reverses surviving row order') {
      return kept.reverse();
    }
    return kept;
  } });
  const defect = oracle(c, wrong);
  const finalKeys = anchor.rows.map(id => {
    const row = expected.occurrences.find(r => r.id === id);
    return JSON.stringify(expected.columns.map(f => row!.values[f]));
  });
  const keys = (result: Oracle) => result.rows.map(row => JSON.stringify(row));
  const good = keys(expected), bad = keys(defect);
  if (anchor.kind === 'distinct compares only first column') {
    if (!finalKeys.some(key => good.filter(k => k === key).length > bad.filter(k => k === key).length)) return false;
  } else {
    if (finalKeys[0] === finalKeys[1] || finalKeys.some(key => good.filter(k => k === key).length !== 1 || bad.filter(k => k === key).length !== 1) ||
      good.indexOf(finalKeys[0]) >= good.indexOf(finalKeys[1]) || bad.indexOf(finalKeys[0]) <= bad.indexOf(finalKeys[1])) return false;
  }
  return same(observed.columns, expected.columns) && !same(expected.rows, defect.rows) && same(observed.rows, defect.rows);

}
function anchorFor(kind: DistinctKind, c: Case, observed: DistinctObservation,
  registry: Registry): DistinctAnchor | null {
  if (!oneDistinct(c)) return null;
  const step = c.steps.find(s => s.op === 'distinct');
  if (!step) return null;
  const expected = oracle(c, registry);
  const stage = expected.stages[c.steps.indexOf(step)];
  for (let i = 0; i < stage.input.length; i++) for (let j = i + 1; j < stage.input.length; j++) {
    const anchor: DistinctAnchor = { kind, step: step.id, field: expected.states[c.steps.indexOf(step) + 1].fields[0],
      rows: [stage.input[i].id, stage.input[j].id] };
    if (semanticMismatch(c, observed, anchor, registry)) return anchor;
  }
  return null;
}
const valuesMutations: DistinctVariant[] = [
  { name: 'distinct-first-column-only', path: 'src/execution_relation/bounded_binding_rows.mbt',
    before: 'PrepareDistinctTerms => {\n        if state.column == state.output_names.length()',
    after: 'PrepareDistinctTerms => {\n        if state.column == 1',
    eligible: oneDistinct,
    anchor: (c, o, registry) => anchorFor('distinct compares only first column', c, o, registry), preserves: semanticMismatch },
  { name: 'distinct-reversed-survivors', path: 'src/execution_relation/bounded_binding_rows.mbt',
    before: 'let rows = match finish_admitted_output(output) {',
    after: 'if state.distinct && !state.dedupe {\n          let entries = output.buffer.rows\n          let mut left = 0\n          let mut right = entries.length() - 1\n          while left < right {\n            let row = entries[left]\n            entries[left] = entries[right]\n            entries[right] = row\n            left += 1\n            right -= 1\n          }\n        }\n        let rows = match finish_admitted_output(output) {',
    eligible: oneDistinct,
    anchor: (c, o, registry) => anchorFor('distinct reverses surviving row order', c, o, registry), preserves: semanticMismatch },
];
const handoffMutation: HandoffVariant = { ...sites[0], name: 'distinct-handoff-wrong-port', eligible: firstEdge,
    anchor: c => connectionAnchor(c),
    preserves: (c, o, anchor) => firstEdge(c) && connectionMismatch(c, o, anchor) };
export const distinctMutations: (DistinctVariant | HandoffVariant)[] = [...valuesMutations, handoffMutation];
