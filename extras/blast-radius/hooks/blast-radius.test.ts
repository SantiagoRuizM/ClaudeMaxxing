// ClaudeMaxxing's Windows changes to Blast Radius: `claude plugin test extras/blast-radius`.
// A Windows session where `bash` and `sleep` are not on the PATH: both must come from Git Bash.
import { expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'

const GIT = 'C:/Program Files/Git'
const PANE = {
  plugin: 'blast-radius',
  component: 'Pane',
  requestId: 'blast-radius',
  surface: 'terminal',
  props: { title: 'Blast Radius', isFocused: true, bodyColumns: 100, placement: 'dock', scroll: { offset: 0, bodyRows: 20 }, view: {} },
} as const

function windows (on: On) {
  const clock = mock.clock(on, { now: 0 })
  mock.env(on, { OS: 'Windows_NT' })
  const runs: string[][] = []
  let slept = () => {}
  const sleeping = new Promise<void>((resolve) => { slept = resolve })
  const ok = (stdout: string) => ({ value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } })
  on('session.cwd', () => ({ value: 'C:\\Users\\ana\\proj' }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('ui.close', () => ({ value: undefined }))
  on('tool.call', () => ({ result: {} }))
  on('process.run', async ($, e) => {
    runs.push([...e.argv])
    if (e.argv[0] === 'git' && e.argv[1] === '--exec-path') return ok(`${GIT}/mingw64/libexec/git-core\n`)
    if (e.argv[0] === 'git' && e.argv[1] === 'status') return ok(' M src/app.ts\n')
    if (e.argv[0] === `${GIT}/usr/bin/sleep.exe`) {
      slept()
      await clock.sleep(250)
    }
    return ok('')
  })
  return { clock, runs, sleeping }
}

test('a PowerShell git reset --hard is held with Git Bash sleep, and Cancel refuses it', async ($, on) => {
  const w = windows(on)
  const call = $.tool.call({ tool: 'PowerShell', command: 'git reset --hard' })
  await w.sleeping
  const ui = await $.ui.mount(PANE)
  await ui.press({ key: 'cancel' })
  await w.clock.advance(250)
  const result = await call
  expect(JSON.stringify(result)).toMatch(/the user pressed Cancel/)
  expect(w.runs).toContainEqual([`${GIT}/usr/bin/sleep.exe`, '0.25'])
  expect(w.runs.some((argv) => argv[0] === 'sleep' || argv[0] === 'bash')).toBe(false)
})
