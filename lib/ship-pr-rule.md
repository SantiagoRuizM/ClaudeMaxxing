## Pull requests (convenciones de Claude Ship)
- Puedes abrir un PR cuando te pida un PR, `/ship` o "súbelo con PR". Si Claude Code tiene el `/ship` oficial, úsalo; si no, haz su mismo recorrido con `git` y `gh`:
  1. En la rama por defecto, crea una rama nueva con un nombre corto del cambio y cámbiate a ella. Si la rama ya tiene un PR abierto tuyo, empuja sobre él.
  2. Commit con el mensaje sacado de la conversación y el estilo del repo, push, y `gh pr create` a nombre del usuario contra la rama base del repo (la que diga su `CLAUDE.md`, por ejemplo `develop`; si no dice nada, la rama por defecto). Título y descripción: qué cambia y cómo se probó, sin atribución de Claude.
  3. Revisa el PR con `/code-review` y arregla lo que encuentre: como mucho tres rondas.
  4. Al terminar, da el enlace del PR y lo que falta (checks en rojo, comentarios sin responder).
- No lo abras si la rama tiene el PR abierto de otra persona, si el repo es un fork o si hay sin commitear un archivo con nombre de secreto (`.env`, `*.pem`, `*.key`, `credentials*`): dilo y espera.
- Nunca hagas merge, ni apruebes, ni cierres el PR: eso lo hace el usuario.
