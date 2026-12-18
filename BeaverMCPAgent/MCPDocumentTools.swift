#if os(macOS)
import BeaverCore
import Foundation
import ImageIO
import MCP
import PDFKit

/// Serializes PDF work and supplies immutable input bytes to BeaverCore readers.
actor MCPDocumentTools {
    static let shared = MCPDocumentTools()
    private var gate: MCPRequestGate?
    private var inputDirectoryIDs: Set<String> = []
    private static let maxPages = 200
    private static let maxInputs = 16
    private static let maxTotalInputBytes = 200 * 1024 * 1024

    struct FileReference: Sendable {
        let directoryID: String
        let path: String
        var value: Value { .object(["directory_id": .string(directoryID), "path": .string(path)]) }
    }
    enum ToolError: Error {
        case invalid(String)
        case failed(String)
        case partial([FileReference], FileReference, String)
    }

    private static let referenceSchema: Value = .object([
        "type": "object", "required": ["directory_id", "path"], "additionalProperties": false,
        "properties": [
            "directory_id": ["type": "string", "description": "Identifier from list_authorized_directories."],
            "path": [
                "type": "string",
                "description":
                    "Direct child filename within that authorized directory. Nested paths and symbolic links are not allowed.",
            ],
        ],
    ])
    private static let pagesSchema: Value = .object([
        "type": "array", "minItems": 1, "maxItems": 200, "uniqueItems": true,
        "items": ["type": "integer", "minimum": 1], "description": "Unique 1-based page numbers in output order.",
    ])
    private static func schema(_ properties: [String: Value], required: [String]) -> Value {
        .object([
            "type": "object", "properties": .object(properties), "required": .array(required.map(Value.string)),
            "additionalProperties": false,
        ])
    }
    private static let refsSchema: Value = .object([
        "type": "array", "minItems": 1, "maxItems": 16, "items": referenceSchema,
    ])
    private static let outputsSchema: Value = .object([
        "type": "array", "minItems": 1, "maxItems": 200, "items": referenceSchema,
    ])
    nonisolated static var tools: [Tool] {
        [
            Tool(
                name: "list_files",
                description:
                    "List direct regular files and directories in an authorized root. Symbolic links are omitted.",
                inputSchema: schema(
                    [
                        "directory_id": ["type": "string"],
                        "path": [
                            "type": "string",
                            "description": "Use . for the authorized root. Authorize subdirectories separately.",
                        ],
                    ], required: ["directory_id", "path"])),
            Tool(
                name: "get_pdf_info", description: "Get the page count and size of an unlocked PDF.",
                inputSchema: schema(["input": referenceSchema], required: ["input"])),
            Tool(
                name: "merge_pdfs",
                description:
                    "Merge PDFs in input order into a new PDF. Document-level metadata and signatures may not be retained.",
                inputSchema: schema(
                    ["inputs": refsSchema, "output": referenceSchema], required: ["inputs", "output"])),
            Tool(
                name: "split_pdf",
                description:
                    "Write one new PDF per page. Supply one distinct output per page in page order. Document-level metadata and signatures may not be retained.",
                inputSchema: schema(
                    ["input": referenceSchema, "outputs": outputsSchema], required: ["input", "outputs"])),
            Tool(
                name: "extract_pages",
                description:
                    "Extract unique 1-based pages in the supplied order into a new PDF. Document-level metadata and signatures may not be retained.",
                inputSchema: schema(
                    ["input": referenceSchema, "pages": pagesSchema, "output": referenceSchema],
                    required: ["input", "pages", "output"])),
            Tool(
                name: "rotate_pages",
                description:
                    "Add a clockwise rotation of 90, 180, or 270 degrees to selected 1-based pages in a new PDF. Document-level metadata and signatures may not be retained.",
                inputSchema: schema(
                    [
                        "input": referenceSchema, "pages": pagesSchema,
                        "degrees": ["type": "integer", "enum": [90, 180, 270]], "output": referenceSchema,
                    ], required: ["input", "pages", "degrees", "output"])),
            Tool(
                name: "reorder_pages",
                description:
                    "Create a new PDF using every 1-based page exactly once in the requested order. Document-level metadata and signatures may not be retained.",
                inputSchema: schema(
                    ["input": referenceSchema, "pages": pagesSchema, "output": referenceSchema],
                    required: ["input", "pages", "output"])),
            Tool(
                name: "images_to_pdf", description: "Convert images in input order to a new PDF.",
                inputSchema: schema(
                    [
                        "inputs": refsSchema, "output": referenceSchema,
                        "compression_mode": [
                            "type": "string", "enum": ["lossless", "adaptive", "maximum"],
                            "description": "BACE compression policy. Default adaptive.",
                        ],
                    ], required: ["inputs", "output"])),
            Tool(
                name: "pdf_to_images",
                description:
                    "Render selected 1-based pages as PNG or JPEG. Supply one distinct output per selected page.",
                inputSchema: schema(
                    [
                        "input": referenceSchema, "pages": pagesSchema,
                        "format": ["type": "string", "enum": ["png", "jpeg"]], "outputs": outputsSchema,
                        "compression_mode": [
                            "type": "string", "enum": ["lossless", "adaptive", "maximum"],
                            "description": "BACE compression policy. Default adaptive.",
                        ],
                    ], required: ["input", "pages", "format", "outputs"])),
        ]
    }

    func call(_ parameters: CallTool.Parameters, gate: MCPRequestGate) async -> CallTool.Result {
        self.gate = gate
        defer {
            self.gate = nil
            inputDirectoryIDs.removeAll()
        }
        do {
            try gate.check()
            let value = try await perform(parameters.name, arguments: parameters.arguments ?? [:])
            let data = try JSONEncoder().encode(value)
            guard let text = String(data: data, encoding: .utf8) else {
                throw ToolError.failed("Could not encode the result.")
            }
            return .init(
                content: [.text(text: text, annotations: nil, _meta: nil)], structuredContent: Optional.some(value),
                isError: false)
        } catch ToolError.partial(let written, let failed, let reason) {
            let result: Value = .object([
                "message": .string(reason), "written": .array(written.map(\.value)), "failed_output": failed.value,
            ])
            return .init(
                content: [.text(text: reason, annotations: nil, _meta: nil)],
                structuredContent: Optional.some(result), isError: true)
        } catch {
            let message = Self.message(error)
            return .init(
                content: [.text(text: message, annotations: nil, _meta: nil)],
                structuredContent: .object(["message": .string(message)]), isError: true)
        }
    }

    private static func message(_ error: any Error) -> String {
        if error is CancellationError { return "Operation cancelled. Some output files may have been created." }
        if let error = error as? ToolError {
            switch error {
            case .invalid(let message), .failed(let message): return message
            case .partial(_, _, let message): return message
            }
        }
        if let error = error as? MCPFileAccess.AccessError {
            switch error {
            case .invalidPath:
                return
                    "Invalid relative path. Absolute paths, empty components, and parent traversal are not allowed."
            case .denied: return "Directory access is unavailable or not authorized. Check Beaver Settings."
            case .notFound: return "Input or output parent was not found."
            case .notRegularFile: return "Input is not a regular file or has multiple hard links."
            case .tooLarge: return "File exceeds the size limit."
            case .exists: return "Output already exists. Choose a new output name."
            case .unsupportedVolume:
                return
                    "Atomic output is unavailable on this volume. Choose an authorized directory on the same supported volume as the agent's temporary directory."
            case .changed: return "Input changed while it was being read. Try again."
            case .io(let code): return "File operation failed (error \(code))."
            }
        }
        if let error = error as? PageExportError {
            switch error {
            case .unreadable: return "The input is not a readable PDF."
            case .locked: return "The PDF is password-protected and cannot be opened."
            case .noPages: return "The PDF contains no readable pages."
            case .renderFailed: return "A PDF page could not be rendered."
            }
        }
        return "The operation failed. Check the directory permissions and input files."
    }

    private func reference(_ value: Value?) throws -> FileReference {
        guard let object = value?.objectValue, Set(object.keys) == Set(["directory_id", "path"]),
            let id = object["directory_id"]?.stringValue, UUID(uuidString: id) != nil,
            let path = object["path"]?.stringValue
        else { throw ToolError.invalid("A directory_id and relative path are required.") }
        _ = try MCPFileAccess.components(path)
        return FileReference(directoryID: id, path: path)
    }
    private func references(_ value: Value?, limit: Int) throws -> [FileReference] {
        guard let values = value?.arrayValue, !values.isEmpty, values.count <= limit else {
            throw ToolError.invalid("Invalid number of files.")
        }
        return try values.map { try reference($0) }
    }
    private func pages(_ value: Value?, count: Int) throws -> [Int] {
        guard let values = value?.arrayValue, !values.isEmpty, values.count <= Self.maxPages else {
            throw ToolError.invalid("Supply at least one valid page number.")
        }
        let numbers = values.compactMap(\.intValue)
        guard numbers.count == values.count, Set(numbers).count == numbers.count,
            numbers.allSatisfy({ (1...count).contains($0) })
        else { throw ToolError.invalid("Page numbers must be unique and within the document, starting at 1.") }
        return numbers.map { $0 - 1 }
    }
    private func check() throws { try gate?.check() }
    private func read(_ ref: FileReference) throws -> Data {
        try check()
        let data = try MCPFileAccess.withAuthorizedRoot(ref.directoryID) {
            try MCPFileAccess.read(root: $0, path: ref.path, check: check)
        }
        inputDirectoryIDs.insert(ref.directoryID)
        return data
    }
    private func write(_ data: Data, to ref: FileReference) throws {
        try check()
        try MCPFileAccess.withAuthorizedRoot(ref.directoryID) { root in
            try MCPFileAccess.writeNew(root: root, path: ref.path, data: data, check: check) {
                for id in inputDirectoryIDs.union([ref.directoryID]) {
                    try MCPFileAccess.withAuthorizedRoot(id) { _ in try check() }
                }
            }
        }
    }
    private func ensurePDF(_ exporter: PDFPageExporter, url: URL) throws -> PDFDocument {
        let document = try exporter.open(url)
        guard document.pageCount <= Self.maxPages else {
            throw ToolError.invalid("PDF exceeds the 200-page limit.")
        }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else {
                throw ToolError.failed("A PDF page could not be read.")
            }
            let box = page.bounds(for: .cropBox)
            guard box.origin.x.isFinite, box.origin.y.isFinite, box.width.isFinite, box.height.isFinite,
                box.width > 0, box.height > 0, box.width <= 20_000, box.height <= 20_000,
                page.rotation % 90 == 0
            else { throw ToolError.invalid("A PDF page has unsupported dimensions or rotation.") }
        }
        return document
    }
    private func data(_ document: PDFDocument) throws -> Data {
        guard let value = document.dataRepresentation() else {
            throw ToolError.failed("Could not encode the output PDF.")
        }
        return value
    }
    private func uniqueOutputs(_ refs: [FileReference]) throws {
        guard Set(refs.map { "\($0.directoryID)/\($0.path)" }).count == refs.count else {
            throw ToolError.invalid("Output destinations must be distinct.")
        }
    }
    private func writeAll(_ outputs: [(FileReference, Data)]) throws -> [FileReference] {
        var written: [FileReference] = []
        for (reference, data) in outputs {
            do {
                try check()
                try write(data, to: reference)
                written.append(reference)
            } catch {
                throw ToolError.partial(written, reference, Self.message(error))
            }
        }
        return written
    }
    private func output(_ refs: [FileReference], pages: Int) -> Value {
        .object(["outputs": .array(refs.map(\.value)), "page_count": .int(pages)])
    }

    private func perform(_ name: String, arguments: [String: Value]) async throws -> Value {
        guard let tool = Self.tools.first(where: { $0.name == name }) else {
            throw ToolError.invalid("Unknown tool.")
        }
        let permitted = Set(tool.inputSchema.objectValue?["properties"]?.objectValue?.keys.map { $0 } ?? [])
        guard Set(arguments.keys).isSubset(of: permitted) else {
            throw ToolError.invalid("Unexpected tool arguments.")
        }
        if name == "list_files" {
            guard let id = arguments["directory_id"]?.stringValue, UUID(uuidString: id) != nil,
                let path = arguments["path"]?.stringValue
            else { throw ToolError.invalid("A directory_id and relative path are required.") }
            guard path == "." || path.isEmpty else {
                throw ToolError.invalid(
                    "Only the authorized root can be listed. Authorize subdirectories separately.")
            }
            let result = try MCPFileAccess.withAuthorizedRoot(id) { try MCPFileAccess.list(root: $0, path: path) }
            return .object([
                "entries": .array(
                    result.entries.map {
                        .object(["name": .string($0.name), "type": .string($0.type), "size": .int(Int($0.size))])
                    }), "truncated": .bool(result.truncated),
            ])
        }
        if name == "merge_pdfs" || name == "images_to_pdf" {
            let inputs = try references(arguments["inputs"], limit: Self.maxInputs)
            let destination = try reference(arguments["output"])
            var sources: [ExportSource] = []
            var inputData: [URL: Data] = [:]
            var totalBytes = 0
            var totalPages = 0
            var totalPixels = 0
            for (index, input) in inputs.enumerated() {
                try check()
                let content = try read(input)
                totalBytes += content.count
                guard totalBytes <= Self.maxTotalInputBytes else {
                    throw ToolError.invalid("Combined input size exceeds 200 MiB.")
                }
                let pdf = name == "merge_pdfs"
                // Synthetic keys never reach a filesystem API; the readers below use the captured bytes.
                let url = URL(fileURLWithPath: "/beaver-mcp-input-\(index).\(pdf ? "pdf" : "img")")
                inputData[url] = content
                if pdf {
                    let exporter = PDFPageExporter(documentLoader: { _ in PDFDocument(data: content) })
                    totalPages += try ensurePDF(exporter, url: url).pageCount
                    guard totalPages <= Self.maxPages else {
                        throw ToolError.invalid("Output exceeds the 200-page limit.")
                    }
                    sources.append(.pdf(url, .none))
                } else {
                    guard let image = CGImageSourceCreateWithData(content as CFData, nil),
                        let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
                        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                        width > 0, height > 0, width <= 10_000, height <= 10_000,
                        width <= 40_000_000 / height
                    else { throw ToolError.invalid("An image is unreadable or exceeds the pixel limit.") }
                    totalPixels += width * height
                    guard totalPixels <= 80_000_000 else {
                        throw ToolError.invalid("Combined images exceed the pixel limit.")
                    }
                    sources.append(.image(url, .zero))
                }
            }
            let inputsByURL = inputData
            let pdfService = PDFService(documentLoader: { url in inputsByURL[url].flatMap(PDFDocument.init(data:)) }
            )
            let imageService = ImageService(sourceProvider: { url in
                guard let bytes = inputsByURL[url] else { return nil }
                return CGImageSourceCreateWithData(bytes as CFData, nil)
            })
            let mode = try compressionMode(arguments, allowed: name == "images_to_pdf")
            let composer = DocumentComposer(pdfService: pdfService, imageService: imageService)
            let combined =
                name == "images_to_pdf"
                ? await composer.combine(sources, compression: mode)
                : composer.combine(sources)
            guard combined.skippedURLs.isEmpty, let document = combined.document else {
                throw ToolError.failed("An input could not be processed.")
            }
            let expectedPages = name == "merge_pdfs" ? totalPages : inputs.count
            guard document.pageCount == expectedPages else {
                throw ToolError.failed("Some input pages could not be processed.")
            }
            guard document.pageCount <= Self.maxPages else {
                throw ToolError.invalid("Output exceeds the 200-page limit.")
            }
            let written = try writeAll([(destination, data(document))])
            return output(written, pages: document.pageCount)
        }
        let input = try reference(arguments["input"])
        let bytes = try read(input)
        let url = URL(fileURLWithPath: "/beaver-mcp-input.pdf")
        let exporter = PDFPageExporter(documentLoader: { _ in PDFDocument(data: bytes) })
        let document = try ensurePDF(exporter, url: url)
        if name == "get_pdf_info" {
            return .object([
                "page_count": .int(document.pageCount), "size_bytes": .int(bytes.count),
                "is_encrypted": .bool(document.isEncrypted),
            ])
        }
        if name == "split_pdf" {
            let destinations = try references(arguments["outputs"], limit: Self.maxPages)
            guard destinations.count == document.pageCount else {
                throw ToolError.invalid("Provide exactly one output per page.")
            }
            try uniqueOutputs(destinations)
            let split = PDFService(documentLoader: { _ in PDFDocument(data: bytes) }).splitPDF(
                urls: [url], rotations: [.none])
            guard split.skippedURLs.isEmpty, split.pages.count == document.pageCount else {
                throw ToolError.failed("Some pages could not be split.")
            }
            var written: [FileReference] = []
            var totalBytes = 0
            for (index, page) in split.pages.enumerated() {
                do {
                    try check()
                    let bytes = try data(page.document)
                    totalBytes += bytes.count
                    guard totalBytes <= Self.maxTotalInputBytes else {
                        throw ToolError.invalid("Combined output exceeds 200 MiB.")
                    }
                    try write(bytes, to: destinations[index])
                    written.append(destinations[index])
                } catch { throw ToolError.partial(written, destinations[index], Self.message(error)) }
            }
            return output(written, pages: document.pageCount)
        }
        let indexes = try pages(arguments["pages"], count: document.pageCount)
        if name == "pdf_to_images" {
            let destinations = try references(arguments["outputs"], limit: Self.maxPages)
            guard destinations.count == indexes.count else {
                throw ToolError.invalid("Provide exactly one output per selected page.")
            }
            try uniqueOutputs(destinations)
            guard let format = arguments["format"]?.stringValue.flatMap(PageExportFormat.init(rawValue:)),
                format.isImage
            else { throw ToolError.invalid("Format must be png or jpeg.") }
            let mode = try compressionMode(arguments, allowed: true)
            let prepared = try exporter.prepare(PageExportSource(url: url, pages: indexes))
            guard prepared.pages.count == indexes.count else {
                throw ToolError.failed("Some pages could not be read.")
            }
            var written: [FileReference] = []
            var totalBytes = 0
            for (index, page) in prepared.pages.enumerated() {
                do {
                    try check()
                    guard let image = await exporter.imageData(for: page.page, format: format, compression: mode)
                    else {
                        throw ToolError.failed("A page could not be rendered.")
                    }
                    totalBytes += image.count
                    guard totalBytes <= Self.maxTotalInputBytes else {
                        throw ToolError.invalid("Combined output exceeds 200 MiB.")
                    }
                    try write(image, to: destinations[index])
                    written.append(destinations[index])
                } catch { throw ToolError.partial(written, destinations[index], Self.message(error)) }
            }
            return output(written, pages: indexes.count)
        }
        let destination = try reference(arguments["output"])
        var rotation = PDFRotation.none
        var ordered = indexes
        if name == "rotate_pages" {
            guard let degrees = arguments["degrees"]?.intValue, let angle = RotationAngle(rawValue: degrees),
                angle != .zero
            else { throw ToolError.invalid("Rotation must be 90, 180, or 270 degrees.") }
            rotation = PDFRotation(pages: Dictionary(uniqueKeysWithValues: indexes.map { ($0, angle) }))
            ordered = Array(0..<document.pageCount)
        } else if name == "reorder_pages" {
            guard indexes.count == document.pageCount else {
                throw ToolError.invalid("Reordering must include every page exactly once.")
            }
        } else if name != "extract_pages" {
            throw ToolError.invalid("Unknown tool.")
        }
        let extracted = try exporter.extractPDF(PageExportSource(url: url, rotation: rotation, pages: ordered))
        guard extracted.pageCount == ordered.count else {
            throw ToolError.failed("Some pages could not be processed.")
        }
        return output(try writeAll([(destination, data(extracted))]), pages: extracted.pageCount)
    }

    private func compressionMode(_ arguments: [String: Value], allowed: Bool) throws -> CompressionMode {
        guard allowed else { return .adaptive }
        guard let raw = arguments["compression_mode"]?.stringValue else { return .adaptive }
        guard let mode = CompressionMode(rawValue: raw) else {
            throw ToolError.invalid("compression_mode must be lossless, adaptive, or maximum.")
        }
        return mode
    }
}
#endif
