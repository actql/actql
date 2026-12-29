import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync,statSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
const sha=value=>'sha256:'+createHash('sha256').update(value).digest('hex');
const [trial, size] = process.argv.slice(2);
for (const count of [Number(size)]) {
  for (const entry of ['sdk']) {
    const root=join(trial,entry+'-'+count,entry,'project-file-store-'+count+'rows-one-listing','installation');
    const db=new DatabaseSync(join(root,'state/client.sqlite3'),{readOnly:true});
    const records=(name)=>db.prepare('select body from actql_records where namespace=?')
      .all(name).map(row=>JSON.parse(Buffer.from(row.body).toString('utf8')));
    try {
      const [record]=records('client_runs');
      const definition=JSON.parse(record.run_definition);
      const checkpoint=JSON.parse(record.checkpoint);
      const rows=new Map(records('client_effect_row_receipt').map(row=>[row.row_preview_cid,row]));
      const receipts=records('client_effect_response_meta');
      let original=0, generation=0, receipt=0;
      for (const file of receipts) {
        const {relative_path:path}=file;
        assert(/^input-\d{3}\.jsonl$/.test(path));
        const destination=join(root,'destination',path);
        const bytes=readFileSync(destination);
        assert(bytes.equals(readFileSync(join(root,'input.withheld',path))));
        assert.equal(sha(bytes),file.content_cid);
        assert.equal(String(bytes.length),String(file.content_byte_count));
        assert.equal(file.run_definition_cid,definition.run_definition_cid);
        assert.equal(file.resolution_cid,checkpoint.resolution_cid);
        original++;
        const stat=statSync(destination,{bigint:true});
        const written=file.replacement_generation;
        assert.equal(String(written.size),String(stat.size));
        assert.equal(String(written.inode),String(stat.ino));
        assert.equal(String(written.device),String(stat.dev));
        generation++;
        const row=rows.get(file.row_preview_cid);
        if (!row) continue;
        assert.equal(row.local_operation_receipt_cid,file.receipt_cid);
        assert.equal(row.dispatch_entry_cid,file.dispatch_entry_cid);
        assert.equal(row.typed_outcome.state,'applied');
        receipt++;
      }
      assert.equal(receipt,rows.size);
      assert.equal(generation, receipt);
      console.log(JSON.stringify({entry,count,original,generation,receipt,physicalAcknowledgmentsWithoutReceipt:generation-receipt}));
    } finally { db.close(); }
  }
}
