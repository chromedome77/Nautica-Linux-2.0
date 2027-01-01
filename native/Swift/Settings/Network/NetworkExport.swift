import PacificNativeKit

struct NetworkExport {
    let events:[NetworkStream.Event]?,sockets:[LiveConnections.Socket],stamp:String
    var title:String {events==nil ? "Connections":"Live Console"}
    var text:String {
        if let events {return events.map{$0.text}.joined(separator:"\n")+"\n"}
        let lines=sockets.map{$0.key+"   RTT "+($0.delay.isEmpty ? "–":$0.delay+" ms")+($0.tcp ? "   ↓ "+ActivityFormat.data(Double($0.received))+"   ↑ "+ActivityFormat.data(Double($0.sent)):"")}
        return (["Connected sockets  ·  "+stamp+"  ·  TCP bytes since last scan"]+lines).joined(separator:"\n")+"\n"
    }
    func html(_ captured:String)->String {
        func esc(_ s:String)->String {
            var result=""
            for c in s.unicodeScalars {
                switch c {
                case "&":result+="&amp;"
                case "<":result+="&lt;"
                case ">":result+="&gt;"
                default:result.unicodeScalars.append(c)
                }
            }
            return result
        }
        var rows="",rx=0.0,tx=0.0,measured=false
        func row(_ time:String,_ kind:String,_ s:LiveConnections.Socket?,_ incoming:Int?,_ outgoing:Int?,_ note:String="") {
            rows+="<tr><td>"+esc(time)+"<td><span>"+esc(kind)+"</span>"
            if let s {
                for field in [s.process,s.pid,s.transport,s.local,s.host,s.remote,s.delay] {rows+="<td>"+(field.isEmpty ? "–":esc(field))}
                if let a=incoming,let b=outgoing {
                    rx+=Double(a);tx+=Double(b);measured=true
                    rows+="<td>\(a)<td>\(b)"
                } else {rows+="<td>–<td>–"}
            } else {rows+="<td colspan=9>"+esc(note)}
            rows+="</tr>\n"
        }
        if let events {
            for e in events {row(e.stamp,e.kind.rawValue,e.socket,e.incoming,e.outgoing,e.title+" · "+e.detail)}
        } else {
            for s in sockets {row(stamp,"Active",s,s.tcp ? s.received:nil,s.tcp ? s.sent:nil)}
        }
        let count=events?.count ?? sockets.count
        let note=events==nil ? "TCP bytes since the previous scan":"TCP bytes counted once per transfer event"
        let share=Int((100*rx/max(1,rx+tx)).rounded())
        return #"""
        <!doctype html><html lang="en"><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Network Analysis · \#(title)</title><style>
        :root{color-scheme:light dark;--bg:#f3f6fb;--panel:white;--ink:#142645;--muted:#51637d;--blue:#075bc7;--green:#007260;--line:#dae2ef;--tint:#e6f1ff}
        @media(prefers-color-scheme:dark){:root{--bg:#101824;--panel:#192536;--ink:#f4f7fc;--muted:#b8c7da;--blue:#82bdff;--green:#5bdfc3;--line:#334763;--tint:#203e61}}
        *{box-sizing:border-box}body{margin:0 auto;max-width:1440px;padding:4vw;background:var(--bg);color:var(--ink);font:14px/1.5 system-ui,sans-serif;font-variant-numeric:tabular-nums}
        header,nav{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:12px}
        header,p,footer{color:var(--muted);font-size:13px}strong{display:flex;align-items:center;gap:9px;letter-spacing:.09em;text-transform:uppercase;font-size:12px;color:var(--blue)}
        h1{font-size:clamp(27px,4vw,46px);letter-spacing:-.045em;margin:14px 0 20px}h2{font-size:21px;letter-spacing:-.02em}
        section,article{background:var(--panel);border:1px solid var(--line);border-radius:16px;overflow:hidden;box-shadow:0 5px 22px #19375506}
        section{display:grid;grid-template-columns:1fr 1fr 1fr}div{padding:clamp(10px,2vw,24px);font-size:13px;color:var(--muted)}
        div+div{border-left:1px solid var(--line)}b{display:block;font-size:clamp(17px,3vw,29px);letter-spacing:-.035em;color:var(--ink)}
        div:nth-child(2) b,td:nth-child(10){color:var(--blue)}div:last-of-type b,td:nth-child(11){color:var(--green)}
        i{grid-column:1/-1;height:4px;background:\#(rx+tx>0 ? "linear-gradient(90deg,var(--blue) \(share)%,var(--green) \(share)%)":"var(--line)")}
        input{background:var(--panel);color:inherit;border:1px solid var(--line);border-radius:9px;padding:9px 13px;font:inherit;max-width:100%}
        article{overflow:auto;max-height:72vh}table{border-spacing:0;width:100%;font-size:13px;text-align:left}
        td,th{padding:12px 10px;white-space:nowrap;border-bottom:1px solid var(--line)}
        th{position:sticky;top:0;background:var(--panel);font-size:12px;color:var(--muted)}
        td:first-child,th:first-child{padding-left:18px;color:var(--muted)}td:last-child,th:last-child{padding-right:18px}
        td:nth-child(n+9),th:nth-child(n+9){text-align:right}td:nth-child(3){font-weight:600}td[colspan]{white-space:normal;overflow-wrap:anywhere}
        span{color:var(--blue);background:var(--tint);border-radius:6px;padding:3px 7px;font-size:12px;font-weight:600}
        tr:nth-child(even){background:var(--bg)}tbody tr:hover{background:var(--tint)}footer{margin:16px 0}
        @media screen and (max-width:1050px){
        article{max-height:none;overflow:visible;border:0;background:none}table,tbody{display:block}thead{position:absolute;clip-path:inset(100%);width:1px;height:1px;overflow:hidden}
        tbody tr:not([hidden]){display:flex;align-items:baseline;gap:5px 12px;flex-wrap:wrap;background:var(--panel);padding:13px 16px;border-bottom:1px solid var(--line)}
        td,td:first-child,td:last-child{padding:0;border:none;white-space:normal;overflow-wrap:anywhere}td:nth-child(4):before{content:"PID "}
        td:nth-child(6):before{content:"Local "}td:nth-child(7){flex-basis:100%}td:nth-child(8):before{content:"Port "}
        td:nth-child(9):after{content:" ms"}td:nth-child(10):before{content:"↓ "}td:nth-child(11):before{content:"↑ "}
        td:nth-child(n+10):after{content:" B"}}
        @media print{@page{size:landscape}body{padding:0}body,th,article,section{background:white;color:black;box-shadow:none}article{max-height:none;overflow:visible;border:0}th,td,span{font-size:9pt;white-space:normal;overflow-wrap:anywhere;padding:5px 3px;color:black!important}th{position:static}tr{break-inside:avoid}input{display:none}}
        </style></head><body><header><strong><svg width="34" height="24" viewBox="0 0 34 24" aria-hidden="true"><path d="M2 14h7l4-10 6 16 4-10 3 4h6" fill="none" stroke="currentColor" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"/></svg>Nautica OS</strong>Exported \#(esc(captured))</header>
        <h1>Network Analysis</h1><section><div>\#(events==nil ? "Sockets":"Events")<b>\#(count)</b></div>
        <div>↓ Incoming<b>\#(measured ? ActivityFormat.data(rx):"–")</b></div><div>↑ Outgoing<b>\#(measured ? ActivityFormat.data(tx):"–")</b></div><i></i></section>
        <p>\#(note). Totals cover the full report. A dash indicates unavailable data.</p>
        <nav><h2>\#(title)</h2><input hidden type="search" aria-label="Filter rows" placeholder="Filter by app, IP or port"></nav>
        <article tabindex="0" aria-label="Network activity"><table><thead><tr><th>Time<th>Event<th>Process<th>PID<th>Type<th>Local port<th>Remote IP<th>Port<th>RTT (ms)<th>Incoming (B)<th>Outgoing (B)</tr></thead><tbody>
        \#(rows)</tbody></table></article><footer id="count">\#(count) rows</footer>
        <script>
        const input=document.querySelector("input"),rows=[...document.querySelectorAll("tbody tr")];
        input.hidden=false;input.oninput=()=>{let n=0;const words=input.value.toLowerCase().split(/\s+/);
        for(const row of rows){const text=[...row.cells].map(c=>c.textContent).join(" ").toLowerCase();
        row.hidden=!words.every(w=>text.includes(w));if(!row.hidden)n++}
        document.getElementById("count").textContent=n+" of "+rows.length+" rows"};
        </script></body></html>
        """#
    }
}
