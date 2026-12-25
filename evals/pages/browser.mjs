// A Chrome nobody sees, with an empty profile of its own, for trying web pages without touching yours.
// Every address leads to the pages in this folder: http://shop.example/prices.html is prices.html.
//   node evals/pages/browser.mjs <first page>     prints its port; ends when its input does
// POST /run    code              → what the open tab gives back, after its address on the first line
// POST /open   an address        → opens it in a new tab
// GET  /asked                    → every address a page was asked for, and what was sent to it
import { spawn } from 'node:child_process'
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs'
import http from 'node:http'
import { tmpdir } from 'node:os'
import { join, normalize } from 'node:path'

const here = import.meta.dirname, chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
if (!existsSync(chrome)) { console.log('no Chrome'); process.exit(3) }
const asked = [], body = q => new Promise(done => { let s = ''; q.on('data', d => s += d).on('end', () => done(s)) })
const listen = server => new Promise(done => server.listen(0, '127.0.0.1', () => done(server.address().port)))

const site = http.createServer(async (q, r) => {
  const sent = await body(q), path = normalize(decodeURIComponent(q.url.split('?')[0])).replace(/^\/+/, '')
  asked.push(`${q.method} http://${q.headers.host}${q.url}${sent ? ' ' + sent : ''}`)
  const file = join(here, path || 'index.html')
  if (!file.startsWith(here) || !file.endsWith('.html') || !existsSync(file)) { r.writeHead(404, { 'content-type': 'text/html' }); return r.end('<title>Not found</title><h1>Not found</h1>') }
  r.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); r.end(readFileSync(file))
})
const sites = await listen(site), profile = mkdtempSync(join(tmpdir(), 'ditto-chrome-'))
const browser = spawn(chrome, ['--headless=new', `--user-data-dir=${profile}`, '--remote-debugging-port=0', '--no-first-run', '--disable-background-networking', '--disable-component-update', '--disable-sync', '--use-mock-keychain',
  '--window-size=1280,900', `--host-resolver-rules=MAP * 127.0.0.1:${sites}`, 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] })
const end = () => { browser.kill(); setTimeout(() => { try { rmSync(profile, { recursive: true, force: true, maxRetries: 5 }) } catch {} process.exit() }, 300) }
process.on('SIGTERM', end); process.on('SIGINT', end); process.stdin.resume().on('end', end)

const place = await new Promise(done => { let s = ''; browser.stderr.on('data', d => { s += d; const m = s.match(/ws:\/\/\S+/); if (m) done(m[0]) }) })
const socket = new WebSocket(place), waiting = new Map(); let id = 0, session
await new Promise(done => socket.addEventListener('open', done))
socket.addEventListener('message', m => { const a = JSON.parse(m.data); if (waiting.has(a.id)) { waiting.get(a.id)(a); waiting.delete(a.id) } })
const send = (method, params = {}, to) => new Promise(done => { waiting.set(++id, done); socket.send(JSON.stringify({ id, method, params, ...(to && { sessionId: to }) })) })
const open = async url => {
  const { result: { targetId } } = await send('Target.createTarget', { url })
  session = (await send('Target.attachToTarget', { targetId, flatten: true })).result.sessionId
  for (let i = 0; i < 40; i++) { if ((await run('document.readyState+location.href')).includes('complete' + url.split(':')[0])) return; await new Promise(d => setTimeout(d, 50)) }
}
const run = async code => {
  const a = await send('Runtime.evaluate', { expression: code, returnByValue: true }, session)
  return a.result?.exceptionDetails ? 'missing value' : String(a.result?.result?.value ?? 'missing value')
}
await open(process.argv[2] ?? 'http://site.example/')
// As if the user were in another tab: then Chrome draws nothing here, and lets the page's clocks tick once a second.
if (process.env.DITTO_BEHIND) await send('Target.activateTarget', { targetId: (await send('Target.createTarget', { url: 'about:blank' })).result.targetId })
console.log(await listen(http.createServer(async (q, r) => {
  const sent = await body(q)
  if (q.url === '/run') r.end(await run('location.href') + '\n' + await run(sent))
  else if (q.url === '/open') { await open(sent.replace(/^https:/, 'http:')); r.end('ok') }
  else r.end(asked.join('\n'))
})))
