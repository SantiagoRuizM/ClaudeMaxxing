# Extras de Anthropic (`lib/anthropic.ps1`, `lib/hubanthropic.ps1`, `extras\`)

- Un interruptor por plugin; `lib/maxx-worker.ps1` (`plugin-on`/`plugin-off`) lo instala para el usuario y lo activa o desactiva con `claude plugin`.
- `extras\` = marketplace local `maxx-extras`, leído de la carpeta instalada (sin copia en caché: basta `install.ps1`): tres mods de anthropics/claude-code-playground (Apache-2.0, `extras\LICENSE`) y el plugin `prompt-tutorial`. Mod nueva → `marketplace.json`, `$script:AnthropicAddOns` y, archivo a archivo, `$RuntimeFiles`.
- Blast Radius adaptado a Windows: `bash` y `sleep` de Git Bash (no el `bash` de WSL de System32); vigila también la herramienta PowerShell. Prueba: `claude plugin test extras/blast-radius`.
- Tutorial de prompts sin licencia: el curso se descarga en cada PC (`Install-PromptTutorialCourse`, commit fijo) a `~/.claude/usage-tray/prompt-tutorial`, nunca al repo. Ejercicios: `bin\complete.sh` (`claude -p` con Haiku, sin herramientas ni ajustes del usuario).
- Telegram y Discord = módulo `channels` (apagado por defecto en Empresa).
