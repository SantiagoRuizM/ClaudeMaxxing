// Maxx Whip (ClaudeMaxxing): when the plan runs low, the session only reads, plans and runs other agents.
// Off, or under its threshold, every hook just passes through, unless /codexwhip or /agywhip put this session in it. The settings come from the tray's whip.json, the
// plan use from the statusline's usage.json and the window's forecast from the tray's whip-forecast.json, all read
// on each event (small files, read in process).
import type { EngineInterface, Register } from 'claude-code'
import { allowedCommand, blockedTool, contextText, denyText, enabledAgents, forecastHit, isActive, parseJson, policyAllows, usagePercent } from './rules'
import type { Forecast, Policy, Settings, Usage } from './rules'

// limitAt: set only when the forecast, not the threshold, is what turned it on. forced: /codexwhip or /agywhip did.
type State = { active: boolean; percent: number; threshold: number; agents: string[]; runner: string; limitAt?: string; forced: boolean }

// /codexwhip and /agywhip: director mode with that agent for this session, whatever the plan use or the tray's switch.
const COMMANDS: Record<string, string> = { codexwhip: 'codex', agywhip: 'agy' }
// shortcut: each session is its own process, so a module variable is per session; a hot reload of the mod
// (claude --plugin-dir) forgets it, upgrade to $.state with a types contract if that matters.
let director = ''

async function policyOf($: EngineInterface): Promise<Policy | undefined> {
  const programData = ((await $.env.get('ProgramData')) ?? (await $.env.get('PROGRAMDATA')) ?? '').replace(/\\/g, '/')
  return programData ? parseJson<Policy>(await $.fs.read(`${programData}/ClaudeMaxxing/policy.json`).catch(() => undefined)) : undefined
}

async function stateOf($: EngineInterface): Promise<State> {
  const home = ((await $.env.get('USERPROFILE')) ?? (await $.env.get('HOME')) ?? '').replace(/\\/g, '/')
  const dir = `${home}/.claude/usage-tray`
  const read = (name: string) => $.fs.read(`${dir}/${name}`).catch(() => undefined)
  const settings = parseJson<Settings>(await read('whip.json'))
  const nowSec = (await $.clock.now()) / 1000
  const percent = Math.round(usagePercent(parseJson<Usage>(await read('usage.json')), nowSec))
  const threshold = settings?.threshold ?? 85
  const forecast = parseJson<Forecast>(await read('whip-forecast.json'))
  const hit = forecastHit(forecast, percent, nowSec)
  return {
    active: policyAllows(await policyOf($)) && (director !== '' || isActive(settings, percent, hit)),
    percent,
    threshold,
    agents: director ? [director] : enabledAgents(settings),
    runner: `${$.plugin.root.replace(/\\/g, '/')}/bin/whip-run.sh`,
    limitAt: !director && hit && percent < threshold ? forecast?.limitAt || undefined : undefined,
    forced: director !== '',
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    director = '' // a /clear starts a new session in this same process
    for (const [name, agent] of Object.entries(COMMANDS)) {
      await $.command.register({ name, argumentHint: '<task> | off',
        description: `Maxx Whip: ${agent} writes the code, Claude only directs and reviews (this session, any plan use)` })
    }
    return next(e)
  }).catch(($, e, next) => next(e))

  for (const [name, agent] of Object.entries(COMMANDS)) {
    on('command.run', { command: name }, async ($, e) => {
      if (!policyAllows(await policyOf($))) return { text: 'Maxx Whip is turned off by your company policy.' }
      const task = (e.args ?? '').trim()
      if (task.toLowerCase() === 'off') {
        director = ''
        return { text: 'Maxx Whip: director mode off for this session.' }
      }
      director = agent
      // The task becomes its own prompt once the session is idle; prompt.submit below attaches the director note.
      if (task) void $.prompt.submit({ text: task }).catch(() => undefined)
      return { text: `Maxx Whip: director mode with ${agent} for this session${task ? '' : '; write the task'}. /${name} off to leave.` }
    })
  }

  on('prompt.submit', async ($, e, next) => {
    const s = await stateOf($)
    if (!s.active) return next(e)
    return next({ ...e, context: [...(e.context ?? []), contextText(s.percent, s.threshold, s.runner, s.agents, s.limitAt, s.forced)] })
  }).catch(($, e, next) => next(e))

  on('tool.call', async ($, e, next) => {
    const isShell = e.tool === 'Bash'
    if (!isShell && !blockedTool(e.tool)) return next(e)
    const s = await stateOf($)
    if (!s.active) return next(e)
    const bin = s.runner.slice(0, s.runner.lastIndexOf('/'))
    if (isShell && allowedCommand(String((e as { command?: unknown }).command ?? ''), s.agents, bin)) return next(e)
    return { deny: denyText(s.percent, s.runner, s.agents, s.limitAt, s.forced) }
    // A broken guard fails open: it must never stop the session's work.
  }).catch(($, e, next) => next(e))
}
