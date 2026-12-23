# Export Engine Report — Creative Scan 3.0

| Format | Status in `ExportCenterScreen` | Engine Status (`DocumentExportService` / `PdfToolkitService`) | Fidelity Category |
| :--- | :--- | :--- | :--- |
| **PDF** | **Active** | Real `package:pdf` generator (A4/A5/Letter/Original, portrait/landscape, margins, page numbers, header `%PDF-` validated) | Image-based |
| **JPG** | **Active** | Real `package:image` JPEG encoder | Image-based |
| **PNG** | **Active** | Real `package:image` PNG encoder | Image-based |
| **Folder → PDF** | **Active** | Combines all image pages across all docs in a folder into one multi-page PDF | Image-based |
| **Compress PDF** | **Active (Tools)** | Real resize + JPEG re-encode with honest before/after byte sizes | Image-based |
| **Template PDF** | **Active (Tools)** | A4, Letter, Lined Notes, ID Card sheet, Receipt layout | Vector PDF |
| **ID Card PDF** | **Active (Tools)** | Front & Back images composited onto 1 A4 PDF page | Image-based |
| **Watermark PDF** | **Engine + tested** | Diagonal text watermark with configurable opacity & font size | Image-based |
| Searchable PDF | `Soon` in Export UI | Engine implemented & compiled | Hybrid |
| Word (DOCX) | `Soon` in Export UI | Minimal OOXML ZIP tested | Editable text (basic) |
| Excel (XLSX) | `Soon` in Export UI | Minimal OOXML ZIP tested | Editable text (basic) |
| PowerPoint (PPTX) | `Soon` in Export UI | Minimal OOXML ZIP scaffold tested | Hybrid |
| WebP | `Soon` in Export UI | PNG fallback documented | Image-based |
| TIFF | `Soon` in Export UI | Real `img.encodeTiff` compiled | Image-based |
| TXT / CSV / HTML / MD / ZIP | `Soon` in Export UI | Real UTF-8 / ZIP generators tested (`Receipt` also exposes CSV share) | Editable text / Archive |

Per user product direction, **Export Center** currently enables **PDF, JPG, and PNG** only while keeping other formats visibly labeled **Soon** until final visual/device QA is complete.
