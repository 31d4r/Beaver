# BeaverPDF

`BeaverPDF` is the public facade in the `BeaverCore` package. It runs on macOS 14+ and iOS 17+. It uses PDFKit, Vision, ImageIO, and Core Image. It is not a cross-platform PDF SDK.

## Operations

- `merge(urls:to:)`
- `split(url:into:)`
- `extract(url:pages:to:)` with 1-based pages
- `compress(url:mode:)`
- `imagesToPDF(urls:compression:to:)`
- `pdfToImages(url:pages:format:compression:into:)`
- `detectPage(in:)`
- `scanImageToPDF(_:quad:compression:to:)`

Camera capture stays in the Beaver app.

## Limits

- 16 inputs, 200 pages, 100 MiB per file, 200 MiB combined
- Locked PDFs are rejected
- Original files are not changed

## Known PDF limits

These match [BACE.md](BACE.md):

- Digitally signed and encrypted PDFs are not rewritten
- Merge, split, and extract are PDFKit copies
- Compress PDF copies digital and hybrid pages into a new document, rewrites them with PDFKit, and keeps the original when that rewrite is not smaller. Scanned pages use BACE.
