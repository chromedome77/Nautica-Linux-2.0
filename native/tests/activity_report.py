"""python3 -IB native/tests/activity_report.py /path/to/built/Kit"""
from pathlib import Path
import os, subprocess, sys, tempfile

here=Path(__file__).resolve().parent
kit=Path(sys.argv[1])
checks="""<script>
(()=>{
  const get=sel=>document.querySelector(sel), controls=document.querySelectorAll('select');
  const ids=()=>[...document.querySelectorAll('tbody tr:not([hidden])')].map(r=>r.cells[1].textContent).join(',');
  const check=(ok,name)=>{if(!ok)throw Error(name);document.title=name};
  function input(field,value){field.value=value;field.dispatchEvent(new Event('input',{bubbles:true}))}
  check(ids()==='22,9,100' && get('#empty').offsetHeight===0,'cpu');
  get('#memory button').click();
  check(ids()==='22,9,100','units');
  get('#memory button').click();
  check(ids()==='9,22,100' && get('#memory').getAttribute('aria-sort')==='ascending','unknown last');
  get('#pid button').click();
  check(ids()==='9,22,100','numeric PID');
  input(get('input'),'eDiTor');
  input(controls[0],'Running');
  check(ids()==='22','state and search');
  input(controls[1],'root');
  check(ids()==='' && get('#empty').offsetHeight>0,'no matches');
  get('form button').click();
  setTimeout(()=>{
    check(ids()==='9,22,100' && get('#empty').offsetHeight===0,'clear');
    input(get('input'),'100');
    check(ids()==='100' && get('tbody').textContent.includes('<script>bad()'),'escaped name');
    check(get('table').getBoundingClientRect().width>=get('.grid').clientWidth &&
      get('#name').offsetWidth>=140 && document.body.scrollWidth<=innerWidth,'report-passed');
  },10);
})();
</script>"""
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp)
    exe=root/'sample'
    subprocess.run([os.getenv('SWIFTC','swiftc'),'-static-stdlib','-I',kit,here.parent/'Swift/Apps/ActivityReport.swift',
                    here/'ActivityReportTests.swift',kit/'libPacificNativeKit.a','-o',exe],check=True)
    html=subprocess.check_output([exe],text=True)
    page=root/'sample.html'
    page.write_text(html.replace('</body>',checks+'</body>'))
    for size in ('1280,800','390,844'):
        result=subprocess.run(['chromium','--headless','--disable-background-networking','--disable-gpu','--no-first-run',
            '--user-data-dir='+tmp+'/browser','--window-size='+size,'--virtual-time-budget=500','--dump-dom',page.as_uri()],
            text=True,capture_output=True,timeout=20,check=True)
        title=result.stdout.partition('<title>')[2].partition('</title>')[0]
        assert title=='report-passed',(size,title,result.stderr[-300:])
        print(size,'offline process report, sorting, filters, reset, unsafe names and layout passed')
