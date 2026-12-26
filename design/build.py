"""Builds the design mockups. Sample data only: nothing here checks a network."""
from pathlib import Path
HERE = Path(__file__).parent
CSS = '''
:root{--ink:oklch(.24 .015 170);--muted:oklch(.47 .015 170);--line:oklch(.91 .006 170);--surface:oklch(.965 .005 170);
--ok:oklch(.47 .095 165);--warn:oklch(.84 .15 82);--warn-ink:oklch(.27 .05 70);--bad:oklch(.49 .185 27)}
*{box-sizing:border-box;margin:0}
body{font:14px/1.45 -apple-system,"Segoe UI",system-ui,sans-serif;color:var(--ink);background:oklch(.93 .008 170);padding:48px;-webkit-font-smoothing:antialiased}
h1{font-size:24px;letter-spacing:-.01em}.lead{color:var(--muted);font-size:16px;margin:4px 0 32px}
.row{display:flex;gap:28px;align-items:flex-start}
.cap{font-size:15px;font-weight:600;margin-bottom:12px}
.panel{width:340px;height:548px;background:#fff;border-radius:12px;overflow:hidden;display:flex;flex-direction:column;box-shadow:0 1px 2px oklch(0 0 0/.14),0 14px 36px oklch(0 0 0/.16)}
.top{padding:14px 18px 20px;color:#fff;background:var(--ok)}
.warn .top{background:var(--warn);color:var(--warn-ink)}.bad .top{background:var(--bad)}.busy .top{background:var(--surface);color:var(--ink)}
.bar{display:flex;justify-content:space-between;align-items:center;font-weight:600;font-size:13px;margin-bottom:20px}
.stat{display:flex;gap:14px;align-items:center}.stat>svg{flex:none}
.stat b{display:block;font-size:21px;line-height:1.2;letter-spacing:-.01em}.stat span{font-size:13px;display:block;margin-top:3px}
.body{padding:16px 18px 0;flex:1}
.body h3{font-size:14px;margin-bottom:8px}
.item{display:flex;gap:10px;padding:8px 0;align-items:flex-start}.item+.item{border-top:1px solid var(--line)}
.item svg{flex:none;margin-top:1px}.item div{flex:1}.item small{display:block;color:var(--muted);font-size:12.5px}
.link{color:var(--ok);font-weight:600;font-size:13px}
ol{padding-left:20px}ol li{padding:5px 0 5px 4px}ol li::marker{font-weight:700}
.btn{height:40px;border-radius:8px;display:flex;align-items:center;justify-content:center;font-weight:600;background:var(--ok);color:#fff;margin:0 18px 10px}
.btn.sec{background:#fff;color:var(--ink);border:1px solid oklch(.8 .01 170)}.bad .btn.main{background:var(--bad)}
.btn.off{background:var(--surface);color:var(--muted)}
.foot{border-top:1px solid var(--line);padding:11px 18px;display:flex;justify-content:space-between;align-items:center;font-size:13px}
.sw{width:34px;height:20px;border-radius:10px;background:var(--ok);position:relative}.sw:after{content:"";position:absolute;right:2px;top:2px;width:16px;height:16px;border-radius:50%;background:#fff}
.track{height:4px;border-radius:2px;background:oklch(.87 .01 170);margin-top:18px}.track i{display:block;width:45%;height:100%;border-radius:2px;background:var(--ok)}
.dim{color:var(--muted)}
.desk{height:660px;border-radius:12px;position:relative;overflow:hidden;flex:1}
.win{background:oklch(.55 .055 235)}.mac{background:oklch(.62 .06 165)}
.desk .panel{position:absolute;right:16px}.win .panel{bottom:60px}.mac .panel{top:40px;right:120px}
.task{position:absolute;bottom:0;left:0;right:0;height:48px;background:oklch(.95 .006 235);display:flex;justify-content:flex-end;align-items:center;gap:14px;padding:0 16px;font-size:12px;text-align:right;line-height:1.3}
.menu{position:absolute;top:0;left:0;right:0;height:28px;background:oklch(.95 .01 165);display:flex;justify-content:flex-end;align-items:center;gap:16px;padding:0 16px;font-size:13px}
.hit{background:oklch(.85 .012 200);border-radius:5px;padding:4px 7px;display:flex}
.term{flex:1;border-radius:10px;overflow:hidden;background:oklch(.19 0 0);color:oklch(.9 0 0);box-shadow:0 14px 36px oklch(0 0 0/.22)}
.tb{background:oklch(.28 0 0);height:32px;display:flex;align-items:center;justify-content:center;font-size:13px;color:oklch(.8 0 0);position:relative}
.tb i{position:absolute;left:14px;width:12px;height:12px;border-radius:50%;background:oklch(.67 .19 25);box-shadow:20px 0 oklch(.82 .15 85),40px 0 oklch(.74 .18 145)}
pre{font:14px/1.6 Menlo,Consolas,monospace;padding:20px 24px 24px;white-space:pre}
.g{color:oklch(.79 .15 155)}.y{color:oklch(.85 .14 85)}.r{color:oklch(.74 .16 25)}.d{color:oklch(.68 0 0)}.w{font-weight:700;color:#fff}
.bg,.br{display:inline-block;font-weight:700;padding:7px 14px;width:100%}.bg{background:oklch(.79 .15 155);color:oklch(.2 .04 155)}.br{background:var(--bad);color:#fff}
'''
def icon(kind, size=20, col='currentColor', cut='#fff'):
    base = {'ok':'<circle cx="12" cy="12" r="11"/>','warn':'<path d="M12 1.5 23.3 21.5H.7Z" stroke-linejoin="round"/>','bad':'<path d="M7.4 1h9.2L23 7.4v9.2L16.6 23H7.4L1 16.6V7.4Z"/>'}[kind]
    mark = {'ok':'M7 12.4l3.4 3.4L17 9','warn':'M12 8.5v6M12 17.8v.2','bad':'M8 8l8 8M16 8l-8 8'}[kind]
    return f'<svg width="{size}" height="{size}" viewBox="0 0 24 24"><g fill="{col}">{base}</g><path d="{mark}" fill="none" stroke="{cut}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg>'
GEAR='<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M4 7h9M19 7h1M4 17h1M11 17h9"/><circle cx="16" cy="7" r="3"/><circle cx="8" cy="17" r="3"/></svg>'
WIFI='<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M2 9a15 15 0 0 1 20 0M6 13.5a9 9 0 0 1 12 0M10 18a3 3 0 0 1 4 0"/></svg>'
def tray(c='var(--ok)'): return f'<svg width="17" height="17" viewBox="0 0 24 24"><path d="M12 1l9 3.5v7c0 5.5-4 9.500-9 11.500-5-2-9-6-9-11.500v-7Z" fill="{c}"/><path d="M7.500 12l3.200 3.200 6-6.400" fill="none" stroke="#fff" stroke-width="2.400" stroke-linecap="round" stroke-linejoin="round"/></svg>'
FOOT='<div class="foot"><span>Check automatically</span><span class="sw"></span></div>'
def top(k,t,s,extra=''):
    ic={'ok':icon('ok',44,'#fff','var(--ok)'),'warn':icon('warn',44,'var(--warn-ink)','var(--warn)'),'bad':icon('bad',44,'#fff','var(--bad)'),
    'busy':'<svg width="44" height="44" viewBox="0 0 44 44" fill="none" stroke-width="5"><circle cx="22" cy="22" r="18" stroke="oklch(.87 .01 170)"/><path d="M22 4a18 18 0 0 1 18 18" stroke="var(--ok)" stroke-linecap="round"/></svg>'}[k]
    return f'<div class="top"><div class="bar"><span>wificheck</span>{GEAR}</div><div class="stat">{ic}<div><b>{t}</b><span>{s}</span></div></div>{extra}</div>'
def item(k,t,s='',link=''):
    ic={'ok':icon('ok',18,'var(--ok)'),'warn':icon('warn',18,'oklch(.72 .15 75)','var(--warn-ink)'),'wait':'<svg width="18" height="18" viewBox="0 0 24 24"><circle cx="12" cy="12" r="10" fill="none" stroke="oklch(.8 .01 170)" stroke-width="2"/></svg>'}[k]
    return f'<div class="item">{ic}<div>{t}'+(f'<small>{s}</small>' if s else '')+'</div>'+(f'<span class="link">{link}</span>' if link else '')+'</div>'
OK=f'''<div class="panel">{top('ok','No problems found','You can use this Wi-Fi')}<div class="body">{item('ok','Websites lead to the real servers')}{item('ok','Secure connections look normal')}{item('ok','No sign of a fake router')}{item('warn','Your firewall is off','A tip for this computer, not the Wi-Fi','Turn on')}<div class="item"><div class="link">Details for IT</div><span class="dim">Checked 2 min ago</span></div><p class="dim" style="margin-top:10px">Never click past a security warning, on any Wi-Fi. This check can’t catch everything.</p></div><div class="btn">Check now</div>{FOOT}</div>'''
WARN=f'''<div class="panel warn">{top('warn','Be careful','Something changed on this Wi-Fi')}<div class="body"><h3>This Wi-Fi’s settings changed since your last check</h3><p>That’s normal if you turned a VPN on or off, or someone updated the router.</p><h3 style="margin-top:16px">If nobody expected it</h3><ol><li>Use your phone’s hotspot</li><li>Tell IT</li></ol><div class="link" style="margin-top:12px">Details for IT</div></div><div class="btn">Check again</div><div class="btn sec">I expected this change</div>{FOOT}</div>'''
BAD=f'''<div class="panel bad">{top('bad','Don’t use this Wi-Fi','Strong signs of tampering')}<div class="body"><h3>What to do</h3><ol><li><b>Disconnect now.</b> Use your phone’s hotspot instead.</li><li>Don’t sign in to anything here.</li><li>Send the details to IT.</li><li>If you clicked past a security warning here, tell IT that too.</li></ol><div class="link" style="margin-top:12px;color:var(--bad)">Copy details for IT</div></div><div class="btn main">Open Wi-Fi settings</div><div class="btn sec">Check again</div>{FOOT}</div>'''
BUSY=f'''<div class="panel busy">{top('busy','Checking this Wi-Fi','Usually 10 to 30 seconds','<div class="track"><i></i></div>')}<div class="body">{item('ok','Websites lead to the real servers')}{item('ok','Secure connections look normal')}{item('wait','<span class="dim">Looking for a fake router</span>')}{item('wait','<span class="dim">Comparing with your last check</span>')}<p class="dim" style="margin-top:14px">Wait for the result before you sign in to anything.</p></div><div class="btn off">Checking…</div>{FOOT}</div>'''
def col(c,p): return f'<div><div class="cap">{c}</div>{p}</div>'
def page(name,body,w): (HERE/f'{name}.html').write_text(f'<!doctype html><html lang="en"><meta charset="utf-8"><title>wificheck {name}</title><style>{CSS}body{{width:{w}px}}</style>{body}</html>')
page('panel',f'''<h1>wificheck in the taskbar</h1><p class="lead">Click the icon and this panel opens. The color and the first line give the answer.</p><div class="row">{col('Checking',BUSY)}{col('Safe result',OK)}{col('Unusual',WARN)}{col('Dangerous',BAD)}</div>
<div class="row" style="margin-top:44px"><div style="flex:1"><div class="cap">On Windows, above the taskbar</div><div class="desk win">{OK}<div class="task"><span>⌃</span><span class="hit">{tray()}</span>{WIFI}<span>4:58 PM<br>12/26/2026</span></div></div></div><div style="flex:1"><div class="cap">On Mac, below the menu bar</div><div class="desk mac">{BAD}<div class="menu"><span class="hit" style="margin-right:auto;margin-left:calc(100% - 290px)">{icon('bad',17,'var(--bad)')}</span>{WIFI}<span>Sat Dec 26 &nbsp;4:58 PM</span></div></div></div></div>''',1540)
def term(body): return f'<div class="term"><div class="tb"><i></i>Terminal</div><pre>{body}</pre></div>'
g='<span class="g">✓</span>'; d=lambda s:f'<span class="d">{s}</span>'; w=lambda s:f'<span class="w">{s}</span>'
T1=f'''{d('$')} {w('wificheck')}

<span class="bg">✓  OK - NO PROBLEMS FOUND</span>

You can use this Wi-Fi.
Never click past a security warning, on any Wi-Fi.

{w('Checks')}
  {g} Websites          lead to the real servers {d('(40 tested)')}
  {g} Secure traffic    no sign of inspection
  {g} Secure pages      sites use https {d('(4 tested)')}
  {g} Router            no sign of a fake one
  {g} DNS               same as last time {d('192.168.1.1')}
  {g} Wi-Fi             encrypted {d('WPA2')}

{w('Tip')}
  <span class="y">!</span> Your Mac's firewall is off. Turn it on in
    System Settings &gt; Network &gt; Firewall.

{d("This catches common problems. It can't prove that")}
{d('a network is safe.')}'''
T2=f'''{d('$')} {w('wificheck')}

<span class="br">✗  DO NOT USE THIS WI-FI</span>

{w('What to do')}
  1. {w('Disconnect now.')} Use your phone's hotspot instead.
  2. Don't sign in to anything here.
  3. Tell IT and send them a photo of this window.
  4. If you clicked past a security warning here,
     tell IT that too.

{w('Checks')}
  <span class="r">✗ Websites          sent to a server that isn't real</span>
  {g} Secure traffic    no sign of inspection
  {g} Secure pages      sites use https {d('(4 tested)')}
  {g} Router            no sign of a fake one

{w('Details for IT')}
  DNS server        203.0.113.53
  Site              login.example.com
  Sent to           198.51.100.7
  Problem           certificate isn't valid for this site'''
page('terminal',f'''<h1>wificheck in the terminal</h1><p class="lead">Same answers as the panel, with the technical details underneath.</p><div class="row" style="align-items:stretch">{term(T1)}{term(T2)}</div>''',1320)
