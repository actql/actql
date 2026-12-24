import {connect, openLocalHost, publishSource} from '@actql/local-node';
import {open} from '@actql/node';

const directory = '/host';
void connect({mode: 'local', owner: 'local', installation: {directory}});
void open({stateDir: directory});
// A text reference identifies the Source already adopted by this Host.
void openLocalHost({mode: 'local', installation: {sourceProfilePath: 'source-installation.json'}});
void publishSource({directory, sourceProfilePath: '/profiles/source.json'});
