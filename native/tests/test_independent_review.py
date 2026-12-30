"""Offline review protocol. Test replies have no authority outside their disposable homes."""
from contextlib import contextmanager, ExitStack
import json, os, shutil, tempfile, unittest, sys
from pathlib import Path
from unittest.mock import patch
ROOT=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(ROOT/'updates'),str(ROOT)]
import heal,naut
from host.ai import assistant_service
from host.system import health

class Review(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=home=Path(tmp.name)
        self.log=heal.Log(home)
        self.fault=dict(kind='ValueError',event='service_failed',places=[['test.ncore','sample',3]],count=3)
        self.steps=[]
        self.mode=''
        self.repo=repo=home/'fixture'
        repo.mkdir()
        self.source=Path('native/host/system/sample.nsys')
        self.test=Path('native/tests/test_sample.py')
        (repo/self.source).parent.mkdir(parents=True)
        (repo/self.test).parent.mkdir(parents=True)
        (repo/self.source).write_text('def sample():return False\n')
        (repo/'native/tests/test_baseline.py').write_text('import unittest\nclass Check(unittest.TestCase):\n def test_baseline(self):self.assertTrue(True)\n')
        heal.git(repo,'init','-q')
        heal.git(repo,'add','-A')
        heal.git(repo,'-c','user.name=Fixture','-c','user.email=fixture@example.invalid','commit','--no-gpg-sign','-qm','source')
        stack=ExitStack()
        self.addCleanup(stack.close)
        @contextmanager
        def clone(folder,head):
            with tempfile.TemporaryDirectory(dir=home) as temp:
                dest=Path(temp)/'copy'
                shutil.copytree(folder,dest)
                yield dest
        self.installer=heal.install
        for key,value in dict(source=lambda home:repo,copy=clone,commit_of=lambda *a:'base',installed=lambda:'0.5.0-160.1',
                              ask_codex=self.code,boxed=self.box,package=self.package,starts=self.start,
                              install=lambda *a:self.fail('preview tried to install')).items():
            stack.enter_context(patch.object(heal,key,value))
        stack.enter_context(patch.object(assistant_service,'ask_online',self.answer))

    def box(self,folder,home,*cmd,**kw):
        self.steps.append('test')
        return [sys.executable,'-IB','-m','unittest','discover','-s',folder/'native/tests','-p',cmd[-1]]

    def code(self,work,home,prompt,schema,write,minutes):
        self.steps.append('codex')
        self.assertIn('must return true',prompt)
        (work/self.source).write_text('def sample():return True\n')
        (work/self.test).write_text("import unittest,runpy\nfrom pathlib import Path\nclass Sample(unittest.TestCase):\n def test_value(self):\n  s=Path(__file__).resolve().parents[1]/'host/system/sample.nsys'\n  self.assertTrue(runpy.run_path(str(s))['sample']())\n")
        if self.mode=='edit-test':
            p=work/'native/tests/test_baseline.py'
            p.write_text(p.read_text()+'# extra\n')
        if self.mode=='vacuous':
            p=work/self.test
            p.write_text(p.read_text().replace("runpy.run_path(str(s))['sample']()","True"))
        return dict(fixed=True,title='Fix',severity='small',explanation='Repaired')

    def package(self,*args):self.steps.append('build')
    def start(self,*args):
        self.steps.append('launch')
        if self.mode=='bad-launch':raise heal.Stopped('did not start')

    def answer(self,provider,system,text,stopped):
        self.assertEqual(provider,'claude')
        body=json.loads(text)
        if 'digest' not in body:
            self.steps.append('diagnosis')
            if self.mode=='offline':raise assistant_service.Refused('absent')
            return json.dumps(dict(proceed=self.mode!='unclear',diagnosis='Wrong default',acceptance='must return true'))
        self.steps.append('review')
        self.assertEqual(body['baseline_passed'],1)
        self.assertEqual(body['candidate_passed'],2)
        self.assertIn('def sample()',body['patch'])
        self.assertTrue(body['hidden_launch'])
        if self.mode=='bad-data':return '{"approved":"true"}'
        return json.dumps(dict(approved=self.mode!='decline',reason='Checked',digest='0' if self.mode=='mismatch' else body['digest']))

    def exercise(self):
        return heal.repair(self.home,self.log,'case',self.fault,'0.5.0-160.1')['state']

    def test_review_bound_to_verified_bytes(self):
        self.assertEqual(self.exercise(),'staged')
        self.assertEqual(self.steps,['diagnosis','test','codex','test','test','build','launch','review'])
        self.assertIn('Reviewed patch',str(list(health.review_rows(self.home))))
        self.assertIn('False',(self.repo/self.source).read_text())
        self.assertFalse((self.log.folder/'Candidate.patch').exists())
        self.assertFalse((self.log.folder/'Stage.plist').exists())
        self.assertEqual((self.log.folder.parent/'Candidate.patch').stat().st_mode&0o777,0o600)
        (self.log.folder.parent/'Candidate.patch').write_bytes(b'changed')
        self.assertIn('Unverified',str(list(health.review_rows(self.home))))

    def test_unavailable_diagnosis_stops_before_writing(self):
        for mode in ['offline','unclear']:
            self.mode=mode
            self.assertEqual(self.exercise(),'refused')
        self.assertEqual(self.steps,['diagnosis','diagnosis'])

    def test_regression_and_launch_are_required(self):
        for mode in ['edit-test','vacuous','bad-launch']:
            self.mode=mode
            self.assertEqual(self.exercise(),'refused')
        self.assertNotIn('review',self.steps)

    def test_invalid_review_or_changed_patch_blocks(self):
        for mode in ['bad-data','mismatch','decline']:
            self.mode=mode
            self.assertEqual(self.exercise(),'refused')
            self.assertEqual(self.steps[-1],'review')
            self.assertFalse((self.log.folder.parent/'Candidate.patch').exists())

    def test_no_install_even_with_a_review(self):
        with patch.object(heal,'run') as invoke, self.assertRaises(heal.Stopped):
            self.installer('anything')
        invoke.assert_not_called()

    def test_rollback_cannot_touch_installed_system(self):
        with patch.object(heal,'package') as build, self.assertRaises(heal.Stopped):
            heal.undo(self.home,self.log,{},'preview')
        build.assert_not_called()

    def test_no_private_paths(self):
        self.fault['places']=[['/home/private/file','f',1]]
        self.assertEqual(self.exercise(),'refused')
        self.assertFalse(self.steps)
