# Симуляторға арналған жалған Mi Box
import asyncio, subprocess, sys
from aiohttp import web
H = 'synaq/'
def log(*a): print(*a, flush=True)
async def ws(r):
    w = web.WebSocketResponse(); await w.prepare(r)
    async for m in w:
        log('WS', m.data)
        if m.data.startswith('auth '):
            if m.data != 'auth 123456': await w.send_str('auth|bad'); break
            await w.send_str('auth|ok|t'); await w.send_str('name|MIBOX4'); await w.send_str('state|1|ready')
            await w.send_str('apps|a.b\tYouTube\n')
        elif m.data == 'hb': await w.send_str('hb')
    return w
app = web.Application()
app.add_routes([web.get('/ping', lambda r: (log('PING', r.host), web.Response(text='abcdef12|MIBOX4'))[1]), web.get('/ws', ws),
    web.get('/', lambda r: (log('PAGE', r.query_string, r.headers.get('User-Agent')), web.FileResponse(H + 'index.html'))[1]),
    web.get('/icon.png', lambda r: web.FileResponse(H + 'icon.png'))])
web.run_app(app, port=8765, print=None)
