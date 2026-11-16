import Cocoa
import ImageIO
import zlib
import UniformTypeIdentifiers

// MARK: - Native PNG Helpers (zlib)

func crc32Checksum(_ data: Data) -> UInt32 {
    let result = data.withUnsafeBytes { buffer in
        crc32(0, buffer.bindMemory(to: Bytef.self).baseAddress, uInt(buffer.count))
    }
    return UInt32(result)
}

func readPNGTextChunks(data: Data) -> [String: String] {
    var result: [String: String] = [:]
    guard data.count > 8 else { return result }
    var offset = 8
    while offset + 8 <= data.count {
        let b0 = Int(data[offset])
        let b1 = Int(data[offset+1])
        let b2 = Int(data[offset+2])
        let b3 = Int(data[offset+3])
        let length = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
        
        guard offset + 8 <= data.count else { break }
        let typeData = data[offset+4..<offset+8]
        let type = String(data: typeData, encoding: .ascii) ?? ""
        let dataStart = offset + 8
        let dataEnd = dataStart + length
        guard dataEnd + 4 <= data.count else { break }
        
        if type == "tEXt" {
            let chunkData = data[dataStart..<dataEnd]
            if let nullIndex = chunkData.firstIndex(of: 0x00) {
                let keyData = chunkData[chunkData.startIndex..<nullIndex]
                let valData = chunkData[chunkData.index(after: nullIndex)..<chunkData.endIndex]
                if let key = String(data: keyData, encoding: .utf8) ?? String(data: keyData, encoding: .isoLatin1),
                   let val = String(data: valData, encoding: .utf8) ?? String(data: valData, encoding: .isoLatin1) {
                    result[key] = val
                }
            }
        }
        offset = dataEnd + 4
    }
    return result
}

func injectPNGTextChunk(pngData: Data, keyword: String, text: String) -> Data? {
    guard pngData.count > 33 else { return nil }
    let sig: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    guard Array(pngData.prefix(8)) == sig else { return nil }
    
    var chunkData = Data()
    chunkData.append(contentsOf: keyword.utf8)
    chunkData.append(0x00)
    chunkData.append(contentsOf: text.utf8)
    
    var typeAndData = Data("tEXt".utf8)
    typeAndData.append(chunkData)
    
    let length = UInt32(chunkData.count).bigEndian
    let crc = crc32Checksum(typeAndData).bigEndian
    
    var newChunk = Data()
    withUnsafeBytes(of: length) { newChunk.append(contentsOf: $0) }
    newChunk.append(typeAndData)
    withUnsafeBytes(of: crc) { newChunk.append(contentsOf: $0) }
    
    var result = Data()
    result.append(pngData.prefix(33))
    result.append(newChunk)
    result.append(pngData.suffix(from: 33))
    return result
}

// MARK: - Native JPEG Helpers (ImageIO)

func readJPEGUserComment(url: URL) -> String? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] else {
        return nil
    }
    return exif[kCGImagePropertyExifUserComment as String] as? String
}

func writeJPEGWithUserComment(sourceURL: URL, destinationURL: URL, comment: String) -> Bool {
    guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
          let destination = CGImageDestinationCreateWithURL(destinationURL as CFURL, "public.jpeg" as CFString, 1, nil) else {
        return false
    }
    let exifProps: [String: Any] = [
        kCGImagePropertyExifUserComment as String: comment
    ]
    let imageProps: [String: Any] = [
        kCGImagePropertyExifDictionary as String: exifProps
    ]
    CGImageDestinationAddImageFromSource(destination, source, 0, imageProps as CFDictionary)
    return CGImageDestinationFinalize(destination)
}

// MARK: - Default Template

let DEFAULT_CIVITAI_TEMPLATE = """
{
  "resource-stack": {
    "class_type": "CheckpointLoaderSimple",
    "inputs": {
      "ckpt_name": "urn:air:sdxl:checkpoint:civitai:503815@2792241"
    }
  },
  "resource-stack-1": {
    "class_type": "LoraLoader",
    "inputs": {
      "lora_name": "urn:air:sdxl:lora:civitai:448964@499929",
      "strength_model": 0.8,
      "strength_clip": 1,
      "model": ["resource-stack", 0],
      "clip": ["resource-stack", 1]
    }
  },
  "6": {
    "class_type": "smZ CLIPTextEncode",
    "inputs": {
      "text": "manga comic page, clean line art, monochrome, screentone, cute character",
      "parser": "A1111",
      "clip": ["resource-stack-1", 1]
    },
    "_meta": { "title": "Positive" }
  },
  "7": {
    "class_type": "smZ CLIPTextEncode",
    "inputs": {
      "text": "ugly, deformed, blurry, bad anatomy, low quality",
      "parser": "A1111",
      "clip": ["resource-stack-1", 1]
    },
    "_meta": { "title": "Negative" }
  },
  "11": {
    "class_type": "KSampler",
    "inputs": {
      "sampler_name": "euler_ancestral",
      "scheduler": "normal",
      "seed": 534624845,
      "steps": 25,
      "cfg": 3.5,
      "denoise": 0.91,
      "model": ["resource-stack-1", 0],
      "positive": ["6", 0],
      "negative": ["7", 0],
      "latent_image": ["18", 0]
    },
    "_meta": { "title": "KSampler" }
  },
  "12": {
    "class_type": "SaveImage",
    "inputs": {
      "filename_prefix": "ComfyUI",
      "format": "jpeg"
    },
    "_meta": { "title": "Save Image" }
  },
  "extra": {
    "airs": [
      "urn:air:sdxl:checkpoint:civitai:503815@2792241",
      "urn:air:sdxl:lora:civitai:448964@499929"
    ]
  }
}
"""

// MARK: - Drop Zone View (Initial State)

protocol DropZoneDelegate: AnyObject {
    func didSelectFile(url: URL)
}

class DropZoneView: NSView {
    weak var delegate: DropZoneDelegate?
    private var isTargeted: Bool = false
    
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "Drop Image Here")
    private let subtitleLabel = NSTextField(labelWithString: "Drag & drop any JPEG or PNG to inspect and inject AI metadata")
    private let selectButton = NSButton(title: "Choose Image File...", target: nil, action: nil)
    private let footerLabel = NSTextField(labelWithString: "Compatible with Civitai On-Site Generator (SDXL) & Automatic1111")
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
        registerForDraggedTypes([.fileURL])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupUI() {
        wantsLayer = true
        
        // Icon
        iconView.image = NSImage(systemSymbolName: "photo.badge.arrow.down", accessibilityDescription: nil)
        iconView.contentTintColor = .controlAccentColor
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        
        // Title
        titleLabel.font = NSFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)
        
        // Subtitle
        subtitleLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(subtitleLabel)
        
        // Button
        selectButton.bezelStyle = .rounded
        selectButton.target = self
        selectButton.action = #selector(chooseFileClicked)
        selectButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(selectButton)
        
        // Footer
        footerLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        footerLabel.textColor = .tertiaryLabelColor
        footerLabel.alignment = .center
        footerLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(footerLabel)
        
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -70),
            iconView.widthAnchor.constraint(equalToConstant: 72),
            iconView.heightAnchor.constraint(equalToConstant: 72),
            
            titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 16),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            subtitleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            
            selectButton.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 20),
            selectButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            selectButton.widthAnchor.constraint(equalToConstant: 180),
            selectButton.heightAnchor.constraint(equalToConstant: 32),
            
            footerLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -24),
            footerLabel.centerXAnchor.constraint(equalTo: centerXAnchor)
        ])
    }
    
    @objc private func chooseFileClicked() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.jpeg, .png, .webP]
        if panel.runModal() == .OK, let url = panel.url {
            delegate?.didSelectFile(url: url)
        }
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        let insetRect = bounds.insetBy(dx: 24, dy: 24)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: 16, yRadius: 16)
        
        if isTargeted {
            NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
            path.fill()
            
            let dashPattern: [CGFloat] = [8, 6]
            path.setLineDash(dashPattern, count: 2, phase: 0)
            path.lineWidth = 2.5
            NSColor.controlAccentColor.setStroke()
            path.stroke()
        } else {
            NSColor.controlBackgroundColor.setFill()
            path.fill()
            
            let dashPattern: [CGFloat] = [6, 6]
            path.setLineDash(dashPattern, count: 2, phase: 0)
            path.lineWidth = 1.5
            NSColor.separatorColor.setStroke()
            path.stroke()
        }
    }
    
    // Drag & Drop
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let url = sender.draggedFileURL else { return [] }
        let ext = url.pathExtension.lowercased()
        if ["jpg", "jpeg", "png", "webp"].contains(ext) {
            isTargeted = true
            needsDisplay = true
            return .copy
        }
        return []
    }
    
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }
    
    override func draggingExited(_ sender: NSDraggingInfo?) {
        isTargeted = false
        needsDisplay = true
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isTargeted = false
        needsDisplay = true
        guard let url = sender.draggedFileURL else { return false }
        delegate?.didSelectFile(url: url)
        return true
    }
}

extension NSDraggingInfo {
    var draggedFileURL: URL? {
        guard let items = draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
              let first = items.first else { return nil }
        return first
    }
}

// MARK: - Main Loaded Editor View

class EditorView: NSView {
    weak var delegate: DropZoneDelegate?
    private var currentURL: URL?
    private var currentImage: NSImage?
    private var detectedRaw: String?
    
    // UI Elements
    private let headerBox = NSBox()
    private let thumbView = NSImageView()
    private let fileNameLabel = NSTextField(labelWithString: "")
    private let fileInfoLabel = NSTextField(labelWithString: "")
    private let changeImageButton = NSButton(title: "Change Image", target: nil, action: nil)
    
    // Card 1: Inspected Metadata
    private let inspectBox = NSBox()
    private let inspectStatusIcon = NSImageView()
    private let inspectStatusLabel = NSTextField(labelWithString: "")
    private let inspectBadge = NSTextField(labelWithString: "")
    private let inspectScrollView = NSScrollView()
    private let inspectTextView = NSTextView()
    private let copyMetadataButton = NSButton(title: "Copy to Clipboard", target: nil, action: nil)
    private let loadIntoEditorButton = NSButton(title: "Load into Editor Below", target: nil, action: nil)
    
    // Card 2: Add New Metadata
    private let injectBox = NSBox()
    private let injectTitle = NSTextField(labelWithString: "Add New AI Metadata")
    private let schemaSegment = NSSegmentedControl(labels: ["Civitai ComfyUI (JSON)", "Automatic1111 (Classic)"], trackingMode: .selectOne, target: nil, action: nil)
    
    // Civitai Container
    private let civitaiContainer = NSView()
    private let comfyScrollView = NSScrollView()
    private let comfyTextView = NSTextView()
    private let resetComfyButton = NSButton(title: "Reset Template", target: nil, action: nil)
    private let randomSeedButton = NSButton(title: "Randomize Seed 🎲", target: nil, action: nil)
    private let formatJSONButton = NSButton(title: "Format JSON", target: nil, action: nil)
    
    // A1111 Container
    private let a1111Container = NSView()
    private let promptField = NSTextField()
    private let negPromptField = NSTextField()
    private let stepsField = NSTextField()
    private let samplerField = NSTextField()
    private let cfgField = NSTextField()
    private let seedField = NSTextField()
    
    // Card 3: Export
    private let exportBox = NSBox()
    private let formatLabel = NSTextField(labelWithString: "Export Format:")
    private let formatSegment = NSSegmentedControl(labels: ["JPEG (.jpg)", "PNG (.png)"], trackingMode: .selectOne, target: nil, action: nil)
    private let injectSaveButton = NSButton(title: "🚀 Inject AI Metadata & Save As...", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupUI() {
        wantsLayer = true
        
        // 1. Header Box
        headerBox.boxType = .custom
        headerBox.fillColor = .controlBackgroundColor
        headerBox.borderColor = .separatorColor
        headerBox.borderWidth = 1
        headerBox.cornerRadius = 8
        headerBox.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBox)
        
        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.wantsLayer = true
        thumbView.layer?.cornerRadius = 6
        thumbView.layer?.masksToBounds = true
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        headerBox.addSubview(thumbView)
        
        fileNameLabel.font = NSFont.systemFont(ofSize: 14, weight: .bold)
        fileNameLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBox.addSubview(fileNameLabel)
        
        fileInfoLabel.font = NSFont.systemFont(ofSize: 11)
        fileInfoLabel.textColor = .secondaryLabelColor
        fileInfoLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBox.addSubview(fileInfoLabel)
        
        changeImageButton.bezelStyle = .rounded
        changeImageButton.font = NSFont.systemFont(ofSize: 11)
        changeImageButton.target = self
        changeImageButton.action = #selector(changeImageClicked)
        changeImageButton.translatesAutoresizingMaskIntoConstraints = false
        headerBox.addSubview(changeImageButton)
        
        // 2. Inspect Box
        inspectBox.boxType = .custom
        inspectBox.fillColor = .controlBackgroundColor
        inspectBox.borderColor = .separatorColor
        inspectBox.borderWidth = 1
        inspectBox.cornerRadius = 8
        inspectBox.translatesAutoresizingMaskIntoConstraints = false
        addSubview(inspectBox)
        
        inspectStatusIcon.translatesAutoresizingMaskIntoConstraints = false
        inspectBox.addSubview(inspectStatusIcon)
        
        inspectStatusLabel.font = NSFont.systemFont(ofSize: 14, weight: .bold)
        inspectStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        inspectBox.addSubview(inspectStatusLabel)
        
        inspectBadge.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        inspectBadge.alignment = .center
        inspectBadge.wantsLayer = true
        inspectBadge.layer?.cornerRadius = 4
        inspectBadge.layer?.masksToBounds = true
        inspectBadge.translatesAutoresizingMaskIntoConstraints = false
        inspectBox.addSubview(inspectBadge)
        
        // Text View in Scroll
        inspectScrollView.hasVerticalScroller = true
        inspectScrollView.hasHorizontalScroller = true
        inspectScrollView.autohidesScrollers = true
        inspectScrollView.borderType = .bezelBorder
        inspectScrollView.translatesAutoresizingMaskIntoConstraints = false
        inspectBox.addSubview(inspectScrollView)
        
        inspectTextView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        inspectTextView.isEditable = false
        inspectTextView.isSelectable = true
        inspectTextView.isHorizontallyResizable = true
        inspectTextView.textContainer?.widthTracksTextView = false
        inspectTextView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        inspectScrollView.documentView = inspectTextView
        
        copyMetadataButton.bezelStyle = .rounded
        copyMetadataButton.font = NSFont.systemFont(ofSize: 11)
        copyMetadataButton.target = self
        copyMetadataButton.action = #selector(copyMetadataClicked)
        copyMetadataButton.translatesAutoresizingMaskIntoConstraints = false
        inspectBox.addSubview(copyMetadataButton)
        
        loadIntoEditorButton.bezelStyle = .rounded
        loadIntoEditorButton.font = NSFont.systemFont(ofSize: 11)
        loadIntoEditorButton.target = self
        loadIntoEditorButton.action = #selector(loadIntoEditorClicked)
        loadIntoEditorButton.translatesAutoresizingMaskIntoConstraints = false
        inspectBox.addSubview(loadIntoEditorButton)
        
        // 3. Inject Box
        injectBox.boxType = .custom
        injectBox.fillColor = .controlBackgroundColor
        injectBox.borderColor = .separatorColor
        injectBox.borderWidth = 1
        injectBox.cornerRadius = 8
        injectBox.translatesAutoresizingMaskIntoConstraints = false
        addSubview(injectBox)
        
        injectTitle.font = NSFont.systemFont(ofSize: 14, weight: .bold)
        injectTitle.translatesAutoresizingMaskIntoConstraints = false
        injectBox.addSubview(injectTitle)
        
        schemaSegment.selectedSegment = 0
        schemaSegment.target = self
        schemaSegment.action = #selector(schemaChanged)
        schemaSegment.translatesAutoresizingMaskIntoConstraints = false
        injectBox.addSubview(schemaSegment)
        
        // Civitai Container Setup
        civitaiContainer.translatesAutoresizingMaskIntoConstraints = false
        injectBox.addSubview(civitaiContainer)
        
        resetComfyButton.bezelStyle = .inline
        resetComfyButton.font = NSFont.systemFont(ofSize: 10)
        resetComfyButton.target = self
        resetComfyButton.action = #selector(resetComfyClicked)
        resetComfyButton.translatesAutoresizingMaskIntoConstraints = false
        civitaiContainer.addSubview(resetComfyButton)
        
        randomSeedButton.bezelStyle = .inline
        randomSeedButton.font = NSFont.systemFont(ofSize: 10)
        randomSeedButton.target = self
        randomSeedButton.action = #selector(randomSeedClicked)
        randomSeedButton.translatesAutoresizingMaskIntoConstraints = false
        civitaiContainer.addSubview(randomSeedButton)
        
        formatJSONButton.bezelStyle = .inline
        formatJSONButton.font = NSFont.systemFont(ofSize: 10)
        formatJSONButton.target = self
        formatJSONButton.action = #selector(formatJSONClicked)
        formatJSONButton.translatesAutoresizingMaskIntoConstraints = false
        civitaiContainer.addSubview(formatJSONButton)
        
        comfyScrollView.hasVerticalScroller = true
        comfyScrollView.hasHorizontalScroller = true
        comfyScrollView.autohidesScrollers = true
        comfyScrollView.borderType = .bezelBorder
        comfyScrollView.translatesAutoresizingMaskIntoConstraints = false
        civitaiContainer.addSubview(comfyScrollView)
        
        comfyTextView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        comfyTextView.string = DEFAULT_CIVITAI_TEMPLATE
        comfyTextView.isAutomaticQuoteSubstitutionEnabled = false
        comfyTextView.isHorizontallyResizable = true
        comfyTextView.textContainer?.widthTracksTextView = false
        comfyTextView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        comfyScrollView.documentView = comfyTextView
        
        // A1111 Container Setup
        a1111Container.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.isHidden = true
        injectBox.addSubview(a1111Container)
        setupA1111UI()
        
        // 4. Export Box
        exportBox.boxType = .custom
        exportBox.fillColor = .controlBackgroundColor
        exportBox.borderColor = .separatorColor
        exportBox.borderWidth = 1
        exportBox.cornerRadius = 8
        exportBox.translatesAutoresizingMaskIntoConstraints = false
        addSubview(exportBox)
        
        formatLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        formatLabel.translatesAutoresizingMaskIntoConstraints = false
        exportBox.addSubview(formatLabel)
        
        formatSegment.selectedSegment = 0
        formatSegment.translatesAutoresizingMaskIntoConstraints = false
        exportBox.addSubview(formatSegment)
        
        injectSaveButton.bezelStyle = .rounded
        injectSaveButton.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        injectSaveButton.target = self
        injectSaveButton.action = #selector(injectSaveClicked)
        injectSaveButton.translatesAutoresizingMaskIntoConstraints = false
        exportBox.addSubview(injectSaveButton)
        
        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        exportBox.addSubview(statusLabel)
        
        layoutConstraints()
    }
    
    private func setupA1111UI() {
        let pLabel = NSTextField(labelWithString: "Positive Prompt:")
        pLabel.font = NSFont.systemFont(ofSize: 11)
        pLabel.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(pLabel)
        
        promptField.stringValue = "manga comic page, monochrome, screentone, cute character"
        promptField.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(promptField)
        
        let nLabel = NSTextField(labelWithString: "Negative Prompt:")
        nLabel.font = NSFont.systemFont(ofSize: 11)
        nLabel.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(nLabel)
        
        negPromptField.stringValue = "ugly, deformed, blurry, lowres"
        negPromptField.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(negPromptField)
        
        let stepsLbl = NSTextField(labelWithString: "Steps:")
        stepsLbl.font = NSFont.systemFont(ofSize: 10)
        stepsLbl.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(stepsLbl)
        
        stepsField.stringValue = "25"
        stepsField.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(stepsField)
        
        let samplerLbl = NSTextField(labelWithString: "Sampler:")
        samplerLbl.font = NSFont.systemFont(ofSize: 10)
        samplerLbl.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(samplerLbl)
        
        samplerField.stringValue = "Euler a"
        samplerField.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(samplerField)
        
        let cfgLbl = NSTextField(labelWithString: "CFG:")
        cfgLbl.font = NSFont.systemFont(ofSize: 10)
        cfgLbl.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(cfgLbl)
        
        cfgField.stringValue = "7.0"
        cfgField.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(cfgField)
        
        let seedLbl = NSTextField(labelWithString: "Seed:")
        seedLbl.font = NSFont.systemFont(ofSize: 10)
        seedLbl.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(seedLbl)
        
        seedField.stringValue = "534624845"
        seedField.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(seedField)
        
        let diceBtn = NSButton(title: "🎲", target: self, action: #selector(randomizeA1111Seed))
        diceBtn.bezelStyle = .inline
        diceBtn.translatesAutoresizingMaskIntoConstraints = false
        a1111Container.addSubview(diceBtn)
        
        NSLayoutConstraint.activate([
            pLabel.topAnchor.constraint(equalTo: a1111Container.topAnchor, constant: 4),
            pLabel.leadingAnchor.constraint(equalTo: a1111Container.leadingAnchor),
            promptField.topAnchor.constraint(equalTo: pLabel.bottomAnchor, constant: 2),
            promptField.leadingAnchor.constraint(equalTo: a1111Container.leadingAnchor),
            promptField.trailingAnchor.constraint(equalTo: a1111Container.trailingAnchor),
            
            nLabel.topAnchor.constraint(equalTo: promptField.bottomAnchor, constant: 6),
            nLabel.leadingAnchor.constraint(equalTo: a1111Container.leadingAnchor),
            negPromptField.topAnchor.constraint(equalTo: nLabel.bottomAnchor, constant: 2),
            negPromptField.leadingAnchor.constraint(equalTo: a1111Container.leadingAnchor),
            negPromptField.trailingAnchor.constraint(equalTo: a1111Container.trailingAnchor),
            
            stepsLbl.topAnchor.constraint(equalTo: negPromptField.bottomAnchor, constant: 8),
            stepsLbl.leadingAnchor.constraint(equalTo: a1111Container.leadingAnchor),
            stepsField.topAnchor.constraint(equalTo: stepsLbl.bottomAnchor, constant: 2),
            stepsField.leadingAnchor.constraint(equalTo: a1111Container.leadingAnchor),
            stepsField.widthAnchor.constraint(equalToConstant: 50),
            
            samplerLbl.topAnchor.constraint(equalTo: negPromptField.bottomAnchor, constant: 8),
            samplerLbl.leadingAnchor.constraint(equalTo: stepsField.trailingAnchor, constant: 10),
            samplerField.topAnchor.constraint(equalTo: samplerLbl.bottomAnchor, constant: 2),
            samplerField.leadingAnchor.constraint(equalTo: samplerLbl.leadingAnchor),
            samplerField.widthAnchor.constraint(equalToConstant: 100),
            
            cfgLbl.topAnchor.constraint(equalTo: negPromptField.bottomAnchor, constant: 8),
            cfgLbl.leadingAnchor.constraint(equalTo: samplerField.trailingAnchor, constant: 10),
            cfgField.topAnchor.constraint(equalTo: cfgLbl.bottomAnchor, constant: 2),
            cfgField.leadingAnchor.constraint(equalTo: cfgLbl.leadingAnchor),
            cfgField.widthAnchor.constraint(equalToConstant: 50),
            
            seedLbl.topAnchor.constraint(equalTo: negPromptField.bottomAnchor, constant: 8),
            seedLbl.leadingAnchor.constraint(equalTo: cfgField.trailingAnchor, constant: 10),
            seedField.topAnchor.constraint(equalTo: seedLbl.bottomAnchor, constant: 2),
            seedField.leadingAnchor.constraint(equalTo: seedLbl.leadingAnchor),
            seedField.widthAnchor.constraint(equalToConstant: 110),
            
            diceBtn.centerYAnchor.constraint(equalTo: seedField.centerYAnchor),
            diceBtn.leadingAnchor.constraint(equalTo: seedField.trailingAnchor, constant: 4)
        ])
    }
    
    @objc private func randomizeA1111Seed() {
        seedField.stringValue = String(Int.random(in: 100_000_000...999_999_999))
    }
    
    private func layoutConstraints() {
        NSLayoutConstraint.activate([
            // Header Box
            headerBox.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            headerBox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            headerBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            headerBox.heightAnchor.constraint(equalToConstant: 58),
            
            thumbView.leadingAnchor.constraint(equalTo: headerBox.leadingAnchor, constant: 8),
            thumbView.centerYAnchor.constraint(equalTo: headerBox.centerYAnchor),
            thumbView.widthAnchor.constraint(equalToConstant: 42),
            thumbView.heightAnchor.constraint(equalToConstant: 42),
            
            fileNameLabel.leadingAnchor.constraint(equalTo: thumbView.trailingAnchor, constant: 10),
            fileNameLabel.topAnchor.constraint(equalTo: headerBox.topAnchor, constant: 10),
            
            fileInfoLabel.leadingAnchor.constraint(equalTo: fileNameLabel.leadingAnchor),
            fileInfoLabel.topAnchor.constraint(equalTo: fileNameLabel.bottomAnchor, constant: 2),
            
            changeImageButton.trailingAnchor.constraint(equalTo: headerBox.trailingAnchor, constant: -10),
            changeImageButton.centerYAnchor.constraint(equalTo: headerBox.centerYAnchor),
            
            // Inspect Box
            inspectBox.topAnchor.constraint(equalTo: headerBox.bottomAnchor, constant: 10),
            inspectBox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            inspectBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            inspectBox.heightAnchor.constraint(equalToConstant: 160),
            
            inspectStatusIcon.leadingAnchor.constraint(equalTo: inspectBox.leadingAnchor, constant: 10),
            inspectStatusIcon.topAnchor.constraint(equalTo: inspectBox.topAnchor, constant: 10),
            inspectStatusIcon.widthAnchor.constraint(equalToConstant: 18),
            inspectStatusIcon.heightAnchor.constraint(equalToConstant: 18),
            
            inspectStatusLabel.leadingAnchor.constraint(equalTo: inspectStatusIcon.trailingAnchor, constant: 6),
            inspectStatusLabel.centerYAnchor.constraint(equalTo: inspectStatusIcon.centerYAnchor),
            
            inspectBadge.trailingAnchor.constraint(equalTo: inspectBox.trailingAnchor, constant: -10),
            inspectBadge.centerYAnchor.constraint(equalTo: inspectStatusIcon.centerYAnchor),
            
            inspectScrollView.topAnchor.constraint(equalTo: inspectStatusIcon.bottomAnchor, constant: 8),
            inspectScrollView.leadingAnchor.constraint(equalTo: inspectBox.leadingAnchor, constant: 10),
            inspectScrollView.trailingAnchor.constraint(equalTo: inspectBox.trailingAnchor, constant: -10),
            inspectScrollView.bottomAnchor.constraint(equalTo: copyMetadataButton.topAnchor, constant: -8),
            
            copyMetadataButton.leadingAnchor.constraint(equalTo: inspectBox.leadingAnchor, constant: 10),
            copyMetadataButton.bottomAnchor.constraint(equalTo: inspectBox.bottomAnchor, constant: -8),
            
            loadIntoEditorButton.leadingAnchor.constraint(equalTo: copyMetadataButton.trailingAnchor, constant: 8),
            loadIntoEditorButton.bottomAnchor.constraint(equalTo: copyMetadataButton.bottomAnchor),
            
            // Inject Box
            injectBox.topAnchor.constraint(equalTo: inspectBox.bottomAnchor, constant: 10),
            injectBox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            injectBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            injectBox.heightAnchor.constraint(equalToConstant: 240),
            
            injectTitle.topAnchor.constraint(equalTo: injectBox.topAnchor, constant: 10),
            injectTitle.leadingAnchor.constraint(equalTo: injectBox.leadingAnchor, constant: 10),
            
            schemaSegment.trailingAnchor.constraint(equalTo: injectBox.trailingAnchor, constant: -10),
            schemaSegment.centerYAnchor.constraint(equalTo: injectTitle.centerYAnchor),
            
            civitaiContainer.topAnchor.constraint(equalTo: injectTitle.bottomAnchor, constant: 8),
            civitaiContainer.leadingAnchor.constraint(equalTo: injectBox.leadingAnchor, constant: 10),
            civitaiContainer.trailingAnchor.constraint(equalTo: injectBox.trailingAnchor, constant: -10),
            civitaiContainer.bottomAnchor.constraint(equalTo: injectBox.bottomAnchor, constant: -8),
            
            resetComfyButton.leadingAnchor.constraint(equalTo: civitaiContainer.leadingAnchor),
            resetComfyButton.topAnchor.constraint(equalTo: civitaiContainer.topAnchor),
            
            randomSeedButton.leadingAnchor.constraint(equalTo: resetComfyButton.trailingAnchor, constant: 6),
            randomSeedButton.topAnchor.constraint(equalTo: civitaiContainer.topAnchor),
            
            formatJSONButton.trailingAnchor.constraint(equalTo: civitaiContainer.trailingAnchor),
            formatJSONButton.topAnchor.constraint(equalTo: civitaiContainer.topAnchor),
            
            comfyScrollView.topAnchor.constraint(equalTo: resetComfyButton.bottomAnchor, constant: 4),
            comfyScrollView.leadingAnchor.constraint(equalTo: civitaiContainer.leadingAnchor),
            comfyScrollView.trailingAnchor.constraint(equalTo: civitaiContainer.trailingAnchor),
            comfyScrollView.bottomAnchor.constraint(equalTo: civitaiContainer.bottomAnchor),
            
            a1111Container.topAnchor.constraint(equalTo: injectTitle.bottomAnchor, constant: 8),
            a1111Container.leadingAnchor.constraint(equalTo: injectBox.leadingAnchor, constant: 10),
            a1111Container.trailingAnchor.constraint(equalTo: injectBox.trailingAnchor, constant: -10),
            a1111Container.bottomAnchor.constraint(equalTo: injectBox.bottomAnchor, constant: -8),
            
            // Export Box
            exportBox.topAnchor.constraint(equalTo: injectBox.bottomAnchor, constant: 10),
            exportBox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            exportBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            exportBox.heightAnchor.constraint(equalToConstant: 80),
            
            formatLabel.leadingAnchor.constraint(equalTo: exportBox.leadingAnchor, constant: 12),
            formatLabel.topAnchor.constraint(equalTo: exportBox.topAnchor, constant: 12),
            
            formatSegment.leadingAnchor.constraint(equalTo: formatLabel.trailingAnchor, constant: 8),
            formatSegment.centerYAnchor.constraint(equalTo: formatLabel.centerYAnchor),
            
            injectSaveButton.leadingAnchor.constraint(equalTo: exportBox.leadingAnchor, constant: 12),
            injectSaveButton.trailingAnchor.constraint(equalTo: exportBox.trailingAnchor, constant: -12),
            injectSaveButton.topAnchor.constraint(equalTo: formatSegment.bottomAnchor, constant: 8),
            injectSaveButton.heightAnchor.constraint(equalToConstant: 28),
            
            statusLabel.centerXAnchor.constraint(equalTo: exportBox.centerXAnchor),
            statusLabel.topAnchor.constraint(equalTo: injectSaveButton.bottomAnchor, constant: 3)
        ])
    }
    
    // Actions
    func loadFile(url: URL) {
        currentURL = url
        currentImage = NSImage(contentsOf: url)
        thumbView.image = currentImage
        
        let name = url.lastPathComponent
        fileNameLabel.stringValue = name
        
        if let img = currentImage {
            fileInfoLabel.stringValue = "\(Int(img.size.width)) × \(Int(img.size.height)) px  •  \(url.pathExtension.uppercased())"
        }
        
        formatSegment.selectedSegment = (url.pathExtension.lowercased() == "png") ? 1 : 0
        statusLabel.stringValue = ""
        
        inspectFile(url: url)
    }
    
    private func inspectFile(url: URL) {
        let ext = url.pathExtension.lowercased()
        var foundString: String? = nil
        var formatTag = "Clean Image"
        
        if ext == "png" {
            if let data = try? Data(contentsOf: url) {
                let chunks = readPNGTextChunks(data: data)
                for key in ["prompt", "parameters", "workflow"] {
                    if let raw = chunks[key], !raw.isEmpty {
                        foundString = raw
                        formatTag = "PNG '\(key)'"
                        break
                    }
                }
            }
        } else {
            if let comment = readJPEGUserComment(url: url), !comment.isEmpty {
                foundString = comment
                formatTag = "EXIF UserComment"
            }
        }
        
        detectedRaw = foundString
        
        if let raw = foundString {
            inspectStatusIcon.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
            inspectStatusIcon.contentTintColor = .systemGreen
            inspectStatusLabel.stringValue = "AI Metadata Found"
            inspectStatusLabel.textColor = .labelColor
            
            inspectBadge.stringValue = "  \(formatTag)  "
            inspectBadge.textColor = .systemGreen
            inspectBadge.layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.15).cgColor
            
            copyMetadataButton.isEnabled = true
            loadIntoEditorButton.isEnabled = true
            
            // Format JSON if possible
            if let data = raw.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data),
               let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]),
               let str = String(data: pretty, encoding: .utf8) {
                inspectTextView.string = str
            } else {
                inspectTextView.string = raw
            }
        } else {
            inspectStatusIcon.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
            inspectStatusIcon.contentTintColor = .secondaryLabelColor
            inspectStatusLabel.stringValue = "No AI Metadata Found"
            inspectStatusLabel.textColor = .secondaryLabelColor
            
            inspectBadge.stringValue = "  Clean Image  "
            inspectBadge.textColor = .secondaryLabelColor
            inspectBadge.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.15).cgColor
            
            inspectTextView.string = "This image does not contain any embedded AI generation parameters.\nYou can add new metadata below."
            copyMetadataButton.isEnabled = false
            loadIntoEditorButton.isEnabled = false
        }
    }
    
    @objc private func schemaChanged() {
        if schemaSegment.selectedSegment == 0 {
            civitaiContainer.isHidden = false
            a1111Container.isHidden = true
        } else {
            civitaiContainer.isHidden = true
            a1111Container.isHidden = false
        }
    }
    
    @objc private func changeImageClicked() {
        delegate?.didSelectFile(url: URL(fileURLWithPath: "")) // Trigger back to drop zone
    }
    
    @objc private func copyMetadataClicked() {
        guard let raw = detectedRaw else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(raw, forType: .string)
        statusLabel.stringValue = "✓ Copied metadata to clipboard!"
        statusLabel.textColor = .systemGreen
    }
    
    @objc private func loadIntoEditorClicked() {
        guard let raw = detectedRaw else { return }
        if let data = raw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]),
           let str = String(data: pretty, encoding: .utf8) {
            schemaSegment.selectedSegment = 0
            schemaChanged()
            comfyTextView.string = str
            statusLabel.stringValue = "✓ Loaded JSON into Civitai editor!"
            statusLabel.textColor = .systemGreen
        } else {
            schemaSegment.selectedSegment = 1
            schemaChanged()
            if raw.contains("Negative prompt:") {
                let parts = raw.components(separatedBy: "Negative prompt:")
                promptField.stringValue = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                if parts.count > 1 {
                    let rest = parts[1]
                    if rest.contains("Steps:") {
                        let negParts = rest.components(separatedBy: "Steps:")
                        negPromptField.stringValue = negParts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    } else {
                        negPromptField.stringValue = rest.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
            } else {
                promptField.stringValue = raw
            }
            statusLabel.stringValue = "✓ Loaded prompt into A1111 editor!"
            statusLabel.textColor = .systemGreen
        }
    }
    
    @objc private func resetComfyClicked() {
        comfyTextView.string = DEFAULT_CIVITAI_TEMPLATE
    }
    
    @objc private func randomSeedClicked() {
        guard let data = comfyTextView.string.data(using: .utf8),
              var dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let newSeed = Int.random(in: 100_000_000...999_999_999)
        for (k, v) in dict {
            if var node = v as? [String: Any],
               node["class_type"] as? String == "KSampler",
               var inputs = node["inputs"] as? [String: Any] {
                inputs["seed"] = newSeed
                node["inputs"] = inputs
                dict[k] = node
            }
        }
        if let pretty = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted]),
           let str = String(data: pretty, encoding: .utf8) {
            comfyTextView.string = str
            statusLabel.stringValue = "✓ New seed: \(newSeed)"
            statusLabel.textColor = .systemGreen
        }
    }
    
    @objc private func formatJSONClicked() {
        guard let data = comfyTextView.string.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted]),
              let str = String(data: pretty, encoding: .utf8) else {
            statusLabel.stringValue = "Invalid JSON syntax"
            statusLabel.textColor = .systemRed
            return
        }
        comfyTextView.string = str
        statusLabel.stringValue = "✓ JSON formatted successfully"
        statusLabel.textColor = .systemGreen
    }
    
    @objc private func injectSaveClicked() {
        guard let srcURL = currentURL else { return }
        
        let metaPayload: String
        if schemaSegment.selectedSegment == 0 {
            guard let data = comfyTextView.string.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data),
                  let compact = try? JSONSerialization.data(withJSONObject: obj, options: []),
                  let str = String(data: compact, encoding: .utf8) else {
                statusLabel.stringValue = "Error: Invalid JSON syntax"
                statusLabel.textColor = .systemRed
                return
            }
            metaPayload = str
        } else {
            let w = currentImage?.size.width ?? 768
            let h = currentImage?.size.height ?? 1024
            metaPayload = "\(promptField.stringValue)\nNegative prompt: \(negPromptField.stringValue)\nSteps: \(stepsField.stringValue), Sampler: \(samplerField.stringValue), CFG scale: \(cfgField.stringValue), Seed: \(seedField.stringValue), Size: \(Int(w))x\(Int(h)), Model: civitai_model"
        }
        
        let savePanel = NSSavePanel()
        savePanel.canCreateDirectories = true
        let defaultName = srcURL.deletingPathExtension().lastPathComponent + "_ai_metadata"
        if formatSegment.selectedSegment == 1 {
            savePanel.allowedContentTypes = [.png]
            savePanel.nameFieldStringValue = defaultName + ".png"
        } else {
            savePanel.allowedContentTypes = [.jpeg]
            savePanel.nameFieldStringValue = defaultName + ".jpg"
        }
        
        guard savePanel.runModal() == .OK, let dstURL = savePanel.url else { return }
        
        var success = false
        if formatSegment.selectedSegment == 1 {
            // PNG
            if srcURL.pathExtension.lowercased() == "png", let pngData = try? Data(contentsOf: srcURL) {
                let key = schemaSegment.selectedSegment == 0 ? "prompt" : "parameters"
                if let injected = injectPNGTextChunk(pngData: pngData, keyword: key, text: metaPayload) {
                    try? injected.write(to: dstURL)
                    success = true
                }
            } else {
                if let source = CGImageSourceCreateWithURL(srcURL as CFURL, nil),
                   let destination = CGImageDestinationCreateWithURL(dstURL as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImageFromSource(destination, source, 0, nil)
                    if CGImageDestinationFinalize(destination), let writtenData = try? Data(contentsOf: dstURL) {
                        let key = schemaSegment.selectedSegment == 0 ? "prompt" : "parameters"
                        if let injected = injectPNGTextChunk(pngData: writtenData, keyword: key, text: metaPayload) {
                            try? injected.write(to: dstURL)
                            success = true
                        }
                    }
                }
            }
        } else {
            // JPEG
            success = writeJPEGWithUserComment(sourceURL: srcURL, destinationURL: dstURL, comment: metaPayload)
        }
        
        if success {
            statusLabel.stringValue = "✓ Successfully saved: \(dstURL.lastPathComponent)"
            statusLabel.textColor = .systemGreen
            loadFile(url: dstURL)
        } else {
            statusLabel.stringValue = "Failed to save image"
            statusLabel.textColor = .systemRed
        }
    }
}

// MARK: - App Delegate & Window Controller

class AppDelegate: NSObject, NSApplicationDelegate, DropZoneDelegate {
    var window: NSWindow!
    var dropZoneView: DropZoneView!
    var editorView: EditorView!
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        let rect = NSRect(x: 200, y: 200, width: 760, height: 620)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "AI Metadata Injector"
        window.titleVisibility = .visible
        window.isReleasedWhenClosed = false
        window.center()
        
        dropZoneView = DropZoneView(frame: window.contentView!.bounds)
        dropZoneView.autoresizingMask = [.width, .height]
        dropZoneView.delegate = self
        
        editorView = EditorView(frame: window.contentView!.bounds)
        editorView.autoresizingMask = [.width, .height]
        editorView.delegate = self
        
        window.contentView?.addSubview(dropZoneView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    func didSelectFile(url: URL) {
        if url.path.isEmpty {
            // Reset to drop zone
            editorView.removeFromSuperview()
            window.contentView?.addSubview(dropZoneView)
        } else {
            // Show editor
            dropZoneView.removeFromSuperview()
            window.contentView?.addSubview(editorView)
            editorView.loadFile(url: url)
        }
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
