// A test-only continuation of the unchanged public deal-review Project.
// Both original Mock Tasks run through the installed Host; this fixture only
// authors their inputs and answers, never invokes a Model or an Effect itself.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {canonicalJson} from './configuration-wire.mjs';
import {nativeDependentModelOutputPolicy} from './native-dependent-model-run.mjs';
import {projectTemplateFiles} from '../../packages/native-cli/lib/project-template.mjs';

type ProjectFiles = Readonly<Record<string, string>>;
type MockConfig = {mock: {answers: Record<string, string>}};
export type ModelTaskRegistry = {tasks: Record<string, string>};
type FixtureStage = {
  id: string;
  inputs: Record<string, unknown>;
  from?: string;
  steps: {infer?: {contract: string; input: Record<string, {field: string}>}; [key: string]: unknown}[];
  results: Record<string, unknown>;
};
type FixtureProgram = {id: string; stages: FixtureStage[]; results: Record<string, unknown>};
type MockCatalog = {connections: {salesforce: {views: {resource: string; schema: unknown}[]}}};

export function twoModelDealReviewFiles() {
  const files = {...projectTemplateFiles('deal-review-mock')};
  const task = 'model-task:deal-review-confirm.v1';
  const config = JSON.parse(files['actql.config.json']) as MockConfig;
  config.mock.answers[task] = './mock/deal-review-confirm.v1.answers.yaml';
  files['actql.config.json'] = JSON.stringify(config, null, 2) + '\n';
  const registry = JSON.parse(files['model-tasks.json']) as ModelTaskRegistry;
  registry.tasks[task] = './model-tasks/deal-review-confirm.v1.yaml';
  files['model-tasks.json'] = JSON.stringify(registry, null, 2) + '\n';
  files['model-tasks/deal-review-confirm.v1.yaml'] = `task: ${task}
input:
  changed: {type: boolean, nullable: true}
  stage: {type: string, nullable: true}
  next_step: {type: string, nullable: true}
instructions: |
  Check only the first review's proposed change, stage and next step supplied
  in this input. Confirm it and repeat the exact stage and next step.
output:
  confirmed: boolean
  stage: string
  next_step: string
`;
  files['mock/deal-review-confirm.v1.answers.yaml'] = `task: ${task}
answers:
  default: {confirmed: false, stage: "", next_step: ""}
  by_key:
    "006Acme": {confirmed: true, stage: Negotiation, next_step: "Send revised pricing by Friday"}
    "006Globex": {confirmed: true, stage: "Closed Lost", next_step: "Revisit next fiscal year"}
`;
  files['deal-review.program.json'] = JSON.stringify(twoModelDealReviewProgram(files), null, 2) + '\n';
  return Object.freeze(files);
}

// The signed fixtures declare only their own review -> confirm edge. Keep
// unsigned Projects separate so missing authorization still fails closed.
export function signedTwoModelDealReviewFiles(variant = 'two-models'): ProjectFiles {
  const [originals, stage, step] = (() => {
    switch (variant) {
      case 'two-models': return [twoModelDealReviewFiles(), 0, 3] as const;
      case 'two-models-whole': return [twoModelWholeDealReviewFiles(), 1, 3] as const;
      case 'two-models-joined-whole': return [twoModelJoinedWholeDealReviewFiles(), 1, 2] as const;
      case 'two-models-joined-inputs': return [twoModelJoinedInputsDealReviewFiles(), 1, 1] as const;
      default: throw new Error('Unknown signed deal review fixture');
    }
  })();
  const files = {...originals};
  const typedAnswers = {
    profile: 'sha256:edadf04e63295c8f8212755301ed48e1ee7b060ec91b4d2519dbc512d5905ff7',
    binding: 'sha256:83ee4689dc8e2955091645d7d2e07dc821ce93fe453dac76ac4a81e37b8decbe',
  };
  const {stages} = JSON.parse(files['deal-review.program.json']) as FixtureProgram;
  const receiver = stages.findIndex(item => item.id === 'confirm');
  assert(receiver >= 0);
  const policy = nativeDependentModelOutputPolicy({...typedAnswers,
    task: variant === 'two-models-joined-inputs'
      ? 'sha256:d4db9c13954e9eb8f501447f8881bb6b3eb46d1248cb38d6e142765fe46f1855'
      : 'sha256:ba2d839eb17d7cdd90b27650376d05d421536eb28146a93a1d6dc4ba8466cae6',
    outputSchema: 'sha256:0d05df32d7be6d60f252d58ec6990fc1522ea2f9b7097fe6f5bd4f0746177dd6',
  }, {...typedAnswers,
    task: 'sha256:bfc321dc34a7c057afb8d5ba2e43f4f9acee05742a6e151e5f318b522598675a',
    outputSchema: 'sha256:1e88e9649644836cfc51f9697eee96199e9cfe03455ff5eae0cdddded286273c',
  }, {
    producer: {stage, step},
    receiver: {stage: receiver, step: stages[receiver].steps.findIndex(item => item.infer !== undefined)},
  });
  const config = JSON.parse(files['actql.config.json']) as MockConfig;
  const path = 'mock/upstream-model-outputs.json';
  files[path] = JSON.stringify(policy, null, 2) + '\n';
  files['actql.config.json'] = JSON.stringify({...config,
    mock: {...config.mock, upstream_model_outputs: './' + path}}, null, 2) + '\n';
  return Object.freeze(files);
}

// A distinct ordinary consumer: the first Model imports a real completed
// Whole Source Unit, while its files/Content reads remain in the Model Unit.
// Public roots expose both original Models and the separate producer so the
// consumer must read every declared Result, including on cold Saved recovery.
export function twoModelWholeDealReviewFiles() {
  const files = {...twoModelDealReviewFiles()};
  const program = JSON.parse(files['deal-review.program.json']) as FixtureProgram;
  const fields = ['id', 'name', 'StageName', 'NextStep'];
  program.id = 'fixture.deal-review-dependent-models-whole';
  program.stages[0].inputs.opportunities = {result: {stage: 'source_opportunities', result: 'rows'}};
  program.stages.unshift({id: 'source_opportunities', inputs: {
    opportunities: {connector: 'salesforce', resource: 'Opportunity'},
  }, from: 'opportunities', steps: [{select: fields, as: 'original'}],
  results: {rows: {from: 'original', fields}}});
  program.results = {
    answer: {from: {stage: 'source_opportunities', result: 'rows'}},
    main: {from: {stage: 'review', result: 'rows'}},
    ...program.results,
  };
  files['deal-review.program.json'] = JSON.stringify(program, null, 2) + '\n';
  return Object.freeze(files);
}

// Rejoin the original Source Unit and the completed confirmation at Apply.
// Each selected value has a distinct checked producer and Result import.
export function signedMixedDealReviewFiles(): ProjectFiles {
  const files = {...signedTwoModelDealReviewFiles('two-models-whole')};
  const program = JSON.parse(files['deal-review.program.json']) as FixtureProgram;
  program.id = 'fixture.deal-review-model-source-apply';
  const apply = program.stages.at(-1)!;
  apply.from = 'confirmed';
  apply.inputs.originals = {result: {stage: 'source_opportunities', result: 'rows'}};
  apply.steps.unshift({join: {
    with: 'originals', kind: 'inner', on: [{left: 'id', right: 'id'}],
    select: {id: 'right.id', StageName: 'right.StageName', NextStep: 'right.NextStep',
      review: 'left.review', confirmation: 'left.confirmation'},
  }});
  files['deal-review.program.json'] = JSON.stringify(program, null, 2) + '\n';
  return Object.freeze(files);
}

// Minimal distinct connection: two independent Sources JOIN inside one Unit,
// whose ONE six-field Result is the genuine input of the later Model Unit.
// Existing README and Whole fixtures retain their original bodies/oracles.
export function twoModelJoinedWholeDealReviewFiles() {
  const files = {...twoModelWholeDealReviewFiles()};
  const program = JSON.parse(files['deal-review.program.json']) as FixtureProgram;
  const producer = program.stages[0], review = program.stages[1];
  const fields = ['id', 'name', 'StageName', 'NextStep', 'resource', 'version'];
  program.id = 'fixture.deal-review-two-source-joined-whole';
  producer.inputs.files = review.inputs.files;
  producer.steps = [{join: {with: 'files', kind: 'inner', on: [{left: 'name', right: 'name'}],
    select: {id: 'left.id', name: 'left.name', StageName: 'left.StageName', NextStep: 'left.NextStep',
      resource: 'right.resource', version: 'right.version'}}, as: 'joined'}];
  producer.results = {rows: {from: 'joined', fields}};
  review.inputs = {joined: {result: {stage: producer.id, result: 'rows'}}, contents: review.inputs.contents};
  review.from = 'joined';
  review.steps = review.steps.slice(1);
  files['deal-review.program.json'] = JSON.stringify(program, null, 2) + '\n';
  return Object.freeze(files);
}

// Additional minimal joined-input consumer. The broader keyed Content fixture
// stays separate: this task consumes StageName from Opportunity and version
// from Drive files directly from the same genuine six-field producer Result.
export function twoModelJoinedInputsDealReviewFiles() {
  const files = {...twoModelJoinedWholeDealReviewFiles()};
  const task = 'model-task:deal-review-joined-inputs.v1';
  const config = JSON.parse(files['actql.config.json']) as MockConfig;
  config.mock.answers[task] = './mock/deal-review-joined-inputs.v1.answers.yaml';
  files['actql.config.json'] = JSON.stringify(config, null, 2) + '\n';
  const registry = JSON.parse(files['model-tasks.json']) as ModelTaskRegistry;
  registry.tasks[task] = './model-tasks/deal-review-joined-inputs.v1.yaml';
  files['model-tasks.json'] = JSON.stringify(registry, null, 2) + '\n';
  files['model-tasks/deal-review-joined-inputs.v1.yaml'] = `task: ${task}
input:
  StageName: string
  NextStep: {type: string, nullable: true}
  fileVersion: string
instructions: |
  Review the current Opportunity stage and next step together with the exact
  joined Drive file version provided in this input. Return the proposed change.
output:
  changed: boolean
  stage: string
  next_step: string
`;
  files['mock/deal-review-joined-inputs.v1.answers.yaml'] =
    files['mock/deal-review.v1.answers.yaml'].replace('model-task:deal-review.v1', task);
  const program = JSON.parse(files['deal-review.program.json']) as FixtureProgram;
  program.id = 'fixture.deal-review-two-source-joined-inputs';
  const review = program.stages[1];
  delete review.inputs.contents;
  review.steps.shift();
  const infer = review.steps.find(step => step.infer !== undefined)!.infer!;
  infer.contract = task;
  infer.input = {StageName: {field: 'StageName'}, NextStep: {field: 'NextStep'},
    fileVersion: {field: 'version'}};
  files['deal-review.program.json'] = JSON.stringify(program, null, 2) + '\n';
  return Object.freeze(files);
}

// Independently authored structured Program. A Pipe does not create a Unit:
// the second Model consumes the retained first Stage Result in the SAME Run.
// The MappingRef is closed declaration DATA under the existing mapping
// request preimage; it selects no installation, authority or accepted write.
export function twoModelDealReviewProgram(files: ProjectFiles) {
  const catalog = JSON.parse(files['mock/catalog.json']) as MockCatalog;
  const view = catalog.connections.salesforce.views.find(value => value.resource === 'Opportunity')!;
  const targetSchema = {type: 'object', nullable: false, additional_properties: false, fields: view.schema};
  const request = {resource: 'Opportunity', kind: 'update', key: null, target_schema: targetSchema,
    write_fields: ['NextStep', 'StageName'], row_mapping: {
      StageName: {field: 'StageName', null_behavior: 'reject'},
      NextStep: {field: 'NextStep', null_behavior: 'reject'}}};
  const mapping = 'mapping:salesforce/Opportunity/update-' +
    createHash('sha256').update(canonicalJson(request)).digest('hex').slice(0, 16) + '.v1';
  const field = (name: string) => ({field: name});
  const property = (name: string, key: string) => ({property: {value: field(name), name: key}});
  const fields = ['id', 'StageName', 'NextStep', 'review'];
  return {version: 'actql/0.1', id: 'fixture.deal-review-dependent-models', stages: [
    {id: 'review', inputs: {
      opportunities: {connector: 'salesforce', resource: 'Opportunity'},
      files: {connector: 'drive', resource: 'files', request: {paths: null, glob: null}},
      contents: {connector: 'drive', resource: 'contents'},
    }, from: 'opportunities', steps: [
      {join: {with: 'files', kind: 'inner', on: [{left: 'name', right: 'name'}], select: {
        id: 'left.id', StageName: 'left.StageName', NextStep: 'left.NextStep',
        resource: 'right.resource', version: 'right.version'}}},
      {join: {with: 'contents', kind: 'inner', on: [{left: 'resource', right: 'resource'},
        {left: 'version', right: 'version'}], select: {
        id: 'left.id', StageName: 'left.StageName', NextStep: 'left.NextStep', notes: 'right.content'}}},
      {assert_rows: {unique_by: ['id']}, as: 'original'},
      {infer: {contract: 'model-task:deal-review.v1', key: 'id', input: {
        StageName: field('StageName'), NextStep: field('NextStep'), notes: field('notes')}}, as: 'assessment'},
      {join: {with: 'original', kind: 'inner', cardinality: 'one_to_one', on: [{left: 'id', right: 'id'}],
        select: {id: 'right.id', StageName: 'right.StageName', NextStep: 'right.NextStep',
          outcome: 'left.outcome', value: 'left.value'}}},
      {derive: {review: {object: {outcome: field('outcome'), value: field('value')}}}},
      {filter: {and: [{eq: [field('outcome'), {literal: 'ok'}]}, property('value', 'changed')]}},
      {select: fields, as: 'reviewed'},
    ], results: {rows: {from: 'reviewed', fields}}},
    {id: 'confirm', inputs: {reviewed: {result: {stage: 'review', result: 'rows'}}}, steps: [
      {assert_rows: {unique_by: ['id']}, as: 'original'},
      {infer: {contract: 'model-task:deal-review-confirm.v1', key: 'id', input: {
        changed: {property: {value: property('review', 'value'), name: 'changed'}},
        stage: {property: {value: property('review', 'value'), name: 'stage'}},
        next_step: {property: {value: property('review', 'value'), name: 'next_step'}}}}, as: 'assessment'},
      {join: {with: 'original', kind: 'inner', cardinality: 'one_to_one', on: [{left: 'id', right: 'id'}],
        select: {id: 'right.id', StageName: 'right.StageName', NextStep: 'right.NextStep', review: 'right.review',
          outcome: 'left.outcome', value: 'left.value'}}},
      {derive: {confirmation: {object: {outcome: field('outcome'), value: field('value')}}}},
      {filter: {and: [{eq: [field('outcome'), {literal: 'ok'}]}, property('value', 'confirmed')]}},
      {select: [...fields, 'confirmation'], as: 'confirmed'},
    ], results: {rows: {from: 'confirmed', fields: [...fields, 'confirmation']}}},
    {id: 'apply', inputs: {confirmed: {result: {stage: 'confirm', result: 'rows'}}},
      steps: [
        {derive: {
          next_stage: {property: {value: property('review', 'value'), name: 'stage'}},
          next_step: {property: {value: property('review', 'value'), name: 'next_step'}}}},
        {select: [...fields, 'confirmation', 'next_stage', 'next_step'], as: 'effect_input'},
        {select: [...fields, 'confirmation'], as: 'updates'},
      ], results: {
        rows: {from: 'updates', fields: [...fields, 'confirmation']},
        effect_input: {from: 'effect_input', fields: [...fields, 'confirmation', 'next_stage', 'next_step']},
      }, effects: {save: {update: {target: 'connector://salesforce/Opportunity', mapping,
        from: {result: 'effect_input'}, id: 'id', set: {
          StageName: field('next_stage'), NextStep: field('next_step')}}}}},
  ], results: {updates: {from: {stage: 'apply', result: 'rows'}}}};
}
