"""Regression checks in isolated temporary copies. No state or evidence in project is written."""
import json, hashlib
from pathlib import Path
import shutil, sqlite3, subprocess, sys, tempfile, unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import agent


class Kit(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        for name in ('AGENTS.md','START.md','tools/agent.py','spec/baseline.json',
                     'spec/core.sql','spec/lesson.json','work/tasks.txt',
                     'work/decisions.md','work/requirements.psv'):
            (self.root/name).parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(ROOT/name,self.root/name)
        shutil.copytree(ROOT/'docs',self.root/'docs')
        (self.root/'evidence').mkdir()
        self.dump('work/state.json', {})
        self.tasks=agent.catalog()
        self.state={}

    def dump(self,name,obj):
        (self.root/name).write_text(json.dumps(obj,ensure_ascii=False),encoding='utf-8')

    def read(self,name):
        return (self.root/name).read_text(encoding='utf-8')

    def cmd(self,*args,ok=True):
        r=subprocess.run([sys.executable,'tools/agent.py',*args],cwd=self.root,
                         capture_output=True,encoding='utf-8')
        self.assertEqual(r.returncode==0,ok,(args,r.stdout,r.stderr))
        return r.stdout if ok else r.stderr

    def proof(self,k):
        f='evidence/'+k+'.json'
        obj=agent.template(k,self.tasks[k])
        for field in agent.PROOF_FIELDS:
            obj[field]='isolated test'
        obj['artifact']='evidence/'+k+'.txt'
        (self.root/obj['artifact']).write_text('test '+k)
        obj['status']='pass'
        obj['criteria']={rid:'exercise validation' for rid in obj['criteria']}
        for name,row in obj.get('platforms',{}).items():
            row.update(target=name+' test', evidence=obj['artifact'],
                       results={j:'pass' for j in agent.JOURNEYS})
        self.dump(f,obj)
        self.state[k]=dict(note='simulation',status='done',evidence=f)
        self.attach(k,obj)
        return obj

    def attach(self,k,obj):
        f='evidence/'+k+'.json'
        target=self.root/obj['artifact']
        hashes={f:hashlib.sha256((self.root/f).read_bytes()).hexdigest(),
                'artifact':hashlib.sha256(target.read_bytes()).hexdigest()}
        hashes.update({p:hashes['artifact'] for p in obj.get('platforms',{})})
        self.state[k]['files']=hashes

    def check_invalid(self,key,edit):
        path=self.root/key
        path.write_text(edit(self.read(key)),encoding='utf-8')
        self.cmd('check',ok=False)

    def test_integrity(self):
        self.assertIn('81 criteria',self.cmd('check'))
        self.assertTrue(self.cmd('next').startswith('01 '))
        self.assertIn('Missing:',self.cmd('39'))
        self.assertIn('ORG01',self.cmd('next'))

    def test_missing_guide(self):
        (self.root/'docs/agent.md').unlink()
        self.cmd('check',ok=False)

    def test_missing_last(self):
        self.check_invalid('work/tasks.txt',lambda s:'\n'.join(s.splitlines()[:-1]))

    def test_changed_prerequisite(self):
        self.check_invalid('work/tasks.txt',lambda s:s.replace('02|01|','02|-|'))

    def test_empty_title(self):
        self.check_invalid('work/tasks.txt',lambda s:s.replace(s.splitlines()[0].split('|')[4],''))

    def test_duplicate_key(self):
        self.check_invalid('work/state.json',lambda s:'{"01":{},"01":{}}')

    def test_missing_requirement(self):
        self.check_invalid('work/requirements.psv',lambda s:'\n'.join(s.splitlines()[1:]))

    def test_unready_active(self):
        self.dump('work/state.json',{'39':dict(status='active',note='x')})
        self.cmd('check',ok=False)

    def test_bad_lesson(self):
        name='spec/lesson.json'
        src=json.loads(self.read(name))
        for update in [dict(accept=[]),dict(accept=['b']),dict(accept=['x']),dict(production=True),
                       dict(choices=src['choices']*2),dict(feedback={}),dict(seconds=0)]:
            with self.subTest(update=update):
                self.dump(name,src|update)
                self.cmd('check',ok=False)

    def test_whitespace_artifact(self):
        obj=self.proof('01')
        (self.root/obj['artifact']).write_text(' \t\n')
        self.dump('work/state.json',self.state)
        self.assertIn('blank artifact',self.cmd('check',ok=False))

    def test_reused_artifact(self):
        a=self.proof('01')
        b=self.proof('02')
        self.dump('evidence/02.json',b|{'artifact':a['artifact']})
        self.dump('work/state.json',self.state)
        self.assertIn('reused',self.cmd('check',ok=False))

    def test_path_and_criteria(self):
        obj=self.proof('01')
        self.dump('work/state.json',self.state)
        for update in [dict(artifact='../out.txt'),dict(artifact='AGENTS.md'),dict(card='02'),
                       dict(criteria={}),dict(status='pending'),dict(artifact='evidence/01.json')]:
            with self.subTest(update=update):
                self.dump('evidence/01.json',obj|update)
                self.cmd('check',ok=False)

    def test_transitions_and_cascade(self):
        self.cmd('start','02','--note','x',ok=False)
        self.cmd('start','01','--note','a')
        prev=self.read('work/state.json')
        self.cmd('done','01','--note','x',ok=False)
        self.assertEqual(prev,self.read('work/state.json'))
        self.proof('01')
        self.cmd('done','01','--note','ok')
        self.cmd('block','02','--note','x',ok=False)
        self.cmd('block','02','--note','missing SDK','--unblock','SDK available')
        self.assertTrue(self.cmd('next').startswith('03 '))
        self.cmd('start','03','--note','work')
        self.cmd('start','02','--note','other',ok=False)
        self.cmd('reopen','01','--note','test')
        self.assertEqual(json.loads(self.read('work/state.json')),{})
        self.assertEqual(len(list((self.root/'work/history').glob('*/01.json'))),1)

    def test_changed_artifact(self):
        obj=self.proof('01')
        self.dump('work/state.json',self.state)
        self.cmd('check')
        (self.root/obj['artifact']).write_text('changed')
        self.assertIn('changed evidence',self.cmd('check',ok=False))
        self.cmd('reopen','01','--note','changed result')
        self.cmd('start','01','--note','again')
        self.assertIn('archived',self.cmd('done','01','--note','again',ok=False))

    def test_cli_templates(self):
        for k in ('01','34','35','39'):
            data=json.loads(self.cmd('template',k))
            self.assertEqual(data['status'],'pending')
            self.assertEqual(set(data['criteria']),set(self.tasks[k]['criteria']))
            if k!='01':
                self.assertEqual(6,len(data['platforms']))
                self.assertTrue(all(len(r['results'])==12 for r in data['platforms'].values()))

    def test_wait_and_unblock(self):
        self.cmd('block','01','--note','a','--unblock','b')
        self.assertIn('Blocked:',self.cmd('next'))
        self.cmd('start','01','--note','c')
        self.assertIn('active',self.cmd('next'))

    def test_no_overwrite_under_lock(self):
        (self.root/'work/state.lock').write_text('busy')
        self.cmd('start','01','--note','change',ok=False)
        self.assertEqual(json.loads(self.read('work/state.json')),{})

    def test_full_route_and_final_release(self):
        for k in self.tasks:
            self.assertTrue(self.cmd('next').startswith(k+' '))
            obj=self.proof(k)
            self.dump('work/state.json',self.state)
            if k in ('34','35','39'):
                rec=obj['platforms']['ios']
                rec['results']['record']='blocked'
                rec['reasons']={'record':'test only'}
                self.dump('evidence/'+k+'.json',obj)
                self.attach(k,obj)
                self.dump('work/state.json',self.state)
                self.cmd('check',ok=(k=='34'))
                if k!='34':
                    rec['results']['record']='pass'
                    self.dump('evidence/'+k+'.json',obj)
                    self.attach(k,obj)
                    self.dump('work/state.json',self.state)
        self.assertIn('Recorded complete',self.cmd('next'))


class Store(unittest.TestCase):
    def setUp(self):
        db=sqlite3.connect(':memory:')
        self.db=db
        self.addCleanup(db.close)
        db.executescript((ROOT/'spec/core.sql').read_text(encoding='utf-8'))
        db.execute("insert into pack values ('p',1,'d','dev')")
        db.executemany("insert into concept values (?,'node','label')",[(c,) for c in 'abc'])
        db.execute("insert into item values ('i','p',1,'a','s','r','family','payload')")
        db.execute("insert into session values ('sid','me','plan','UTC',0,'active')")
        db.commit()

    def event(self,**kw):
        obj=dict(id='ev',session_id='sid',item_id='i',pack_id='p',rev=1,skill='L',direction='read',
                 rubric_rev=1,kind='attempt',result='pass',help=0,utc='2026-01-01T00:00:00Z',
                 duration_ms=990,payload='{}',parent_id=None)
        obj.update(kw)
        self.db.execute('insert into event('+','.join(obj)+') values('+','.join(':'+s for s in obj)+')',obj)

    def test_attempt(self):
        self.event()
        for kw in [dict(),dict(id='2',rev=2),dict(id='2',duration_ms=-1),dict(id='3',help=2),
                   dict(id='4',result='maybe'),dict(id='5',rev=None),dict(id='6',item_id=None)]:
            with self.assertRaises(sqlite3.IntegrityError):
                self.event(**kw)

    def test_pause_and_correction(self):
        self.event()
        self.event(id='c',parent_id='ev',kind='supersede',result='fail')
        self.event(id='z',kind='pause',result=None,item_id=None,pack_id=None,rev=None)
        for bad in [dict(parent_id='none'),dict(parent_id='ev',direction='speak'),dict(parent_id='z')]:
            with self.assertRaises(sqlite3.IntegrityError):
                self.event(id='bad',kind='grade',**bad)

    def test_atomic_rollback(self):
        with self.assertRaises(sqlite3.IntegrityError),self.db:
            self.db.execute("update session set cursor=1")
            self.event()
            self.event()
        self.assertEqual(self.db.execute("select cursor from session").fetchone(),(0,))
        self.assertEqual(self.db.execute("select count(*) from event").fetchone(),(0,))

    def test_graph(self):
        self.db.executemany("insert into edge values (?,?,?,'src')",
                            [('a','b','prerequisite'),('b','c','prerequisite'),('c','a','meaning')])
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("insert into edge values ('c','a','prerequisite','src')")
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("update edge set kind='prerequisite' where a='c'")

    def test_sense_direction_rubric(self):
        for sense in ('x','y'):
            for direction in ('read','write'):
                for revision in (1,2):
                    self.db.execute("insert into projection values ('me','a',?,'r','L',?,?,'v','{}',NULL)",
                                    (sense,direction,revision))
        self.assertEqual(self.db.execute('select count(*) from projection').fetchone(),(8,))


if __name__=='__main__':
    unittest.main()
