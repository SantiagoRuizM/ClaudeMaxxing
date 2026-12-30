# ClaudeMaxxing

Bandeja de Windows con el uso del plan, sesiones de Claude Code desde el menú del Explorador (mitades de pantalla), voz por sesión (`voice/`), Maxx Whisper (copiloto de llamadas: `whisper.ps1`, `lib/whisper*`). Ver `README.md`, `voice/README.md`. Cada carpeta con reglas propias tiene su `CLAUDE.md` (`whip\`, `peek\`, `pdf\`, `harness\`, `menu\`, `extras\`): léelo antes de tocar ese módulo, también desde su parte en `lib/`.

## Reglas
- Repo = solo instalador. Corre la copia de `%LOCALAPPDATA%\ClaudeMaxxing`; extensión del menú en `%LOCALAPPDATA%\ClaudeCodeMenu`. Tras editar: `install.ps1`, si no, no se ve. Nada instalado apunta al repo (lo comprueba `test\run-tests.ps1`).
- Archivo nuevo que se instala → `lib/installer.ps1` (`$RuntimeFiles` o dentro de `$RuntimeDirs`). Plugins: archivo a archivo en `$RuntimeFiles` (tests, READMEs con rutas `C:\Users\...` y `CLAUDE.md` no se instalan).
- Lo propio de cada PC → `voice\config.local.json` de la instalación, nunca `voice/config.json` del repo.
- Repo **público**: nada real (correos, rutas de este PC, URLs de producción, claves); ejemplos con datos inventados. Terceros AGPL o sin licencia: se descargan en cada PC, nunca al repo.
- `.ps1` en **ASCII** (PS 5.1 lee sin BOM como ANSI). Tildes: `\u00e1` + `Tx` (`lib/common.ps1`) o vía JSON/archivos UTF-8. Las herramientas convierten esos escapes en el carácter al escribir: revisa que el archivo siga ASCII.
- `lib/common.ps1` y `voice/hooks/common.ps1` repiten nombres (`Read-JsonFile`, `Write-JsonFile`, `$Utf8`...): nunca en el mismo ámbito; desde la bandeja, voz dentro de `& { . ... }` u otro proceso. PS no distingue mayúsculas: no reuses globales de voz (`$MuteFile`, `$StateDir`, `$Root`, `$LogFile`...) como locales.
- Hooks: stdout solo su JSON (en `UserPromptSubmit` iría al prompt), no ASCII escapado (`Write-HookOutput`), siempre salen con 0.
- No renombrar heredados: `ClaudeTrayWin`, mutex `Local\ClaudeTray*`, marcadores `# >>> ClaudeTray` de la statusline, `HKCU\Software\ClaudeCodeMenu`, paquete `ClaudeCode.ContextMenu`.
- Módulo que la política puede apagar: `Test-ModuleAllowed`/`Test-HubModule` en cada entrada (menú de la bandeja, sección, arranque, lanzador), no solo en la UI.
- Versiones y releases: `VERSIONING.md`.

## Idiomas (`lib/lang/<código>.json`, README > Development)
- El texto del código es español; cada catálogo lo traduce. Texto nuevo de UI → también en `lib/lang/en.json` (clave = el español decodificado).
- Literal directo a `Draw-Text`, `Draw-HubCaption`, `Draw-PillButton`, tooltips…: se traduce solo. Trozo concatenado: `L '...'` (`Tx` si lleva escapes). Frase con datos: `(L 'texto {0}') -f $x`. Lo guardado para dibujar luego (secciones, menús): `Ux` (solo decodifica), así el cambio de idioma se ve al momento. Prompts para Claude: sin traducir.

## Plugins (Peek, Tema, Maxx Whip, PDF)
- Cargados en cada sesión por `CLAUDE_CODE_PLUGIN_DIRS` en el `env` de `~/.claude/settings.json` (`Install-PeekSettings`, edita el archivo como texto). Tras cambiar un mod: `claude plugin validate <dir>`; en vivo: `claude --plugin-dir <dir>` (recarga al guardar).
- **Tema** (`theme\`, se instala la carpeta entera): sin código, `themes\light.json`/`dark.json`. Recolorea `userMessageBackground` (la barra fija arriba con la pregunta en curso y cada prompt del historial; una línea, solo colores). Ajuste documentado, sobrevive a las actualizaciones. `Install-ThemeSettings` pone `"theme": "custom:maxx-theme:light|dark"` según el tema integrado que hubiera y respeta un tema personalizado; `Uninstall-ThemeSettings` lo devuelve. Claves válidas: las del tema integrado (`rgb(r,g,b)`, `#hex`, `ansi:*`).

## Catálogo Skills y MCP (`lib/catalog.ps1`, `catalog\`)
- Skills de terceros copiadas por `tools\vendor-catalog.ps1` (herramienta de mantenimiento, no se instala) a commits fijos, solo texto, ningún script; listadas en `catalog\index.json`. MCP en `catalog\mcp.json`. Todo apagado hasta activarlo.

## Celular (`lib/mobile.ps1`, `lib/mobile.cs`, `lib/hubmobile.ps1`, app Flutter en `mobile\`)
- La bandeja sirve HTTPS (puerto 47830, certificado autofirmado que fija el QR); la app dibuja las secciones que el PC describe como items (`Get-MobileSection`). Una acción = scriptblock registrado al describirla; el celular solo manda su id. Texto nuevo: `L`/`Tx` y `en.json`, como en la ventana.
- App: `link.dart` (`PcLink`) es lo único que sondea al PC y decide la fase de la conexión (`linkPhase`, `logic.dart`); las pantallas solo lo escuchan. Piezas visuales en `ui.dart`. Sección nueva del PC → su sitio e icono en `_places` (`pc_tab.dart`); sin ellos sale al final de Trabajo con un icono genérico.
- El celular y el PC se actualizan por separado: ids, rutas y campos no cambian de significado; lo nuevo es un campo más que el otro lado puede no tener.
- Capturas de todos los estados con un PC inventado (`test\fake_pc.dart`): `test\shots_test.dart` (cómo, en su cabecera); míralas antes de dar por bueno un cambio visual.
- Escribir a una sesión: buzón entre sesiones de Claude Code (pipe y token que guarda `voice\hooks\on-start.ps1` en `mobile\inbox`).
- El APK no va al repo: `release.yml` lo firma y lo publica en GitHub Releases con el tag.

## Voz a texto (`lib/asr.cs`, `asr\`)
- TinyASR (Telegram) corre dentro del proceso: bandeja (dictado del celular, `lib/mobiledictate.ps1`; grabaciones y adjuntos, `Start-AudioTranscript`) y `whisper.ps1`. `asr.cs` y `whisper.cs` se compilan juntos (`Import-WhisperNative`). Una sesión = un idioma: con otro no escribe nada, por eso `LocalStream` detecta y reabre.
- `asr\tinyasr.dll` sale de `tools\build-tinyasr.ps1` (commit fijo + `tinyasr.patch`, que arregla los términos fuera del inglés); no se edita a mano. Los modelos se descargan en `~/.claude/usage-tray/asr`, con hash en `asr.cs`.
- Si TinyASR falla, nunca se pasa solo al servicio de Claude: ese manda el audio fuera.

## Edición Empresa (`lib/business.ps1`, `lib/hubbusiness.ps1`)
- `install.ps1 -Business | -Personal` → `~/.claude/usage-tray/edition.json`; la política de TI (`%ProgramData%\ClaudeMaxxing\policy.json`) manda y fuerza la edición. `business\policy.example.json` es público: sin datos reales.
- Vista previa: `tray.ps1 -RenderHubTo x.png -HubSection business` (o `home-business`).

## Otros PCs (`lib/bridge*.ps1`, `lib/bridgegate.cs`, debates en `lib/debate*.ps1`)
- `sshd` corre como el usuario, lanzado por la bandeja (sin servicio); la bandeja instalada lo para al salir, y `Stop-RecordedTray` también.
- Rutas que leen los clientes `ssh`: `~/...` (`Format-SshClientPath`); el `ssh` de Git (el de Claude Code) toma `C:/...` en `Include` como relativo a `~/.ssh`.
- Este `sshd` no pasa más de 4 KB de stdin a un comando forzado (se cuelga): los mensajes de debate van en base64 dentro del comando (`cmx-debate <id> <mensaje> <base64>`, máx. 16 KB).

## Pruebas
Las de cada plugin, Ambientes y Extras están en su `CLAUDE.md`.

| Qué | Comando | CI |
|---|---|---|
| Bandeja, huecos, instalador, paquete del menú, `.ps1` ASCII y que parseen; Maxx Judge (`lib/judge*.ps1`, `lib/hubplan.ps1`) con `claude`/`python3` falsos (`test\fakes`: veredicto, permiso denegado, error, caída, cuelgue) | `powershell -NoProfile -ExecutionPolicy Bypass -File test\run-tests.ps1` | sí |
| Voz (sin audio) | `powershell -NoProfile -ExecutionPolicy Bypass -File voice\test\run-tests.ps1` | sí |
| Celular | `test\mobile-e2e.ps1`; `cd mobile; flutter analyze; flutter test`; `cd mobile\android; .\gradlew :app:testDebugUnitTest` (Kotlin) | e2e y Kotlin no |
| Juicio real (Haiku, 3 jurados, **gasta plan**; `-Installed` = copia instalada). Corre junto a la carpeta real de juicios (`%LOCALAPPDATA%`), no en `%TEMP%`: Claude Code no escribe dentro de una carpeta `.claude` ni con acceptEdits | `test\judge-e2e.ps1` | no |
| Otros PCs: dos PCs falsos en loopback, OpenSSH instalado (o `-SshDir`): protocolo, `sshd`, los 3 clientes `ssh`, un debate con el `claude` falso; funciones de la bandeja | `test\bridge-e2e.ps1`; `test\bridge-tray-e2e.ps1 -STA` | no |

Probar el lanzador sin tocar las sesiones reales: el `open-session.ps1` instalado con `-StatePath <json aparte> -Run <comando>`, `$env:CLAUDEVOICE='off'` y `$env:TEMP` en una carpeta aparte (ahí guarda la voz su estado).
