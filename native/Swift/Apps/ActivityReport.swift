import PacificNativeKit

enum ActivityReport {
    // Process and account names are untrusted. They only occur in text nodes.
    private static func escape(_ value:String)->String {
        var out=""
        for c in value.unicodeScalars {
            switch c {
            case "&":out+="&amp;"
            case "<":out+="&lt;"
            case ">":out+="&gt;"
            default:out.unicodeScalars.append(c)
            }
        }
        return out
    }

    static func html(_ sample:ActivitySample,tab:ActivityTab,captured:String)->String {
        typealias F=ActivityFormat
        let fields=ActivityColumn.all(.cpu)
        let base=["name","pid","cpu","memory","threads","state","user","time","parent"]
        let columns=base.compactMap{id in fields.first{$0.id==id}}+ActivityColumn.all(tab).filter{!$0.optional && !base.contains($0.id)}
        let headings=columns.map{c in
            let numeric=c.isNumber ? " class=num":""
            return "<th scope=col id=\"\(c.id)\"\(numeric)><button>\(escape(c.title))</button></th>"
        }.joined()
        var rows=""
        for p in sample.processes {
            rows+="<tr>"
            for c in columns {
                var key=c.isNumber || c.id=="name" ? "":" class=text",text=c.text(p)
                if case .number(let metric,_)=c.value {
                    let value=p[metric]
                    key=value<0 ? " data-n=\"\"":" data-n=\"\(value)\""
                    if value<0 {text="–"}
                }
                rows+="<td\(key)>"+escape(text)
                if c.id=="name" && !p.app.isEmpty && p.app != p.name {rows+="<small> "+escape(p.app)+"</small>"}
                rows+="</td>"
            }
            rows+="</tr>\n"
        }
        let warning=sample.truncated ? "<p role=alert>Partial sample. The process limit was reached.</p>":""
        return #"""
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Activity Monitor · \#(escape(captured))</title>
        <style>
        :root{color-scheme:light dark;--page:#f2f5f9;--paper:white;--ink:#182437;--sub:#53637a;--line:#dae1eb;--accent:#075fc6;--tint:#eaf3ff}
        @media(prefers-color-scheme:dark){:root{--page:#12161c;--paper:#1d232c;--ink:#f1f5fa;--sub:#afbdd1;--line:#374252;--accent:#84bdff;--tint:#24364e}}
        *{box-sizing:border-box}
        body{margin:0;background:var(--page);color:var(--ink);font:14px/1.45 system-ui,sans-serif;font-variant-numeric:tabular-nums}
        main{max-width:1540px;margin:auto;padding:clamp(12px,3vw,42px)}
        header,.brand,form{display:flex;align-items:center;gap:10px;flex-wrap:wrap}
        header{justify-content:space-between;margin-bottom:22px}
        .brand{font-weight:600;color:var(--accent)}
        h1{margin:4px 0 0;font-size:clamp(24px,4vw,34px);line-height:1.2;letter-spacing:-.035em}
        time,small,dt,output,footer{color:var(--sub);font-size:13px}
        dl,section{background:var(--paper);border:1px solid var(--line);border-radius:14px;overflow:hidden}
        dl{display:grid;grid-template-columns:repeat(4,1fr);padding:15px 0;margin:0 0 20px}
        dl div{padding:0 clamp(12px,2vw,24px);border-left:1px solid var(--line)}
        dl div:first-child{border:0}
        dd{font-size:clamp(18px,2vw,25px);font-weight:600;margin:1px 0 0;letter-spacing:-.025em}
        dd small{font-weight:400;letter-spacing:0;display:block}
        form{padding:14px 16px}
        input,select,button{color:inherit;font:inherit;background:transparent;border:none}
        input,select,form button{border:1px solid var(--line);border-radius:8px;padding:8px 10px;background:var(--paper);max-width:100%}
        input{flex:1 1 230px;min-width:0}
        select{max-width:min(220px,100%)}
        button,select{cursor:pointer}
        form button{color:var(--accent);font-weight:600}
        :focus-visible{outline:2px solid var(--accent);outline-offset:-2px}
        output{margin-left:auto;white-space:nowrap}
        .grid{overflow:auto;max-height:max(48vh,calc(100vh - 350px));border-top:1px solid var(--line)}
        table{width:100%;border-collapse:separate;border-spacing:0;text-align:left;font-size:13px;white-space:nowrap}
        th,td{padding:9px 14px;border-bottom:1px solid var(--line);background:var(--paper)}
        th{position:sticky;top:0;z-index:2;padding:0;color:var(--sub);background:var(--page)}
        th button{width:100%;text-align:inherit;font-weight:600;padding:11px 14px}
        th button:after{content:" ↕";font-size:12px}
        [aria-sort=ascending] button:after{content:" ↑"}
        [aria-sort=descending] button:after{content:" ↓"}
        [aria-sort],button:hover{color:var(--accent);background:var(--tint)}
        tr:hover td{background:var(--tint)}
        tr>:first-child{position:sticky;left:0;z-index:1;width:26%;min-width:clamp(140px,24vw,230px);max-width:min(300px,45vw);white-space:normal;overflow-wrap:anywhere;font-weight:600;box-shadow:1px 0 var(--line)}
        tr>th:first-child{z-index:3;white-space:nowrap}
        td small{display:block;font-weight:400;font-size:12px}
        td.text{color:var(--sub);text-align:left}
        .num,td:not(:first-child,.text){text-align:right}
        footer,#empty,noscript{padding:12px 16px;display:block}
        #empty{text-align:center;padding:40px 12px}
        [hidden]{display:none!important}
        @media(max-width:700px){
          dl{grid-template-columns:1fr 1fr;row-gap:14px}
          dl div:nth-child(3){border:0}
          form{padding:10px;gap:7px}input{flex-basis:100%}select{max-width:48%}
          th button,td{padding:10px 9px}
        }
        @media print{form{display:none}.grid,section{max-height:none;overflow:visible}table{font-size:9px}th button,td{padding:3px}tr{break-inside:avoid}}
        </style></head>
        <body><main>
        <header><div><div class="brand">
        <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true"><rect width="24" height="24" rx="6" fill="#0969da"/><path d="M2 13h5l3-8 4 14 3-9 2 3h3" fill="none" stroke="white" stroke-width="1.7" stroke-linejoin="round"/></svg>
        Activity Monitor</div><h1>Process report</h1></div>
        <time>Captured \#(escape(captured))</time></header>
        <dl>
        <div><dt>Processes</dt><dd>\#(F.count(Double(sample.processes.count)))<small>All sampled processes</small></dd></div>
        <div><dt>Threads</dt><dd>\#(F.count(sample.threads))<small>Across all processes</small></dd></div>
        <div><dt>CPU usage</dt><dd>\#(F.percent(sample.system+sample.user,1))<small>\#(F.percent(sample.system,1)) system · \#(F.percent(sample.user,1)) user</small></dd></div>
        <div><dt>Memory used</dt><dd>\#(F.memory(sample.memory[2]))<small>of \#(F.memory(sample.memory[0])) total</small></dd></div>
        </dl>\#(warning)
        <section>
        <form hidden role="search">
        <input type="search" aria-label="Search processes" placeholder="Search by process, PID or user" autocomplete="off">
        <select aria-label="State"><option value="">All states</option></select>
        <select aria-label="User"><option value="">All users</option></select>
        <button type="reset">Clear</button>
        <output aria-live="polite"></output></form>
        <noscript>Open this file in a browser with JavaScript enabled to filter and sort.</noscript>
        <div class="grid" role="region" aria-label="Process list" tabindex="0">
        <table aria-label="Processes"><thead><tr>\#(headings)</tr></thead><tbody>
        \#(rows)</tbody></table>
        <div id="empty" hidden></div>
        </div>
        <footer>CPU is measured per core and can exceed 100%. A dash means the reading was unavailable.</footer>
        </section></main>
        <script>
        const form=document.querySelector('form'), [search,state,user]=form.elements;
        const body=document.querySelector('tbody'), heads=Array.from(document.querySelectorAll('th'));
        const view=document.querySelector('.grid'), empty=document.getElementById('empty');
        const collator=new Intl.Collator(undefined,{numeric:true,sensitivity:'base'});
        const index=id=>document.getElementById(id).cellIndex;
        const stateAt=index('state'), userAt=index('user'), pidAt=index('pid');
        const rows=Array.from(body.rows,row=>{
          const cells=Array.from(row.cells,c=>c.textContent);
          const values=cells.map((text,i)=>{
            if(!heads[i].classList.contains('num')) return text;
            const raw=row.cells[i].dataset.n ?? text;
            return raw==='' ? null : Number(raw);
          });
          return {row,values,text:[cells[0],cells[pidAt],cells[userAt],cells[stateAt]].join(' ').toLowerCase()};
        });
        for(const [control,i] of [[state,stateAt],[user,userAt]]){
          const options=new Set(rows.map(r=>r.values[i]));
          for(const name of [...options].sort(collator.compare)) control.add(new Option(name,name));
        }
        function filter(){
          const words=search.value.trim().toLowerCase().split(/\s+/);
          let count=0;
          for(const r of rows){
            const show=(!state.value || state.value===r.values[stateAt]) && (!user.value || user.value===r.values[userAt])
              && words.every(word=>r.text.includes(word));
            r.row.hidden=!show;
            if(show) count++;
          }
          form.querySelector('output').textContent=count+' of '+rows.length+' processes';
          empty.hidden=count!==0;
          empty.textContent=rows.length ? 'No matches. Clear the filters to see all processes.' : 'No processes were recorded.';
          view.scrollTop=0;
        }
        function sort(head){
          const i=head.cellIndex, numeric=head.classList.contains('num');
          const ascending=head.hasAttribute('aria-sort') ? head.getAttribute('aria-sort')==='descending' : !numeric || ['pid','parent'].includes(head.id);
          for(const h of heads) h.removeAttribute('aria-sort');
          head.setAttribute('aria-sort',ascending?'ascending':'descending');
          rows.sort((a,b)=>{
            const x=a.values[i], y=b.values[i];
            if((x===null)!==(y===null)) return x===null ? 1 : -1;
            const order=numeric ? x-y : collator.compare(x,y);
            return (ascending ? order : -order) || a.values[pidAt]-b.values[pidAt];
          });
          body.replaceChildren(...rows.map(r=>r.row));
          view.scrollTop=0;
        }
        form.onsubmit=e=>e.preventDefault();
        form.oninput=filter;
        form.onreset=()=>{search.focus();setTimeout(filter,0)};
        for(const h of heads) h.querySelector('button').onclick=()=>sort(h);
        form.hidden=false;
        sort(heads[index('cpu')]);
        filter();
        </script></body></html>
        """#
    }
}
