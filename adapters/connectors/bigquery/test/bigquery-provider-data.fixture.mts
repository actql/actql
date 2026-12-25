export const decimal38 = '99999999999999999999999999999999999999';
export const fields = Object.freeze([
 {name:'ACCOUNT_ID',type:'STRING',mode:'REQUIRED'},
 {name:'ACTIVE_USERS',type:'BIGNUMERIC',mode:'REQUIRED',precision:'38',scale:'0'},
 {name:'TREND',type:'STRING',mode:'NULLABLE'},
]);
export function metadataBody(selectedFields = fields, tableId = 'usage') {
 return Buffer.from(JSON.stringify({kind:'bigquery#table',etag:'original-metadata',type:'TABLE',
  tableReference:{projectId:'acme-project',datasetId:'product',tableId},schema:{fields:selectedFields}}));
}
export const statement = 'SELECT `ACCOUNT_ID`, `ACTIVE_USERS`, `TREND` FROM `acme-project`.`product`.`usage`';
export function jobBody(jobId: string,{state='DONE',foreign=false,failed=false,query=statement}={}) {
 return Buffer.from(JSON.stringify({kind:'bigquery#job',
  jobReference:{projectId:'acme-project',jobId:foreign?'foreign':jobId,location:'EU'},
  configuration:{query:{query,maximumBytesBilled:'1000000',useLegacySql:false}},
  status:{state,...(failed?{errorResult:{reason:'invalidQuery'}}:{})}}));
}
type ResultBodyOptions = {
  rows?: readonly (readonly (string | null)[])[];
  token?: string;
  total?: string;
  selectedFields?: typeof fields;
};
export function resultBody(jobId: string,{rows=[['a1',decimal38,'down'],['a2','0',null]],token,total='2',selectedFields=fields}: ResultBodyOptions={}) {
 return Buffer.from(JSON.stringify({kind:'bigquery#getQueryResultsResponse',
  jobReference:{projectId:'acme-project',jobId,location:'EU'},jobComplete:true,
  schema:{fields:selectedFields},totalRows:total,rows:rows.map(row=>({f:row.map(v=>({v}))})),
  ...(token===undefined?{}:{pageToken:token})}));
}

export const jobColumns = [
  {name: 'ACCOUNT_ID', contract: {type: 'string', nullable: false}},
  {name: 'ACTIVE_USERS', contract: {type: 'int64', nullable: false}},
  {name: 'TREND', contract: {type: 'string', nullable: true}},
] as const;
