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
- Compress PDF classifies each page. Digital and hybrid pages are copied into a new document, then rewritten with PDFKit image options. Scanned pages use BACE. Signed and encrypted PDFs are not rewritten.
- Compress PDF Lossless rewrites without JPEG or screen downsampling. Smart Compression tries screen downsampling and JPEG. Maximum Compression tries JPEG plus screen downsampling. If a rewrite is not smaller, Compress PDF keeps the original bytes.
- Merge, split, and extract stay PDFKit copies.

## Algorithms

Sauvola adaptive thresholding with integral images, 8-connected Union-Find CCL, MRC-inspired background/foreground/mask composition into a Core Graphics PDF (not ITU-T T.44), SSIM on 8-bit luma, Sobel cosine edge similarity, Levenshtein CER.

## Dependencies

None added. ImageIO, CoreGraphics, PDFKit, Vision, Foundation only.

Evaluated and not included: MozJPEG, Oxipng, WebP, HEIC export, QPDF, libtiff, SSIMULACRA 2, COS/CCC.

## Limitations

- Digital and hybrid pages use PDFKit rewrite, not a separate object-stream optimizer. PDFKit applies image write options only after pages are copied into a new document. If that rewrite is not smaller, Compress PDF keeps the original bytes.
- Scanned pages are still rasterized. BACE does not run OCR on Compress PDF.
- MRC is layered CG PDF, not T.44 or JBIG2, and is evaluated once per scanned page.
- Search is coarse-to-fine, not globally optimal.
- Policy numbers are uncalibrated.

## Measured Compress PDF results

Release build on this Mac, 30 December 2026. Adaptive mode. Text pages are pages whose extracted string is not empty.

| Input | Pages | Before | After |
| --- | ---: | --- | --- |
| 20-page digital PDF, 25,705 bytes, 20 text pages | 20 | 3.611 s, 1,513,119 bytes, 0 text pages | 0.003 s, 25,705 bytes, 20 text pages |
| 8-page image PDF, 30,544 bytes | 8 | 1.637 s, 524,755 bytes | 0.917 s, 524,755 bytes |
| Handbook, 12,036,278 bytes, 334 text pages | 335 | 172.770 s, 159,461,901 bytes, 0 text pages, peak RSS 1.6 GB | Lossless 4.657 s, 12,036,278 bytes; Smart Compression 6.321 s, 5,728,843 bytes; Maximum 8.514 s, 5,710,886 bytes; 334 text pages; peak RSS 506 MB for the three-mode run |
| Handbook first 3 pages, 4,720,716 bytes, 2 text pages | 3 | 1.180 s, 1,247,590 bytes, 0 text pages | 0.402 s, 611,980 bytes, 2 text pages |

Rewriting the opened handbook without copying pages produced 12,445,503 bytes for every PDFKit image option, so Compress PDF kept the original file and Lossless, Smart Compression, and Maximum Compression matched. After pages are copied into a new document, Smart Compression and Maximum Compression shrink this handbook and keep search text. The previous path rasterized every page, destroyed search text, and wrote a 159 MB PDF.
