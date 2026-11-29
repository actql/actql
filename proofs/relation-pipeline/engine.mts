// Test generation only. No production evaluator, comparator or checker import.
// The finite proof models the original small numeric/nullable row domain.
export type Scalar = number | null;
export type Occurrence = {id: string; values: Record<string, Scalar>};
type Field = {type: string; nullable: boolean};
export type Order = {origin?: string; kind?: string; total: boolean;
  keys?: Arguments['sort'][]; ties?: Order[]};
export type State = {
  fields: string[];
  schema: Record<string, Field>;
  producer: string;
  order: Order;
};
export interface Arguments {
  filter: {mode: 'true' | 'false'} | {mode: 'gt'; field: string; threshold: number};
  select: {fields: string[]};
  sort: {field: string; dir: 'asc' | 'desc'; nulls: 'first' | 'last'};
  take: {count: number; offset: number};
  rename: {mapping: Record<string, string>};
  distinct: Record<string, never>;
  derive: {field: string; output: string; increment: number};
}
type Name = keyof Arguments;
type Step = {[Key in Name]: {id: string; op: Key; args: Arguments[Key]}}[Name];
export type Case = {id: string; rows: Occurrence[]; steps: Step[]};
type Next = (upper: number) => number;
export type Descriptor<Key extends Name> = {
  name: Key;
  enabled: (state: State) => boolean;
  admits: (state: State, args: Arguments[Key]) => boolean;
  generate: (next: Next, state: State) => Arguments[Key];
  contract: (state: State, args: Arguments[Key], producer?: string) => State;
  syntax: (args: Arguments[Key]) => object;
  oracle: (rows: Occurrence[], args: Arguments[Key]) => Occurrence[];
  shrinks: (args: Arguments[Key], state: State) => Arguments[Key][];
};
export type Registry = readonly {[Key in Name]: Descriptor<Key>}[Name][];
export type Stage<Operation extends Name = Name> = {operation: Operation; args: Arguments[Operation]; input: Occurrence[]; output: Occurrence[];
  ids: string[]; columns: string[]; rows: Scalar[][]};

export type Oracle = Stage & {occurrences: Occurrence[]; stages: Stage[]; states: State[]};
export type Program = {source: string; steps: string; states: State[]};
export type ShrinkResult<Observation> = {original: Case; minimal: Case;
  history: {attempted: number; accepted: number}[]; localMinimal: boolean;
  finalCandidates: Case[]; finalObservations: Observation[]};

function registered<Key extends Name>(registry: Registry, name: Key): Descriptor<Key> | undefined {
  // Each descriptor has one operation name and one corresponding argument type.
  return registry.find(value => value.name === name) as Descriptor<Key> | undefined;
}

export const schema: Readonly<Record<string,Field>> = Object.freeze({ extra: { type: 'number', nullable: false },
  k: { type: 'number', nullable: true }, tag: { type: 'number', nullable: false } });
export const clone = <Value,>(x: Value): Value => JSON.parse(JSON.stringify(x));
export const canonicalFields = (fields: Iterable<string>): string[] => [...fields].sort();
export const towardsZero = (n: number): number[] => n === 0 ? [] : [0,
  ...Array.from({ length: Math.abs(n) - 1 }, (_, i) => (i + 1) * Math.sign(n))];
export function random(seed: number): Next {
  let state = seed >>> 0 || 1;
  return n => {
    state ^= state << 13; state ^= state >>> 17; state ^= state << 5;
    return (state >>> 0) % n;
  };
}
export function initialState(): State {
  return { fields: Object.keys(schema), schema: clone(schema),
    producer: 'prior', order: { origin: 'prior', kind: 'owned Values occurrence', total: true, ties: [] } };
}
export function inspect(testCase: Case, registry: Registry): State[] {
  if (testCase.rows.length > 6 || !testCase.rows.every(row => typeof row.id === 'string' &&
      JSON.stringify(Object.keys(row.values).sort()) === JSON.stringify(Object.keys(schema).sort()) &&
      Object.keys(schema).every(field => {
        const scalar = row.values[field];
        return scalar === null ? schema[field].nullable : Number.isInteger(scalar) && Math.abs(scalar) <= 2;
      }))) throw new Error('Outside row domain');
  if (new Set(testCase.rows.map(row => row.id)).size !== testCase.rows.length) throw new Error('Duplicate occurrence id');
  if (!testCase.steps.length || testCase.steps.length > 5) throw new Error('Outside length domain');
  if (new Set(testCase.steps.map(s => s.id)).size !== testCase.steps.length ||
      testCase.steps.some(s => typeof s.id !== 'string')) throw new Error('Invalid operation occurrence id');
  let state = initialState();
  const states = [clone(state)];
  for (const [index, step] of testCase.steps.entries()) {
    const descriptor = registered(registry, step.op);
    if (!descriptor || !descriptor.admits(state, step.args)) throw new Error('Unmet operation premise');
    state = descriptor.contract(state, step.args, `s${index}`);
    state.producer = `s${index}`;
    states.push(clone(state));
  }
  return states;
}
export function oracle(testCase: Case, registry: Registry): Oracle {
  const states = inspect(testCase, registry);
  let rows = clone(testCase.rows);
  const stages: Stage[] = [];
  for (const [index, step] of testCase.steps.entries()) {
    const descriptor = registered(registry, step.op);
    const input = clone(rows);
    rows = descriptor!.oracle(rows, step.args);
    stages.push({ operation: step.op, args: clone(step.args), input, output: clone(rows), ids: rows.map(r => r.id),
      columns: states[index + 1].fields, rows: rows.map(r => states[index + 1].fields.map(f => r.values[f])) });
  }
  return { ...stages[stages.length - 1], occurrences: rows, stages, states };
}
export function program(testCase: Case, registry: Registry): Program {
  const states = inspect(testCase, registry);
  return { source: JSON.stringify([{ values: { schema, rows: testCase.rows.map(r => r.values) }, as: 'seed' }]),
    steps: JSON.stringify(testCase.steps.map((step, index) => ({
      from: states[index].producer, ...registered(registry, step.op)!.syntax(step.args), as: `s${index}`,
    }))), states };
}
function rows(next: Next, index: number) {
  const output: Occurrence[] = [];
  for (let i = 0, count = next(7); i < count; i++) {
    const values = i > 0 && next(4) === 0 ? clone(output[output.length - 1].values)
      : { extra: next(5) - 2, k: next(4) === 0 ? null : next(5) - 2, tag: next(5) - 2 };
    output.push({ id: `${index}:r${i}`, values });
  }
  return output;
}
function build(next: Next, registry: Registry, inputRows: Occurrence[], length: number, names: readonly Name[] | null, id: string) {
  let state = initialState();
  const steps: Step[] = [];
  for (let index = 0; index < length; index++) {
    const available = registry.filter(d => d.enabled(state));
    const descriptor = names ? available.find(d => d.name === names[index]) : available[next(available.length)];
    if (!descriptor) throw new Error('Coverage construction cannot satisfy premise');
    // The same selected descriptor generated the arguments for this step.
    const operation = descriptor as Descriptor<Name>;
    const args = operation.generate(next, state);
    steps.push({ id: `n${index}`, op: operation.name, args } as Step);
    state = operation.contract(state, args, `s${index}`);
    state.producer = `s${index}`;
  }
  const result = { id, rows: inputRows, steps };
  inspect(result, registry);
  return result;
}
export function generate(registry: Registry, seed = 105106, count = 48): Case[] {
  const next = random(seed);
  const result: Case[] = [];
  const profiles = [[], [{ extra: 0, k: null, tag: 1 }, { extra: 0, k: null, tag: -1 }],
    [{ extra: 1, k: 1, tag: 1 }, { extra: 1, k: 1, tag: 1 }],
    [{ extra: 0, k: 1, tag: 2 }, { extra: 0, k: 1, tag: -1 }, { extra: 0, k: 1, tag: 0 }],
    [{ extra: 1, k: null, tag: 0 }, { extra: 0, k: -1, tag: 1 }, { extra: -1, k: 1, tag: 0 }]];
  // Same enumeration for any registry; no operation-specific combination list.
  for (const left of registry) for (const right of registry) {
    const input = profiles[result.length % profiles.length].map((values, i) => ({ id: `${result.length}:r${i}`, values: clone(values) }));
    result.push(build(next, registry, input, 2,
      [left.name, right.name], `pair:${left.name}/${right.name}`));
  }
  for (let i = 0; i < count; i++) result.push(build(next, registry, rows(next, i), 2 + next(3), null, `seed:${seed}:${i}`));
  return result;
}
export function candidates(testCase: Case, registry: Registry): Case[] {
  const values: Case[] = [];
  const add = (candidate: Case) => {
    try { inspect(candidate, registry); } catch { return; }
    values.push(candidate);
  };
  for (let i = 0; i < testCase.steps.length; i++) {
    const value = clone(testCase); value.steps.splice(i, 1); add(value);
  }
  for (let i = 0; i < testCase.rows.length; i++) {
    const value = clone(testCase); value.rows.splice(i, 1); add(value);
  }
  for (const [i, row] of testCase.rows.entries()) for (const field of Object.keys(schema)) {
    if (schema[field].nullable && row.values[field] !== null) {
      const value = clone(testCase); value.rows[i].values[field] = null; add(value);
    }
    // Strictly decrease absolute magnitude; NULL is already an atomic value.
    const original = row.values[field];
    if (original !== null) for (const scalar of towardsZero(original)) {
      const value = clone(testCase); value.rows[i].values[field] = scalar; add(value);
    }
  }
  // Reduce an equality class together: otherwise a tied pair cannot shrink
  // its common key without losing the very order mismatch being preserved.
  for (const field of Object.keys(schema)) for (const old of new Set(testCase.rows.map(r => r.values[field]))) {
    const smaller = old === null ? [] : [...towardsZero(old), ...(schema[field].nullable ? [null] : [])];
    for (const scalar of smaller) {
      const value = clone(testCase);
      value.rows.forEach(row => { if (row.values[field] === old) row.values[field] = scalar; });
      add(value);
    }
  }
  const states = inspect(testCase, registry);
  for (const [i, step] of testCase.steps.entries()) {
    for (const args of registered(registry, step.op)!.shrinks(step.args, states[i])) {
      const value = clone(testCase); value.steps[i].args = args; add(value);
    }
  }
  const unique = new Map(values.map(value => [JSON.stringify(value), value]));
  unique.delete(JSON.stringify(testCase));
  return [...unique.values()];
}
export async function shrink<Observation>(testCase: Case, registry: Registry,
  observe: (cases: Case[]) => Promise<Observation[]> | Observation[],
  preserves: (value: Case, observation: Observation) => boolean): Promise<ShrinkResult<Observation>> {
  let current = clone(testCase);
  const history = [];
  while (true) {
    const reductions = candidates(current, registry);
    const observations = reductions.length ? await observe(reductions) : [];
    const index = reductions.findIndex((value, i) => preserves(value, observations[i]));
    history.push({ attempted: reductions.length, accepted: index });
    if (index < 0) return { original: testCase, minimal: current, history,
      localMinimal: true, finalCandidates: reductions, finalObservations: observations };
    current = reductions[index];
  }
}
