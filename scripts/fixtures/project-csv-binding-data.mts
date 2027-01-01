const tables = {
  orders: {
    key: 'id',
    columns: {id: 'string', customer_id: 'string', region: 'string'},
    body: 'id,customer_id,region\nO1,C1,east\nO2,C2,west\nO3,C3,east\nO4,C4,west\n',
  },
  payments: {
    key: 'id',
    columns: {id: 'string', customer_id: 'string', region: 'string', amount: 'int64'},
    body: 'id,customer_id,region,amount\nP1,C1,east,100\nP2,C1,east,200\nP3,C2,west,300\n' +
      'P4,C3,east,9007199254740993\nP5,C1,north,200\n',
  },
  customers: {
    key: 'id',
    columns: {id: 'string', name: 'string'},
    body: 'id,name\nC1,One\nC2,Two\n',
  },
  order_tags: {
    key: 'order_id',
    columns: {order_id: 'string', label: 'string'},
    body: 'order_id,label\nO2,priority\n',
  },
} as const;

type ProjectCsvTable = keyof typeof tables;

// Keep table bytes and column contracts fixed while assigning the same
// members to one or more adopted Project connections.
export function projectCsvBindingInputs(layout: Readonly<Record<string, readonly ProjectCsvTable[]>>) {
  const members = Object.entries(layout);
  const names = new Set(members.flatMap(([, names]) => names));
  const files = Object.fromEntries([...names].map(name => [`${name}.csv`, tables[name].body]));
  const connections = Object.fromEntries(members.map(([alias, names]) => [alias, {
    connector: 'local',
    root: './data',
    tables: Object.fromEntries(names.map(name => [name, {
      path: `${name}.csv`,
      columns: tables[name].columns,
      key: [tables[name].key],
    }])),
  }]));
  return {files, connectors: {version: 'actql-connectors/0.1', connections}};
}

export function generatedProjectCsvRows(count: number, payloadBytes: number) {
  const payload = 'x'.repeat(payloadBytes);
  const rows = Array.from({length: count}, (_, id) => ({id, payload}));
  const body = ['id,payload,tag', ...rows.map(row => `${row.id},${row.payload},${row.id % 3}`)].join('\n') + '\n';
  return {rows, body, payload};
}
