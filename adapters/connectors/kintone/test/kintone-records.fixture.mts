export const originalForm = {revision: '7', properties: {
  Subject: {code: 'Subject', type: 'SINGLE_LINE_TEXT'},
  Tags: {code: 'Tags', type: 'MULTI_SELECT', options: {
    red: {label: 'red', index: '0'}, 東京: {label: '東京', index: '1'}}},
  RecordNumber: {code: 'RecordNumber', type: 'RECORD_NUMBER'},
}};
export const record = (id: string, label = 'APP-7') => ({$id: {type: '__ID__', value: id},
  $revision: {type: '__REVISION__', value: '9'},
  Subject: {type: 'SINGLE_LINE_TEXT', value: '東京\r\nnext'},
  Tags: {type: 'MULTI_SELECT', value: ['red', '東京', 'red']},
  RecordNumber: {type: 'RECORD_NUMBER', value: label}});
