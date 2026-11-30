# Menú del Explorador (`menu\`)

- Los binarios de `menu/bin` (DLL, stub, MSIX sin firmar) se suben al repo. Cada PC firma su copia al instalar.
- Tras cambiar `menu/src`: `menu\build.cmd`. Tras cambiar el manifiesto o los logos: `menu\package.ps1` y sube la `Version` del manifiesto.
