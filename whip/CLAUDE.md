# Maxx Whip (`whip\`, `lib/whip.ps1`)

- Plugin con mod. La bandeja guarda interruptor, umbral, agentes y pronóstico en `~/.claude/usage-tray/whip.json`.
- Plan ≥ umbral (`usage.json`), o camino de agotarse con el pronóstico activado (`whip-forecast.json`) → el mod bloquea Edit/Write/subagentes/PowerShell y Bash salvo git, lectura, agentes y revisión, y añade una nota a cada prompt.
- `/codexwhip` y `/agywhip <tarea>`: ese modo solo en esa sesión, con cualquier % y aunque la bandeja lo tenga apagado; `off` lo quita.
- Ciclo: el agente programa (`whip\bin\whip-run.sh`, `--resume` retoma su conversación) → Claude revisa git y tests (`whip\bin\whip-check.sh`) → le devuelve lo que falle. Agentes: Codex, Antigravity (`agy`), OpenCode, Copilot.
- La política de empresa lo apaga con `whip` en `disabled`.
- Pruebas: `node --test whip\test\rules.test.mjs` y `claude plugin test whip`.
