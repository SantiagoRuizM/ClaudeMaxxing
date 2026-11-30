# PDF (`pdf\`)

- Plugin sin mod, skill `pdf-markdown`: PDF → Markdown con `pdf\bin\pdf2md.sh` (PyMuPDF4LLM), no páginas como imágenes con Read.
- `Install-PdfDependencies` crea `pdf\venv` en la instalación (`pip install pymupdf`; la 2.x trae pymupdf4llm; Python 3.11+, ~250 MB). PyMuPDF es **AGPL-3.0**: se descarga en cada PC, nunca al repo.
- Pruebas: `python pdf\test\test_pdf2md.py` (sin PyMuPDF solo los rangos de páginas; con el python de `pdf\venv` instalado, también la conversión).
