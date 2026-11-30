# Peek (`peek\`)

- Plugin con mod (hooks module, API en acceso anticipado), derivado del Quick Peek de midudev (MIT, conserva `peek\LICENSE`).
- Ventana de Windows (`peek\windows\preview.ps1`): revisar sin mostrarla con `PEEK_RENDER=<png>`.
- Pruebas: `node --test peek\test\paths.test.mjs` (encontrar y resolver rutas de Windows, Linux y WSL) y `claude plugin test peek` (el mod contra el motor de Claude Code, con un Windows simulado: referencias, ventana, tarjeta, clics).
