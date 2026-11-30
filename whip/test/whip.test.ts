// claude plugin test whip: the mod against the engine, with whip.json and usage.json in memory.
import { expect, mock, test } from 'claude-code/testing'

const DIR = 'C:/Users/u/.claude/usage-tray'
const NOW_MS = 1_800_000_000_000
const usage = (pct: number) => JSON.stringify({ rate_limits: { five_hour: { used_percentage: pct, resets_at: NOW_MS / 1000 + 3600 } } })

function world(on: Parameters<Parameters<typeof test>[1]>[1], files: Record<string, string>, env: Record<string, string> = {}) {
  mock.env(on, { USERPROFILE: 'C:\\Users\\u', ...env })
  mock.clock(on, { now: NOW_MS })
  on('fs.read', (_, e) => {
    const text = files[(e as { path: string }).path.replace(/\\/g, '/')]
    if (text === undefined) throw new Error('ENOENT')
    return { value: text }
  })
  on('tool.call', () => ({ result: {} }))
  on('prompt.submit', (_, e) => ({ text: e.text, context: e.context }))
}

const ON = JSON.stringify({ enabled: true, threshold: 85, agents: ['codex'] })

test('past the threshold: Edit is denied and git passes', async ($, on) => {
  world(on, { [`${DIR}/whip.json`]: ON, [`${DIR}/usage.json`]: usage(90) })
  const edit = await $.tool.call({ tool: 'Edit', file_path: 'a.ts', old_string: 'a', new_string: 'b' })
  // The test's own $.tool.call gets a plugin's deny as { deny } (a session's model reads it as the error text).
  expect(String(edit.deny)).toMatch(/Maxx Whip is on \(plan at 90%\).*whip-run\.sh/)
  const npm = await $.tool.call({ tool: 'Bash', command: 'npm test' })
  expect(npm.deny).toBeDefined()
  const agent = await $.tool.call({ tool: 'Agent', description: 'x', prompt: 'x' })
  expect(agent.deny).toBeDefined()
  const git = await $.tool.call({ tool: 'Bash', command: 'git diff --stat' })
  expect(git.deny).toBeUndefined()
  const read = await $.tool.call({ tool: 'Read', file_path: 'a.ts' })
  expect(read.deny).toBeUndefined()
})

test('past the threshold: each prompt carries the director note', async ($, on) => {
  world(on, { [`${DIR}/whip.json`]: ON, [`${DIR}/usage.json`]: usage(90) })
  const sent = await $.prompt.submit({ text: 'arregla el login' })
  expect((sent as { context?: string[] }).context?.join('\n') ?? '').toMatch(/\[Maxx Whip\].*90%.*whip-run\.sh/s)
})

test('under the threshold: nothing changes', async ($, on) => {
  world(on, { [`${DIR}/whip.json`]: ON, [`${DIR}/usage.json`]: usage(50) })
  const edit = await $.tool.call({ tool: 'Edit', file_path: 'a.ts', old_string: 'a', new_string: 'b' })
  expect(edit.deny).toBeUndefined()
  const sent = await $.prompt.submit({ text: 'hola' })
  expect((sent as { context?: string[] }).context ?? []).toEqual([])
})

test('no whip.json at all: nothing changes', async ($, on) => {
  world(on, {})
  const write = await $.tool.call({ tool: 'Write', file_path: 'a.ts', content: 'x' })
  expect(write.deny).toBeUndefined()
})

test('under the threshold but on pace to hit the limit, its switch off: nothing changes', async ($, on) => {
  const forecast = JSON.stringify({ projectedPercent: 130, limitAt: '15:40', at: NOW_MS / 1000 - 60 })
  world(on, { [`${DIR}/whip.json`]: ON, [`${DIR}/usage.json`]: usage(62), [`${DIR}/whip-forecast.json`]: forecast })
  const edit = await $.tool.call({ tool: 'Edit', file_path: 'a.ts', old_string: 'a', new_string: 'b' })
  expect(edit.deny).toBeUndefined()
})

test('under the threshold but on pace to hit the limit, its switch on: on, and it says when', async ($, on) => {
  const forecast = JSON.stringify({ projectedPercent: 130, limitAt: '15:40', at: NOW_MS / 1000 - 60 })
  world(on, { [`${DIR}/whip.json`]: JSON.stringify({ enabled: true, threshold: 85, agents: ['codex'], forecast: true }), [`${DIR}/usage.json`]: usage(62), [`${DIR}/whip-forecast.json`]: forecast })
  const edit = await $.tool.call({ tool: 'Edit', file_path: 'a.ts', old_string: 'a', new_string: 'b' })
  expect(String(edit.deny)).toMatch(/plan at 62%, on pace to hit the limit at 15:40/)
})

test('an IT policy that turns it off: nothing is blocked, whatever whip.json says', async ($, on) => {
  world(on, { [`${DIR}/whip.json`]: ON, [`${DIR}/usage.json`]: usage(99), ['C:/ProgramData/ClaudeMaxxing/policy.json']: '{"disabled":["whip"]}' },
    { ProgramData: 'C:\\ProgramData' })
  const edit = await $.tool.call({ tool: 'Edit', file_path: 'a.ts', old_string: 'a', new_string: 'b' })
  expect(edit.deny).toBeUndefined()
})

// /codexwhip and /agywhip: director mode for this session, with the tray's switch off and the plan nearly unused.
function commands(on: Parameters<Parameters<typeof test>[1]>[1]) {
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('command.register', (_, e) => ({ value: { command: (e as { name: string }).name } }))
}

test('/codexwhip: on for this session whatever the plan use, with codex alone; off turns it off', async ($, on) => {
  world(on, { [`${DIR}/usage.json`]: usage(10) })
  commands(on)
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
  const ran = await $.command.run({ command: 'codexwhip' })
  expect(String(ran.text)).toMatch(/director mode with codex/)
  const edit = await $.tool.call({ tool: 'Edit', file_path: 'a.ts', old_string: 'a', new_string: 'b' })
  expect(String(edit.deny)).toMatch(/director mode for this session, plan at 10%/)
  expect((await $.tool.call({ tool: 'Bash', command: 'agy -p x' })).deny).toBeDefined()
  expect((await $.tool.call({ tool: 'Bash', command: 'codex exec x' })).deny).toBeUndefined()
  const sent = await $.prompt.submit({ text: 'arregla el login' })
  expect((sent as { context?: string[] }).context?.join('\n') ?? '').toMatch(/\[Maxx Whip\] The user put this session in director mode.*Agents on: codex\./s)
  await $.command.run({ command: 'codexwhip', args: 'off' })
  expect((await $.tool.call({ tool: 'Write', file_path: 'a.ts', content: 'x' })).deny).toBeUndefined()
})

test('/agywhip: agy is the agent', async ($, on) => {
  world(on, { [`${DIR}/whip.json`]: ON, [`${DIR}/usage.json`]: usage(10) })
  commands(on)
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
  await $.command.run({ command: 'agywhip' })
  expect((await $.tool.call({ tool: 'Bash', command: 'agy -p x' })).deny).toBeUndefined()
  expect((await $.tool.call({ tool: 'Bash', command: 'codex exec x' })).deny).toBeDefined()
  await $.command.run({ command: 'agywhip', args: 'off' })
})

test('/codexwhip under an IT policy that turns the whip off: refused, nothing blocked', async ($, on) => {
  world(on, { ['C:/ProgramData/ClaudeMaxxing/policy.json']: '{"disabled":["whip"]}' }, { ProgramData: 'C:\\ProgramData' })
  commands(on)
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
  expect(String((await $.command.run({ command: 'codexwhip' })).text)).toMatch(/company policy/)
  expect((await $.tool.call({ tool: 'Edit', file_path: 'a.ts', old_string: 'a', new_string: 'b' })).deny).toBeUndefined()
})
