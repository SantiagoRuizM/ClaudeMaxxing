- **Merge:** puedes hacer merge de un PR abierto por ti o por el usuario cuando te lo pida ("haz merge", "súbelo con PR y merge"), con `gh pr merge`, y solo si:
  1. Los checks requeridos están en verde y no hay revisiones pidiendo cambios ni conversaciones sin resolver.
  2. La protección de la rama lo permite: nunca `--admin` ni nada que se salte las reglas del repo. Respeta lo que diga su `CLAUDE.md` (por ejemplo, ramas a las que no se hace merge).
  3. Con el método que usa el repo (`gh repo view --json squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed` o los merges recientes). Después, vuelve a la rama base y actualízala.
- Si algo lo impide (checks en rojo, conflicto, revisión pendiente), no fuerces: arréglalo en la rama del PR o dilo y espera.
- Nunca hagas merge local a ramas compartidas, ni merge de PRs de otras personas, ni apruebes o cierres PRs.
