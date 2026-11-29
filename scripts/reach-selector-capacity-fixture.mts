// Acceptance input only. This module is not shipped in an ActQL package.
type ReachStep = {reach?: {max_depth: number}};
export type ReachSelectorChainProgram = {stages: [{steps: [
  ReachStep & {values: {rows: {id: string}[]}},
  ReachStep & {values: {rows: {src: string; dst: string}[]}},
  ReachStep,
  {reach: {max_depth: number}},
  ...ReachStep[],
]}]};

export function reachSelectorChainSource(template: string, count: number) {
  if (!Number.isInteger(count) || count < 1 || count > 99) {
    throw new Error('InvalidReachChainFixtureSize');
  }
  if (template.trimStart().startsWith('{')) {
    const program: ReachSelectorChainProgram = JSON.parse(template);
    const steps = program.stages[0].steps;
    const id = (index: number) => `N${String(index).padStart(2, '0')}`;
    steps[0].values.rows = Array.from({length: count}, (_, i) =>
      ({id: id(count - i - 1)}));
    steps[1].values.rows = Array.from({length: count - 1}, (_, i) =>
      ({src: id(i), dst: id(i + 1)}));
    steps.find(step => step.reach)!.reach!.max_depth = count - 1;
    return JSON.stringify(program);
  }
  if (!template.includes('DATA seeds = FROM nodes;')) {
    throw new Error('ReachChainFixtureRequiresSharedProducer');
  }
  const id = (index: number) => `N${String(index).padStart(2, '0')}`;
  const nodes = Array.from({length: count}, (_, index) =>
    ({id: id(count - index - 1)}));
  const edges = Array.from({length: count - 1}, (_, index) =>
    ({src: id(index), dst: id(index + 1)}));
  let source = template;
  for (const [before, after] of [
    ['"rows":[{"id":"A"},{"id":"B"}]',
      '"rows":' + JSON.stringify(nodes)],
    ['"rows":[{"src":"A","dst":"B"}]',
      '"rows":' + JSON.stringify(edges)],
    ['max_depth: 2', `max_depth: ${count - 1}`],
  ]) {
    if (!source.includes(before)) throw new Error('ReachChainFixtureDrift');
    source = source.replace(before, after);
  }
  return source;
}
