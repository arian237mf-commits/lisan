"""LISAN offline planning and evidence checks. No network or external dependency."""
from pathlib import Path
from datetime import datetime, timezone
from contextlib import contextmanager
import argparse, hashlib, json, os, sqlite3, sys, tempfile, re

ROOT = Path(__file__).resolve().parents[1]
STATE = ROOT / "work/state.json"
PLATFORMS = "windows macos linux android ios web".split()
JOURNEYS = ("build fresh_install upgrade offline_resume rtl_access playback mic_denied "
            "record transfer sync_optional erase rollback").split()
PROOF_FIELDS = "revision environment input expected command initial observed rollback artifact".split()


def require(test, msg):
    if not test:
        raise ValueError(msg)


def text(value):
    return isinstance(value, str) and bool(value.strip())


def read(path):
    return (ROOT / path).read_text(encoding="utf-8-sig")


def unique(pairs):
    out = {}
    for k, v in pairs:
        require(k not in out, "duplicate JSON key: " + k)
        out[k] = v
    return out


def load(path):
    return json.loads(read(path), object_pairs_hook=unique)


def parse(name, count):
    for i, raw in enumerate(read(name).splitlines(), 1):
        row = [x.strip() for x in raw.split('|')]
        require(len(row) == count and all(row), f"bad row {i} in {name}")
        yield row


def document(key):
    path = 'docs/' + key + '.md'
    require(re.fullmatch('[a-z]+', key) and text(read(path)), path)
    return path


def catalog():
    for f in ('AGENTS.md', 'START.md', 'docs/agent.md', 'docs/audit.md', 'work/decisions.md'):
        require(text(read(f)), f)
    data = load('spec/baseline.json')
    baseline = data['cards']
    require(data['revision'] == 2 and len(baseline) == 39, "wrong v2 baseline")
    tasks, ids = {}, set()
    for k, need, docs, version, title, test in parse("work/tasks.txt", 6):
        deps = [] if need == '-' else need.split()
        require(k in baseline and k not in tasks and set(deps) <= tasks.keys(), 'card/order ' + k)
        require(deps == baseline[k]['needs'] and version == baseline[k]['version'], 'dependency/version ' + k)
        tasks[k] = dict(needs=deps, docs=list(map(document, docs.split())), version=version,
                        title=title, test=test, criteria={})
    require(list(tasks) == list(baseline), 'missing or reordered card')
    for rid, k, origin, doc, goal, ac in parse("work/requirements.psv", 6):
        require(k in tasks and rid not in ids and origin in ('user', 'design'), 'requirement ' + rid)
        ids.add(rid)
        tasks[k]['criteria'][rid] = dict(origin=origin, goal=goal, ac=ac, doc=document(doc))
    for k, t in tasks.items():
        require(t['criteria'] and sorted(t['criteria']) == sorted(baseline[k]['requirements']), 'scope ' + k)
    require(len(ids) == 81, 'unexpected scope count')
    seen = set()
    for k in reversed(tasks):
        if k == '39' or k in seen:
            seen.update(tasks[k]['needs'])
    require(seen | {'39'} == tasks.keys(), 'orphan card')
    return tasks


def specs():
    q = load('spec/lesson.json')
    require(q['production'] is False and q['status'] == 'draft' and q['review'] is None
            and q['split']=='practice' and q['kind']=='single-choice', 'development fixture only')
    require(type(q['seconds']) is int and 0 < q['seconds'] <= 3600 and q['prereqs'] == [], 'duration/prerequisites')
    for f in 'id unit family direction skill goal hint instruction source register concept_id sense_id locale'.split():
        require(text(q[f]), 'lesson ' + f)
    options = [o['id'] for o in q['choices']]
    words = [o['text'] for o in q['choices']]
    require(all(map(text, options + words)) and len(set(options)) == len(options) == len(set(words))
            and len(options) >= 2, 'choices')
    require(isinstance(q['accept'], list) and len(q['accept']) == 1 and q['accept'][0] in options
            and words[options.index(q['accept'][0])] == 'بَ', 'answer for demo')
    require(set(q['feedback']) == set(options) and all(map(text, q['feedback'].values())), 'feedback')
    con = sqlite3.connect(':memory:')
    try:
        con.executescript(read('spec/core.sql'))
        tables = {i[0] for i in con.execute("select name from sqlite_master where type='table'")}
        require(set('pack concept edge item session event projection'.split()) <= tables, 'missing table')
        require(con.execute('pragma foreign_keys').fetchone() == (1,) and
                con.execute('pragma user_version').fetchone() == (2,) and
                con.execute('pragma integrity_check').fetchone() == ('ok',), 'schema')
    finally:
        con.close()


def template(k, task):
    entry = {key: "" for key in PROOF_FIELDS}
    entry.update(card=k, criteria={i: "" for i in task['criteria']}, status='pending')
    if k in ('34', '35', '39'):
        entry['platforms'] = {p:dict(target="", evidence="", results={j:'not-run' for j in JOURNEYS})
                              for p in PLATFORMS}
    return entry


def evidence(path, k):
    require(text(path) and not Path(path).is_absolute(), 'relative evidence path required')
    base = (ROOT/'evidence').resolve()
    f = (ROOT/path).resolve()
    require(base.is_relative_to(ROOT) and f.is_relative_to(base) and f.is_file()
            and f.stat().st_size, 'missing or invalid artifact ' + k)
    require(f not in (base/(str(i).zfill(2)+'.json') for i in range(1, 40)), 'record is not artifact')
    with f.open('rb') as stream:
        require(stream.read(65536).strip(), 'blank artifact')
    return f


def validate_proof(k, task):
    name = 'evidence/' + k + '.json'
    p = ROOT/name
    require(p.is_file() and not p.is_symlink() and p.resolve().is_relative_to(ROOT), name)
    obj = load(name)
    for old in (ROOT/'work/history').glob('*/'+k+'.json'):
        require(old.read_bytes() != p.read_bytes(), 'unchanged archived evidence '+k)
    require(obj['card'] == k and obj['status'] == 'pass', 'card/status ' + k)
    require(all(text(obj[f]) for f in PROOF_FIELDS), 'missing evidence field ' + k)
    require(obj['criteria'].keys() == task['criteria'].keys() and
            all(map(text, obj['criteria'].values())), 'per-requirement results ' + k)
    artifact = evidence(obj['artifact'], k)
    if k in ('34', '35', '39'):
        require(set(obj['platforms']) == set(PLATFORMS), 'six platforms required')
        for key, v in obj['platforms'].items():
            require(text(v['target']) and set(v['results']) == set(JOURNEYS), 'matrix ' + key)
            evidence(v['evidence'], k)
            for j, result in v['results'].items():
                if result != 'pass':
                    require(k == '34' and result in ('blocked','fail','not-run')
                            and text(v.get('reasons', {}).get(j)), 'unresolved ' + key + '/' + j)
    return artifact


def digest(file):
    h=hashlib.sha256()
    with file.open('rb') as stream:
        for chunk in iter(lambda:stream.read(65536),b''):
            h.update(chunk)
    return h.hexdigest()


def fingerprints(k, main):
    filename='evidence/'+k+'.json'
    files={filename:ROOT/filename,'artifact':main}
    for key, row in load(filename).get('platforms',{}).items():
        files[key]=evidence(row['evidence'],k)
    return {name:digest(path) for name,path in files.items()}


def validate(state, tasks):
    require(isinstance(state, dict) and state.keys() <= tasks.keys(), 'state keys')
    done, used, active = set(), set(), []
    for k,t in tasks.items():
        if k not in state:
            continue
        row = state[k]
        s = row['status']
        require(s in ('done', 'active', 'blocked') and text(row['note']), 'status/note ' + k)
        require(set(t['needs']) <= done, 'missing dependency ' + k)
        if s == 'blocked':
            require(text(row.get('unblock')), 'unblock condition ' + k)
        if s == 'active':
            active.append(k)
        if s == 'done':
            require(row['evidence'] == 'evidence/'+k+'.json', 'proof path ' + k)
            artifact = validate_proof(k,t)
            require(artifact not in used, 'reused primary artifact ' + k)
            require(row.get('files') == fingerprints(k,artifact), 'changed evidence '+k)
            used.add(artifact)
            done.add(k)
    require(len(active) <= 1, 'multiple active cards')
    return done


def ready(tasks, state, done):
    return sorted([k for k,t in tasks.items() if k not in done and set(t['needs']) <= done and
                   state.get(k,{}).get('status') != 'blocked'],
                  key=lambda k: state.get(k,{}).get('status') != 'active')


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
            f.write('\n')
            f.flush()
            os.fsync(f.fileno())
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


@contextmanager
def writer():
    lock = STATE.with_suffix('.lock')
    with lock.open('x') as f:
        f.write(str(os.getpid()))
    try:
        yield
    finally:
        lock.unlink(missing_ok=True)


def show(k, t, state, done):
    docs = t['docs'].copy()
    print(k, 'v'+t['version'], t['title'], '|',state.get(k,{}).get('status','open'))
    print('AC:', t['test'])
    for rid,c in t['criteria'].items():
        if c['doc'] not in docs:
            docs.append(c['doc'])
        print(rid,c['goal'],'—',c['ac'])
    print('Read:', *docs)
    if k in ('03','14'):
        print('Sample: spec/lesson.json')
    if k in ('04','06','09','24','32'):
        print('Schema: spec/core.sql')
    if k in state:
        print('Note:',state[k]['note'],state[k].get('unblock',''))
    missing = sorted(set(t['needs'])-done)
    if missing:
        print('Missing:',*missing)


def main():
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',nargs='?',default='next',
                        help="check | next | status | NN | template | start | block | done | reopen")
    parser.add_argument('card',nargs='?')
    parser.add_argument('--note')
    parser.add_argument('--unblock')
    a = parser.parse_args()
    op,k = a.action,a.card
    tasks = catalog()
    specs()
    if op in ('start','block','done','reopen'):
        require(k in tasks and text(a.note), 'specify card and --note')
        with writer():
            state = load(STATE)
            if op == 'reopen':
                require(k in state, 'already open')
                affected = {k}
                for i, t in tasks.items():
                    if affected.intersection(t['needs']):
                        affected.add(i)
                old = {i:state.pop(i) for i in sorted(affected) if i in state}
                validate(state,tasks)
                stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
                archive = ROOT/'work/history'/stamp
                write_json(archive/'prior.json', dict(reason=a.note, prior=old))
                for i in old:
                    file = ROOT/'evidence'/(i+'.json')
                    if file.is_file() and file.resolve().is_relative_to(ROOT):
                        (archive/file.name).write_bytes(file.read_bytes())
                print('Reopened:', *old)
            else:
                done = validate(state,tasks)
                require(k not in done and set(tasks[k]['needs'])<=done,'unavailable '+k)
                row = dict(note=a.note, status={'start':'active','block':'blocked','done':'done'}[op])
                if op == 'block':
                    row['unblock'] = a.unblock
                if op == 'done':
                    require(state.get(k,{}).get('status') == 'active','start card first')
                    row['evidence'] = 'evidence/'+k+'.json'
                    row['files'] = fingerprints(k,validate_proof(k,tasks[k]))
                state[k] = row
                validate(state,tasks)
                print(k,row['status'])
            write_json(STATE,state)
        return
    state = load(STATE)
    done = validate(state,tasks)
    queue = ready(tasks,state,done)
    if op == 'template' and k in tasks:
        print(json.dumps(template(k,tasks[k]),ensure_ascii=False,indent=2))
    elif op in ('check','status'):
        print(len(tasks),'cards;',sum(len(t['criteria']) for t in tasks.values()),'criteria;',
              len(done),'recorded done; structural checks only')
        if op=='status':
            print('Ready:',*queue)
            for i,row in state.items():
                if row['status']!='done':
                    print(i,row['status'],row['note'],row.get('unblock',''))
    elif op == 'next' and not queue:
        if len(done) == len(tasks):
            print('Recorded complete. Human verification still required.')
        else:
            print('Blocked:',*[k for k,v in state.items() if v['status']=='blocked'])
    elif op == 'next' or op in tasks:
        i = queue[0] if op == 'next' else op
        show(i,tasks[i],state,done)
    else:
        parser.error('invalid action or card')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError, sqlite3.Error) as exc:
        print('FAIL:',exc,file=sys.stderr)
        sys.exit(1)
