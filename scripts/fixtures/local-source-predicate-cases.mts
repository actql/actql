export const predicateUsage = [
  {account_id: '001Acme', active_users: '4', trend: 'down'},
  {account_id: '001Globex', active_users: '12', trend: 'flat'},
] as const;
export const predicateAccounts = [
  {id: '001Acme', name: 'Acme Corp'},
  {id: '001Globex', name: 'Globex Inc'},
] as const;

export function localSourcePredicateCases(usage: string, accounts: string) {
  const usageColumns = 'SELECT account_id, active_users, trend FROM ' + usage;
  const ordered = ' ORDER BY account_id';
  return [
    {name: 'whole', sql: usageColumns + ordered, rows: predicateUsage},
    {name: 'text', sql: usageColumns + " WHERE trend = 'down'", rows: [predicateUsage[0]]},
    {name: 'integer', sql: usageColumns + ' WHERE active_users > 4', rows: [predicateUsage[1]]},
    {name: 'present', sql: usageColumns + ' WHERE active_users IS NOT NULL' + ordered, rows: predicateUsage},
    {name: 'true', sql: usageColumns + ' WHERE 1=1' + ordered, rows: predicateUsage},
    {name: 'empty', sql: usageColumns + ' WHERE active_users < 0', rows: []},
    {name: 'ordered-limit', sql: usageColumns + ' WHERE active_users > 0 ORDER BY active_users DESC LIMIT 1',
      rows: [predicateUsage[1]]},
    {name: 'group', sql: 'SELECT trend, COUNT(*) AS n FROM ' + usage +
      ' WHERE active_users > 0 GROUP BY trend ORDER BY trend', rows: [{trend: 'down', n: 1}, {trend: 'flat', n: 1}]},
    {name: 'join', sql: 'SELECT u.account_id, u.active_users, a.name FROM ' + usage +
      ' u JOIN ' + accounts + ' a ON u.account_id = a.id WHERE u.active_users > 4 ORDER BY u.account_id',
      rows: [{account_id: '001Globex', active_users: '12', name: 'Globex Inc'}]},
  ] as const;
}
