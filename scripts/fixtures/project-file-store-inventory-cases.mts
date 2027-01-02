// Authored ordinary Project File STORE cases for the matching installed
// supplier. No Core, private Host, fake Reference, grant or effect receipt is
// constructed here. The ordinary owner must approve, execute and publish each
// case, close once, and cold-attach the SAME Saved Run without resubmitting.
const connection='destination';
const store={target_ref:`connector://${connection}/files`,
  mapping_ref:`mapping:${connection}.local.files.store.v1`};

const projectFileStoreListingSql='SELECT f.path AS path, f.size_bytes AS size_bytes, c.content AS content '+
  'FROM LIST_FILES(source) AS f '+
  'JOIN source.contents AS c ON f.resource = c.resource AND f.version = c.version '+
  '|> RESULT answer '+
  '|> EFFECT STORE destination.files SET (path = path, content = content)';

export function projectFileStoreKeyedSource() {
  const original = Object.freeze({path:'keyed-input.jsonl',body:'{"id":41,"token":"original Content"}\n'});
  return Object.freeze({name:'project-file-store-keyed-source-no-import',format:'sql' as const,
    source:projectFileStoreListingSql,inputs:Object.freeze([original]),expectedWrites:1,
    expectedDefinitions:1,resultName:'answer',
    expectedProjection:Object.freeze([Object.freeze({path:original.path,size_bytes:Buffer.byteLength(original.body)})]),
    expectedFiles:Object.freeze([original])});
}

export function projectFileStoreLookupBeforeSourceReview(earlierReview = false) {
  const original = projectFileStoreKeyedSource();
  const name = 'project-file-store-lookup-before-source-review';
  const answer = {from: 'selected', fields: ['path', 'size_bytes', 'content']};
  const program = {version: 'actql/0.1', id: name, stages: [
    ...(earlierReview ? [{
      id: 'earlier_review', inputs: {earlier: {connector: 'records', resource: 'earlier', view: 'records'}},
      steps: [{from: 'earlier', select: ['key'], as: 'allowed'}],
      results: {keys: {from: 'allowed', fields: ['key']}},
    }] : []),
    {id: 'listing', inputs: {files: {connector: 'source', resource: 'files', view: 'records',
      request: {glob: null, paths: original.inputs.map(file => file.path)}}},
    steps: [{from: 'files', select: ['path', 'size_bytes', 'resource', 'version'], as: 'listed'}],
    results: {rows: {from: 'listed', fields: ['path', 'size_bytes', 'resource', 'version']}}},
    {id: 'lookup', inputs: {listed: {result: {stage: 'listing', result: 'rows'}},
      contents: {connector: 'source', resource: 'contents', view: 'records'}},
    steps: [{from: 'listed', join: {with: 'contents', kind: 'inner',
      on: [{left: 'resource', right: 'resource'}, {left: 'version', right: 'version'}],
      select: {path: 'left.path', size_bytes: 'left.size_bytes', content: 'right.content'}}, as: 'selected'}],
    results: {rows: answer}},
    {id: 'save', inputs: {lookup_rows: {result: {stage: 'lookup', result: 'rows'}},
      ...(earlierReview ? {allowed: {result: {stage: 'earlier_review', result: 'keys'}}} : {}),
      later: {connector: 'records', resource: 'later', view: 'records'}},
    steps: [...(earlierReview ? [{from: 'lookup_rows', join: {with: 'allowed', kind: 'inner',
      on: [{left: 'path', right: 'key'}], select: {path: 'left.path', size_bytes: 'left.size_bytes',
        content: 'left.content'}, cardinality: 'one_to_one', max_output_rows: 1}, as: 'gated'}] : []),
      {from: earlierReview ? 'gated' : 'lookup_rows', join: {with: 'later', kind: 'inner',
      on: [{left: 'path', right: 'key'}], select: {path: 'left.path', size_bytes: 'left.size_bytes',
        content: 'left.content'}, cardinality: 'one_to_one', max_output_rows: 1}, as: 'selected'}],
    results: {answer}, effects: {save00: {command: {from: {result: 'answer'},
      target: {published_store: {...store}}, contract: `command:${connection}.local.files.store.v1`,
      input: {path: {field: 'path'}, content: {field: 'content'}}}}}},
  ], results: {answer: {from: {stage: 'save', result: 'answer'}}}};
  return {...original, name, format: 'json' as const, source: JSON.stringify(program)};
}

export function projectFileStoreRows101(split = false) {
  return projectFileStoreRows(101, split, split
    ? 'project-file-store-101rows-split' : 'project-file-store-101rows-one-definition');
}

export function projectFileStoreListedRows(count: 82 | 101 | 256) {
  return projectFileStoreRows(count, false, `project-file-store-${count}rows-one-listing`);
}

export function projectFileStoreReviewBoundary(count: 135 | 136) {
  return projectFileStoreRows(count, true, `project-file-store-review-${count}`);
}

function projectFileStoreRows(count: 82 | 101 | 135 | 136 | 256, split: boolean, name: string) {
  const expected=Array.from({length:count},(_,index)=>({
    path:`${split ? (index % 2 === 0 ? 'left-' : 'right-') : ''}input-${String(index).padStart(3,'0')}.jsonl`,
    body:JSON.stringify({id:index,token:`payload-${(index*37)%count}`})+'\n'}));
  // Creation order deliberately differs from key order. Every key also owns
  // distinct literal bytes, so zipping independently ordered inventories fails.
  // Use a rotation when 57 is not coprime with the inventory size.
  const inputs=Array.from({length:count},(_,index)=>
    expected[(count % 3 === 0 || count % 19 === 0 ? index + 1 : index * 57) % count]);
  const listing = (prefix: string) =>
    `FROM LIST_FILES(source, glob => '${prefix}-*') |> SELECT path, size_bytes, resource, version`;
  const source = split
    ? `WITH left_files AS (${listing('left')}), right_files AS (${listing('right')}), ` +
      'input_files AS (FROM left_files |> UNION ALL (FROM right_files)) ' +
      projectFileStoreListingSql.replace('FROM LIST_FILES(source) AS f', 'FROM input_files AS f')
    : projectFileStoreListingSql;
  return Object.freeze({name,format:'sql' as const,
    source,
    inputs:Object.freeze(inputs.map(file=>Object.freeze(file))),
    expectedWrites:count,expectedDefinitions:1,resultName:'answer',
    expectedProjection:Object.freeze(expected.map(({path,body})=>({path,size_bytes:Buffer.byteLength(body)}))
      .sort((left,right)=>left.path.localeCompare(right.path)).map(Object.freeze)),
    expectedFiles:Object.freeze(expected.map(file=>Object.freeze(file)))});
}

function projectFileStoreMembers(count: 1 | 2 | 17, input: 'rows' | 'empty' | 'prior-empty' | 'prior-one' | 'prior-ordered' = 'rows') {
  const empty = input === 'empty' || input === 'prior-empty';
  const ordered = input === 'prior-ordered';
  const prior = input === 'prior-empty' || input === 'prior-one' || ordered;
  const rows = empty ? [] : ordered ? [{id: 2}, {id: 1}] : [{id: 1}];
  const body = empty ? '' : ordered ? '{"id":1}\n{"id":2}\n' : '{"id":1}\n';
  const files=Array.from({length:count},(_,index)=>({path:`member-${String(index).padStart(2,'0')}.jsonl`,body}));
  const effects=Object.fromEntries(files.map((_,index)=>[
    `save${String(index).padStart(2,'0')}`,{command:{from:{result:'content'},
      target:{published_store:{...store}},contract:`command:${connection}.local.files.store.v1`,
      input:{path:{literal:files[(index*5)%count].path},content:{field:'content'}}}}]));
  const seed = {values:{schema:{id:{type:'number',nullable:false}},rows},as:'seed'};
  const serialize = {serialize:{format:'jsonl',fields:['id'],name:'one.jsonl',preserve_order:true,
    bounds:{max_rows:ordered ? 2 : 1,max_bytes:32}},as:'attachment'};
  const source = {id:'source',inputs:{},steps:[seed,serialize],
    results:{content:{from:'attachment',fields:['name','content','media_type','size_bytes','row_count']}},effects};
  const program={version:'actql/0.1',id:prior ? `project-file-store-${input}-result`
    : `project-file-store-${count}definitions-${empty ? 'empty-content' : 'one-row'}`,
    stages:prior ? [
      {id:'seed',inputs:{},
        steps:ordered ? [seed, {assert_rows:{unique_by:['id']}, as:'ordered_seed'}] : [seed],
        results:{rows:ordered
          ? {from:'ordered_seed',fields:['id'],order_by:[{field:'id',dir:'asc',nulls:'last'}]}
          : {from:'seed',fields:['id']}}},
      {...source,inputs:{prior:{result:{stage:'seed',result:'rows'}}},steps:[{...serialize,from:'prior'}]},
    ] : [source],
    results:{answer:{from:{stage:'source',result:'content'}}}};
  return Object.freeze({name:program.id,format:'json' as const,source:JSON.stringify(program),
    inputs:Object.freeze([]),expectedWrites:count,expectedDefinitions:count,resultName:'answer',
    expectedProjection:Object.freeze([Object.freeze({name:'one.jsonl',size_bytes:Buffer.byteLength(body),row_count:rows.length})]),
    expectedFiles:Object.freeze(files.map(file=>Object.freeze(file)))});
}

export function projectFileStoreMember1() {
  return projectFileStoreMembers(1);
}

export function projectFileStoreEmptyContent() {
  return projectFileStoreMembers(1, 'empty');
}

export function projectFileStorePriorResult(rows: 0 | 1 | 'ordered') {
  return Object.freeze({...projectFileStoreMembers(1,
    rows === 'ordered' ? 'prior-ordered' : rows === 0 ? 'prior-empty' : 'prior-one'),
    expectedPhysicalStop: 'confirmed' as const});
}

export function projectFileStoreMembers2() {
  return projectFileStoreMembers(2);
}

export function projectFileStoreMembers17() {
  return projectFileStoreMembers(17);
}

function projectFileStoreSerializedValuesCsv() {
  const name = 'project-file-store-serialized-values-csv';
  const file = Object.freeze({path: 'probe.csv', body: 'id,note\n42,"alpha"\n'});
  const program = {version: 'actql/0.1', id: name, stages: [{
    id: 'source', inputs: {}, steps: [
      {values: {schema: {id: {type: 'number', nullable: false}, note: {type: 'string', nullable: false}},
        rows: [{id: 42, note: 'alpha'}]}, as: 'seed'},
      {serialize: {format: 'csv', fields: ['id', 'note'], name: file.path, preserve_order: true,
        bounds: {max_rows: 2, max_bytes: 512}, header: true, null_marker: ''}, as: 'attachment'},
    ],
    results: {content: {from: 'attachment', fields: ['name', 'content', 'media_type', 'size_bytes', 'row_count']}},
    effects: {save00: {command: {from: {result: 'content'}, target: {published_store: {...store}},
      contract: `command:${connection}.local.files.store.v1`, input: {path: {field: 'name'}, content: {field: 'content'}}}}},
  }], results: {answer: {from: {stage: 'source', result: 'content'}}}};
  return Object.freeze({name, format: 'json' as const, source: JSON.stringify(program), inputs: Object.freeze([]),
    expectedWrites: 1, expectedDefinitions: 1, resultName: 'answer',
    expectedProjection: Object.freeze([Object.freeze({name: file.path, size_bytes: Buffer.byteLength(file.body), row_count: 1})]),
    expectedFiles: Object.freeze([file])});
}

function projectFileStoreSerializedListing() {
  const original = Object.freeze({path:'entry.txt', body:'not the serialized body'});
  const body = JSON.stringify({path:original.path}) + '\n';
  return Object.freeze({name:'project-file-store-serialized-listing',format:'sql' as const,
    source:"SELECT path FROM LIST_FILES(source) " +
      "|> SERIALIZE FORMAT JSONL ORDER BY path OPTIONS (name = 'one.jsonl', max_rows = 1, max_bytes = 512) " +
      "|> RESULT answer |> EFFECT STORE destination.files SET (path = name, content = content)",
    inputs:Object.freeze([original]), capturedContents:Object.freeze([]),
    expectedWrites:1,expectedDefinitions:1,resultName:'answer',
    expectedProjection:Object.freeze([Object.freeze({name:'one.jsonl',size_bytes:Buffer.byteLength(body),row_count:1})]),
    expectedFiles:Object.freeze([Object.freeze({path:'one.jsonl',body})])});
}

export function projectFileStoreWideEnvironmentCases() {
  const values = projectFileStoreSerializedValuesCsv();
  const original = Object.freeze({path: 'events.csv', body: 'id,note\n42,alpha\n'});
  return [
    {...values, name: 'project-file-store-wide-values', wideEnvironment: true},
    {...values, name: 'project-file-store-wide-csv', wideEnvironment: true,
      format: 'sql' as const, inputs: [original], capturedContents: Object.freeze([]),
      derivedContents: values.expectedFiles,
      source: "SELECT id, note FROM source.events " +
        "|> SERIALIZE FORMAT CSV ORDER BY id OPTIONS (name = 'probe.csv', max_rows = 2, " +
        "max_bytes = 512, header = TRUE, null_marker = '') " +
        "|> RESULT answer |> EFFECT STORE destination.files SET (path = name, content = content)"},
  ];
}

export function projectCsvStoreInitialRefusal(boundary: 'rows' | 'bytes') {
  const [rowLimit, byteLimit] = boundary === 'rows' ? [1, 512] : [2, 1];
  return {...projectFileStoreSerializedValuesCsv(), name: 'project-csv-store-initial-' + boundary,
    wideEnvironment: true, format: 'sql' as const,
    inputs: [{path: 'events.csv', body: 'id,note\n42,alpha\n43,beta\n'}],
    source: "SELECT id, note FROM source.events " +
      "|> SERIALIZE FORMAT CSV ORDER BY id OPTIONS (name = 'probe.csv', max_rows = " + rowLimit +
      ", max_bytes = " + byteLimit + ", header = TRUE, null_marker = '') " +
      "|> RESULT answer |> EFFECT STORE destination.files SET (path = name, content = content)"};
}

export function projectFileStoreLargeCsv(body: string) {
  const name = 'project-file-store-large-csv-source-progress';
  const inputs = [{path: 'orders.csv', body}];
  const declaredSource = {connection: 'local', tables: {orders: {
    format: 'csv', path: 'orders.csv', key: ['id'],
    columns: {id: 'int64', payload: 'string', tag: 'int64'},
  }}};
  // The Store writes the original grouped counts and tags. The shared Pure
  // cases also verify the payload column, which would exceed the installed
  // artifact limit if included in this Store's output.
  const jsonl = ['0', '1', '2'].map(tag => JSON.stringify({tag, n: 2000})).join('\n') + '\n';
  const expectedFiles = [{path: 'large-csv.jsonl', body: jsonl}];
  const source = 'SELECT tag, COUNT(*) AS n FROM local.orders GROUP BY tag, payload ' +
    "|> SERIALIZE FORMAT JSONL ORDER BY tag OPTIONS (name = 'large-csv.jsonl', max_rows = 3, max_bytes = 4096) " +
    '|> RESULT answer |> EFFECT STORE destination.files SET (path = name, content = content)';
  return {name, format: 'sql' as const, source, declaredSource, inputs, capturedContents: [],
    derivedContents: expectedFiles, expectedFiles, expectedWrites: 1, expectedDefinitions: 1,
    resultName: 'answer', expectedTerminalStop: 'confirmed' as const, bodylessSourceCount: 1,
    expectedProjection: [{name: 'large-csv.jsonl', size_bytes: Buffer.byteLength(jsonl), row_count: 3}]};
}

export function projectFileStoreThreeCsvCases() {
  const inputs = [
    {path: 'events.csv', body: 'id,name\n1,row-01\n2,row-02\n3,row-03\n'},
    {path: 'labels.csv', body: 'id,name\n1,label-01\n2,label-02\n3,label-03\n'},
    {path: 'third.csv', body: 'id,name\n1,third-01\n2,third-02\n3,third-03\n'},
  ];
  const resources = ['events', 'labels', 'third'] as const;
  const declaredSource = {connection: 'local', tables: Object.fromEntries(resources.map(resource =>
    [resource, {format: 'csv', path: resource + '.csv', key: ['id'], columns: {id: 'int64', name: 'string'}}]))};
  // The exact int64 logical codec uses decimal text in JSONL.
  const body = '{"id":"1","a":"row-01","b":"label-01","c":"third-01"}\n' +
    '{"id":"2","a":"row-02","b":"label-02","c":"third-02"}\n' +
    '{"id":"3","a":"row-03","b":"label-03","c":"third-03"}\n';
  const expectedFiles = [{path: 'f102.jsonl', body}];
  return (['direct', 'select'] as const).map(variant => {
    const name = 'f102-serialize-' + variant;
    const intermediateSelect = variant === 'select';
    const program = {id: name, version: 'actql/0.1', stages: [{
      id: 'main',
      inputs: Object.fromEntries(resources.map(resource => [resource, {connector: 'local', resource, view: 'records'}])),
      steps: [
        ...(intermediateSelect ? [{from: 'third', as: 'third_selected', select: ['id', 'name']}] : []),
        {from: 'events', as: 'pairs', join: {kind: 'inner', with: 'labels',
          on: [{left: 'id', right: 'id'}], select: {id: 'left.id', a: 'left.name', b: 'right.name'}}},
        {from: 'pairs', as: 'all_three', join: {kind: 'inner', with: intermediateSelect ? 'third_selected' : 'third',
          on: [{left: 'id', right: 'id'}], select: {id: 'left.id', a: 'left.a', b: 'left.b', c: 'right.name'}}},
        {as: 'attachment', from: 'all_three', serialize: {format: 'jsonl', fields: ['id', 'a', 'b', 'c'],
          name: 'f102.jsonl', order_by: [{field: 'id', dir: 'asc', nulls: 'last'}],
          bounds: {max_rows: 3, max_bytes: 4096}}},
      ],
      results: {answer: {from: 'attachment', fields: ['name', 'content', 'media_type', 'size_bytes', 'row_count']}},
      effects: {save00: {command: {contract: 'command:destination.local.files.store.v1',
        from: {result: 'answer'}, input: {content: {field: 'content'}, path: {field: 'name'}},
        target: {published_store: {mapping_ref: store.mapping_ref, target_ref: store.target_ref}}}}},
    }], results: {answer: {from: {stage: 'main', result: 'answer'}}}};
    return {name, format: 'json' as const, source: JSON.stringify(program), declaredSource,
      inputs, capturedContents: [], derivedContents: expectedFiles, expectedFiles, expectedWrites: 1,
      expectedDefinitions: 1, resultName: 'answer', expectedTerminalStop: 'confirmed' as const,
      expectedProjection: [{name: 'f102.jsonl', size_bytes: Buffer.byteLength(body), row_count: 3}]};
  });
}

export function projectFileStoreSharedResultCases() {
  const inputs = [{path: 'events.csv', body: 'id,name\n1,row-01\n2,row-02\n3,row-03\n'}];
  const declaredSource = {connection: 'local', tables: {
    events: {format: 'csv', path: 'events.csv', key: ['id'], columns: {id: 'int64', name: 'string'}},
  }};
  const body = '{"id":"1","a":"row-01","b":"row-01"}\n' +
    '{"id":"2","a":"row-02","b":"row-02"}\n' +
    '{"id":"3","a":"row-03","b":"row-03"}\n';
  const expectedFiles = [{path: 'shared.jsonl', body}];
  const result = {from: 'selected', fields: ['id', 'name']};
  return (['aliases', 'distinct-ports'] as const).map(variant => {
    const name = 'shared-result-serialize-' + variant;
    const program = {id: name, version: 'actql/0.1', stages: [{
      id: 'capture', inputs: {events: {connector: 'local', resource: 'events', view: 'records'}},
      steps: [{from: 'events', select: ['id', 'name'], as: 'selected'}],
      results: {rows: result, ...(variant === 'distinct-ports' ? {other_rows: result} : {})},
    }, {
      id: 'joined', inputs: {
        left: {result: {stage: 'capture', result: 'rows'}},
        right: {result: {stage: 'capture', result: variant === 'aliases' ? 'rows' : 'other_rows'}},
      },
      steps: [
        {from: 'left', as: 'paired', join: {kind: 'inner', with: 'right', max_output_rows: 3,
          on: [{left: 'id', right: 'id'}], select: {id: 'left.id', a: 'left.name', b: 'right.name'}}},
        {from: 'paired', as: 'attachment', serialize: {format: 'jsonl', fields: ['id', 'a', 'b'],
          name: 'shared.jsonl', order_by: [{field: 'id', dir: 'asc', nulls: 'last'}],
          bounds: {max_rows: 3, max_bytes: 4096}}},
      ],
      results: {answer: {from: 'attachment', fields: ['name', 'content', 'media_type', 'size_bytes', 'row_count']}},
      effects: {save00: {command: {contract: 'command:destination.local.files.store.v1',
        from: {result: 'answer'}, input: {content: {field: 'content'}, path: {field: 'name'}},
        target: {published_store: {mapping_ref: store.mapping_ref, target_ref: store.target_ref}}}}},
    }], results: {answer: {from: {stage: 'joined', result: 'answer'}}}};
    return {name, format: 'json' as const, source: JSON.stringify(program), declaredSource,
      inputs, capturedContents: [], derivedContents: expectedFiles, expectedFiles, expectedWrites: 1,
      expectedDefinitions: 1, resultName: 'answer', expectedTerminalStop: 'confirmed' as const,
      expectedProjection: [{name: 'shared.jsonl', size_bytes: Buffer.byteLength(body), row_count: 3}]};
  });
}

export function projectFileStoreOrdinaryCases() {
  const one = projectFileStoreMember1();
  return [one, projectFileStoreMembers2(), projectFileStoreMembers17(),
    projectFileStoreEmptyContent(), projectFileStoreKeyedSource(), projectFileStoreSerializedListing(),
    projectFileStoreSerializedValuesCsv(),
    {...one, name: one.name + '-conflict', conflict: true},
    {...one, name: one.name + '-without-write', refusedDestination: 'write-denied' as const},
    {...one, name: one.name + '-without-destination', refusedDestination: 'absent' as const}];
}

export const projectFileStoreInventoryAcceptance=Object.freeze({
  // Keep the existing Project Local connector declarations and original
  // operator Account. `source` and `destination` are actual distinct roots;
  // destination.files is one installed Local STORE owner across the cases.
  installation:'ordinary Project Local files/contents and required STORE approval',
  budgetBytes:512*1024**2,
  // Functional acquisition/Compute headroom, shared by every installed platform.
  // This does not select an execution budget or a latency acceptance criterion.
  captureTimeoutMs:90_000,
  capture:['one fresh Run per case','actual public checkpoint and sealed review; no writes',
    'FIRST close returns before original Program and Source suppliers are removed'],
  approve:['different process; cold attach SAME original Run and Checkpoint',
    'original Program and Source suppliers absent before signed approval',
    'zero Source or Model starts; exact original Effect commit count',
    'all expected files equal independent literal bytes','all row receipts typed success; exact expected commit count',
    'full named Result retained before FIRST close','FIRST close returns and original scoped descriptors drain'],
  saved:['separate process; same installed package cohort, Account and original Run ref',
    'original input files absent','full Saved Result equal capture','all destination bytes and physical generations unchanged',
    'zero new commits, Source/Model reexecution or submissions','FIRST close returns and scoped descriptors drain'],
  refusal:['insufficient original budget before construction','foreign original/Run/Task/generation',
    'changed current before write','explicit tighter row/member policy','failed cleanup retains original child until real ACK'],
});
