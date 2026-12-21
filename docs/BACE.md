# Beaver Adaptive Compression Engine (BACE)

Local, content-aware compression for Beaver image and raster PDF exports. Exported files remain standard PNG, JPEG, and PDF.

## Modes

- **Lossless:** encoding only. No JPEG quality search, downsampling, or MRC.
- **Smart Compression (adaptive, default):** classify, search JPEG settings, quality gate, fall back to the current export.
- **Maximum Compression:** same search with looser SSIM/CER floors.

Thresholds live in `CompressionPolicy`. They are experimental starting values.

## Public library

Apps that embed BeaverCore should call `BeaverPDF`. Compression internals such as SSIM, Sauvola, and MRC helpers are not part of that facade.

## Integration

- PDF page PNG/JPEG: `PDFPageExporter.imageData(..., compression:)`
- Scan PDFs: `ScanPDFWriter.write(..., compression:)` / `ScanDocumentBuilder.writePDF`
- Images to PDF: `ImageService.convertImagesToPDF(..., compression:)`
- MCP: optional `compression_mode` on `pdf_to_images` and `images_to_pdf`
- Merge, split, and extract stay PDFKit copies. Digitally signed and encrypted PDFs are not rewritten.

## Algorithms

Sauvola adaptive thresholding with integral images, 8-connected Union-Find CCL, MRC-inspired background/foreground/mask composition into a Core Graphics PDF (not ITU-T T.44), SSIM on 8-bit luma, Sobel cosine edge similarity, Levenshtein CER.

## Dependencies

None added. ImageIO, CoreGraphics, PDFKit, Vision, Foundation only.

Evaluated and not included: MozJPEG, Oxipng, WebP, HEIC export, QPDF, libtiff, SSIMULACRA 2, COS/CCC.

## Limitations

- Digital PDFs are not object-stream optimized.
- MRC is layered CG PDF, not T.44 or JBIG2.
- Search is coarse-to-fine, not globally optimal.
- Policy numbers are uncalibrated until more measured benchmarks exist.
