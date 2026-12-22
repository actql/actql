export type ProgramOptions = {onItemFailure?: string; orderUpdates?: boolean};

export const typedSalesforceUpdateFields = ['Amount__c', 'Due_At__c', 'Name'];

export const temporalSalesforceUpdateFields = ['Due_At__c', 'Due_Date__c'];

export function temporalSalesforceUpdateProgram(target: string, mapping: string,
    rows: readonly {id: string; due: string; at: string}[]) {
  const schema = {id: {type: 'string', nullable: false}, due: {type: 'date', nullable: false},
    at: {type: 'timestamp', nullable: false}};
  return {version: 'actql/0.1', id: 'client-values', stages: [{id: 'source', inputs: {},
    steps: [{values: {schema, rows}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: Object.keys(schema)}},
    effects: {save: {update: {target, mapping, from: {result: 'rows'}, id: 'id',
      set: {Due_Date__c: {field: 'due'}, Due_At__c: {field: 'at'}}}}},
  }], results: {answer: {from: {stage: 'source', result: 'rows'}}}};
}

export function multiSelectSalesforceUpdateProgram(target: string, mapping: string,
    rows: readonly {id: string; choices: readonly string[] | null}[]) {
  const schema = {id: {type: 'string', nullable: false}, choices: {type: 'array', nullable: true,
    items: {type: 'string', nullable: false}}};
  return {version: 'actql/0.1', id: 'client-values', stages: [{id: 'source', inputs: {},
    steps: [{values: {schema, rows}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: Object.keys(schema)}},
    effects: {save: {update: {target, mapping, from: {result: 'rows'}, id: 'id', set: {Choices__c: {field: 'choices'}}}}},
  }], results: {answer: {from: {stage: 'source', result: 'rows'}}}};
}

export function typedSalesforceUpdateProgram(mapping: string,
    rows: readonly {id: string; amount: string | null; at: string | null; name: string | null}[], nameNullable = false) {
  const schema = {
    id: {type: 'string', nullable: false},
    amount: {type: 'decimal', precision: 15, scale: 2, nullable: true},
    at: {type: 'timestamp', nullable: true},
    name: {type: 'string', nullable: nameNullable},
  };
  return JSON.stringify({version: 'actql/0.1', id: 'client-values',
    stages: [{id: 'source', inputs: {},
      steps: [{values: {schema, rows}, as: 'selected'}],
      results: {rows: {from: 'selected', fields: Object.keys(schema)}},
      effects: {save: {update: {target: 'connector://crm-main/Test_Record__c',
        mapping, from: {result: 'rows'}, id: 'id',
        set: {Amount__c: {field: 'amount'}, Due_At__c: {field: 'at'}, Name: {field: 'name'}}}}}}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}});
}

// --- Independent expectations -------------------------------------------

// The org's stored records. The Program keeps every record whose Name is not
// 'record-2' and derives `next_name` = External_Key__c + '-processed'.
export const storedRecords = Object.freeze([
  {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1'},
  {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2'},
  {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3'},
]);
// Four records for halt and continue: three are targets.
export const fourRecords = Object.freeze([...storedRecords,
  {Id: 'a00000000000004', Name: 'record-4', External_Key__c: 'key-4'}]);
// The Named Result `updates`, in Id order.
export const expectedUpdates = Object.freeze([
  {Id: 'a00000000000001', next_name: 'key-1-processed'},
  {Id: 'a00000000000003', next_name: 'key-3-processed'},
]);
// The provider bodies, by target Id.
export const expectedBodies = Object.freeze({
  a00000000000001: '{"Name":"key-1-processed"}',
  a00000000000003: '{"Name":"key-3-processed"}',
  a00000000000004: '{"Name":"key-4-processed"}',
});
// The org after the success path: the two targets renamed, the filtered-out
// record untouched.
export const expectedOrgAfterSuccess = Object.freeze([
  {Id: 'a00000000000001', Name: 'key-1-processed', External_Key__c: 'key-1'},
  {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2'},
  {Id: 'a00000000000003', Name: 'key-3-processed', External_Key__c: 'key-3'},
]);

// --- The Program ----------------------------------------------------------

// Acquire the records view (scan, filter, select), derive the new name
// locally, and update the same records by Id. `onItemFailure` 'continue'
// makes the rows independent; the default halts at the first failed row.
export function readComputeEffectProgram(mappingRef: string,
    {onItemFailure, orderUpdates}: ProgramOptions = {}) {
  const update = {target: 'connector://crm-main/Test_Record__c',
    mapping: mappingRef, from: {result: 'updates'}, id: 'Id',
    set: {Name: {field: 'next_name'}},
    ...(onItemFailure === undefined ? {}
      : {on_item_failure: onItemFailure})};
  return JSON.stringify({version: 'actql/0.1', id: 'salesforce-rce',
    stages: [
      {id: 'acquire',
        inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
        steps: [{filter: "Name <> 'record-2'", as: 'filtered'},
          {select: ['Id', 'External_Key__c'], as: 'captured'}],
        results: {r: {from: 'captured', fields: ['Id', 'External_Key__c']}}},
      {id: 'compute',
        inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
        steps: [
          {derive: {next_name: "concat(External_Key__c, '-processed')"},
            as: 'derived'},
          {select: ['Id', 'next_name'], as: 'out'}],
        results: {
          updates: {from: 'out', fields: ['Id', 'next_name']},
          ...(orderUpdates === true ? {ordered_updates: {from: 'out', fields: ['Id', 'next_name'],
            order_by: [{Id: 'desc'}]}} : {}),
        },
        effects: {save: {update}}},
    ],
    results: {updates: {from: {stage: 'compute',
      result: orderUpdates === true ? 'ordered_updates' : 'updates'}}}});
}
