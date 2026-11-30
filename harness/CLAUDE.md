# Ambientes (`harness\`, antes el proyecto YourHarness)

- Ambientes reales (`environments\*.json`: correos, rutas, URLs de producción), estado y clave de Jev en `~/.claude/usage-tray/harness`, nunca en el repo. `harness\test\environments` = copias con datos inventados.
- La extensión de Chrome se carga desempaquetada desde la instalación; su host nativo lo registra `install.ps1` (`Register-HarnessHost`).
- Pruebas: `node harness\test.js` (los casos de `plan` con máquinas simuladas, el historial, la cascada Jev → Claude y el host nativo real).
