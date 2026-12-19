// NoFear — © 2026 Three Rocks Studios. All rights reserved.

import AppKit
import CoreGraphics
import CoreText
import Foundation
import Metal
import MetalKit
import simd

// MARK: - Preview Uniforms (160 bytes, exact match to NoFearShaders.metal)

struct NoFearPreviewUniforms {
    var resolution: SIMD2<Float>
    var time: Float
    var timeCursorChange: Float
    var currentCursor: SIMD4<Float>
    var previousCursor: SIMD4<Float>
    var backgroundColor: SIMD4<Float>
    var foregroundColor: SIMD4<Float>
    var irisColor: SIMD4<Float>
    var browColor: SIMD4<Float>
    var terminalCaretRect: SIMD4<Float>
    var styleIndex: Int32
    var browIntensity: Float
    var eyeScale: Float
    var eyeOpacity: Float
    var blinkEnabled: Int32
    var caretBlinkPhase: Float
    var directGazeWeight: Float
    var asciiPupilStyle: Int32 = AsciiPupilStyle.block.shaderValue
}

// MARK: - MetalEyeRenderer

@MainActor
final class MetalEyeRenderer: NSObject, MTKViewDelegate {
    var config: EyeConfiguration
    var previewTheme: PreviewTheme
    var showTerminalText: Bool

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let shaderLibrary: MTLLibrary?
    private let pipelineState: MTLRenderPipelineState?

    private var darkCleanTexture: MTLTexture?
    private var lightCleanTexture: MTLTexture?
    private var darkTerminalTexture: MTLTexture?
    private var lightTerminalTexture: MTLTexture?
    private var texturePixelSize: CGSize = .zero
    private var textureBackingScale: CGFloat = 2.0

    // Cell grid metrics (in drawable pixels) for authentic click-to-move-caret saccades
    private var cellOriginPx: CGPoint = CGPoint(x: 36, y: 88)
    private var cellSizePx: CGSize = CGSize(width: 15.6, height: 30.0)
    private var terminalBottomPadPx: CGFloat = 68.0
    private var defaultCaretCell: (col: Int, row: Int) = (4, 10)
    private var activeCaretRectPx: CGRect = CGRect(x: 96, y: 388, width: 15.6, height: 26.0)

    // Animation & cursor tracking state (never disabled for Reduce Motion)
    private let startTime: CFTimeInterval = CACurrentMediaTime()
    private var lastFrameTime: CFTimeInterval = CACurrentMediaTime()
    private var lastScreenMouse: NSPoint = NSEvent.mouseLocation
    private var lastClickScreenMouse: NSPoint? = nil
    private var isHoldingClickTarget: Bool = false

    private var smoothedPointerPx: SIMD2<Float>? = nil
    private var prevCursorPx: SIMD2<Float> = SIMD2<Float>(400, 300)
    private var currCursorPx: SIMD2<Float> = SIMD2<Float>(400, 300)
    private var timeCursorChange: Float = -10.0
    private var hasInitializedCursor: Bool = false

    init?(
        metalView: MTKView,
        config: EyeConfiguration,
        previewTheme: PreviewTheme,
        showTerminalText: Bool = false
    ) {
        guard let device = metalView.device ?? MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else {
            return nil
        }

        self.device = device
        self.commandQueue = commandQueue
        self.shaderLibrary = Self.loadShaderLibrary(device: device)
        self.pipelineState = Self.makePreviewPipeline(device: device, library: self.shaderLibrary)
        self.config = config
        self.previewTheme = previewTheme
        self.showTerminalText = showTerminalText

        super.init()

        self.darkCleanTexture = Self.makeCleanTexture(device: device, theme: .dark)
        self.lightCleanTexture = Self.makeCleanTexture(device: device, theme: .light)

        metalView.device = device
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.framebufferOnly = true
        metalView.enableSetNeedsDisplay = false
        metalView.isPaused = false
        metalView.preferredFramesPerSecond = NSApp.isActive ? 60 : 30
        metalView.delegate = self

        let initialSize = metalView.drawableSize
        if showTerminalText && initialSize.width > 1 && initialSize.height > 1 {
            let scale = metalView.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            rebuildTerminalTexturesIfNeeded(pixelSize: initialSize, backingScale: scale)
        }
    }

    /// Loads `default.metallib` if compiled offline with required entry points, otherwise compiles
    /// bundled `NoFearShaders.metal` at runtime via the Metal GPU driver.
    nonisolated static func loadShaderLibrary(device: MTLDevice) -> MTLLibrary? {
        if let defaultLib = device.makeDefaultLibrary(),
           defaultLib.makeFunction(name: "nofearPreviewFragment") != nil,
           defaultLib.makeFunction(name: "nofearDockFragment") != nil {
            return defaultLib
        }

        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: "NoFearShaders", withExtension: "metal"),
            Bundle.main.url(forResource: "NoFearShaders", withExtension: "metal", subdirectory: "Shaders"),
            fallbackMetalSourceURL()
        ]

        guard let url = candidateURLs.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }

        do {
            return try device.makeLibrary(source: source, options: nil)
        } catch {
            NSLog("NoFear: Metal runtime compilation failed: %@", error.localizedDescription)
            return nil
        }
    }

    nonisolated private static func fallbackMetalSourceURL() -> URL {
        let thisFile = URL(fileURLWithPath: #filePath)
        return thisFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Shaders", isDirectory: true)
            .appendingPathComponent("NoFearShaders.metal")
    }

    private static func makePreviewPipeline(device: MTLDevice, library: MTLLibrary?) -> MTLRenderPipelineState? {
        guard let library,
              let vertexFn = library.makeFunction(name: "nofear_vertex"),
              let fragmentFn = library.makeFunction(name: "nofearPreviewFragment") else {
            return nil
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vertexFn
        desc.fragmentFunction = fragmentFn
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? device.makeRenderPipelineState(descriptor: desc)
    }

    // MARK: - Offscreen Retina Thumbnail Generator

    private struct ThumbnailRenderContext {
        let device: MTLDevice
        let commandQueue: MTLCommandQueue
        let pipelineState: MTLRenderPipelineState
        let backdropCleanTexture: MTLTexture
        let darkBackdropCleanTexture: MTLTexture
        let colorSpace: CGColorSpace
    }

    private static var thumbnailContext: ThumbnailRenderContext?
    private static var cachedThumbnails: [EyeStyle: NSImage]?

    /// Renders (and caches) crisp Retina (`160×92` px / `80×46` pt) visual thumbnails for all 7
    /// `EyeStyle` variants directly through the live `nofearPreviewFragment` Metal pipeline on a
    /// high-contrast brushed-silver (`#E4E8F0`) backdrop so all 7 dark-ink and shaded silhouettes
    /// remain razor-sharp regardless of Dark or Light terminal preview mode.
    static func renderThumbnails(for previewTheme: PreviewTheme = .light) -> [EyeStyle: NSImage] {
        _ = previewTheme
        if let cached = cachedThumbnails, cached.count == EyeStyle.allCases.count {
            return cached
        }

        guard let ctx = ensureThumbnailContext() else {
            return [:]
        }

        let pixelWidth = 160
        let pixelHeight = 92
        let pointSize = NSSize(width: 80, height: 46)
        let bytesPerRow = pixelWidth * 4
        let byteCount = bytesPerRow * pixelHeight

        // Crisp brushed-silver backdrop (#E4E8F0) echoing the Brushed Titanium App Icon for the
        // 7 illustrated styles, plus sleek dark terminal (#161B22) for the CRT phosphor ASCII style.
        let lightBgSRGB = SIMD3<Float>(228.0 / 255.0, 232.0 / 255.0, 240.0 / 255.0) // #E4E8F0
        let lightFgSRGB = SIMD3<Float>(24.0 / 255.0, 28.0 / 255.0, 36.0 / 255.0)    // #181C24
        let darkBgSRGB  = SIMD3<Float>(22.0 / 255.0, 27.0 / 255.0, 34.0 / 255.0)    // #161B22
        let darkFgSRGB  = SIMD3<Float>(230.0 / 255.0, 237.0 / 255.0, 243.0 / 255.0) // #E6EDF3

        let lightClearColor = MTLClearColor(
            red: Double(lightBgSRGB.x),
            green: Double(lightBgSRGB.y),
            blue: Double(lightBgSRGB.z),
            alpha: 1.0
        )
        let darkClearColor = MTLClearColor(
            red: Double(darkBgSRGB.x),
            green: Double(darkBgSRGB.y),
            blue: Double(darkBgSRGB.z),
            alpha: 1.0
        )

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: pixelWidth,
            height: pixelHeight,
            mipmapped: false
        )
        texDesc.usage = [.renderTarget, .shaderRead]
        texDesc.storageMode = ctx.device.hasUnifiedMemory ? .shared : .managed

        guard let commandBuffer = ctx.commandQueue.makeCommandBuffer() else {
            return [:]
        }

        var targets: [(EyeStyle, MTLTexture)] = []
        targets.reserveCapacity(EyeStyle.allCases.count)

        for style in EyeStyle.allCases {
            guard let targetTex = ctx.device.makeTexture(descriptor: texDesc) else { continue }
            let isAscii = (style == .cowsayEyesAscii)
            let bgSRGB = isAscii ? darkBgSRGB : lightBgSRGB
            let fgSRGB = isAscii ? darkFgSRGB : lightFgSRGB
            let cleanTexture = isAscii ? ctx.darkBackdropCleanTexture : ctx.backdropCleanTexture

            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = targetTex
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = isAscii ? darkClearColor : lightClearColor

            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { continue }

            let stockIris = style.defaultIrisColor.simd3
            let stockBrow = style.defaultBrowColor.simd3

            // Neutral alert forward gaze (`currValid = false`, `time = 0`, `blinkEnabled = 0`),
            // stock colors (`.w = 0`), tuned contrast so all 8 silhouettes read instantaneously.
            var uniforms = NoFearPreviewUniforms(
                resolution: SIMD2<Float>(Float(pixelWidth), Float(pixelHeight)),
                time: 0.0,
                timeCursorChange: 0.0,
                currentCursor: .zero,
                previousCursor: .zero,
                backgroundColor: SIMD4<Float>(bgSRGB.x, bgSRGB.y, bgSRGB.z, 1.0),
                foregroundColor: SIMD4<Float>(fgSRGB.x, fgSRGB.y, fgSRGB.z, 1.0),
                irisColor: SIMD4<Float>(stockIris.x, stockIris.y, stockIris.z, 0.0),
                browColor: SIMD4<Float>(stockBrow.x, stockBrow.y, stockBrow.z, 0.0),
                terminalCaretRect: .zero,
                styleIndex: Int32(style.shaderIndex),
                browIntensity: isAscii ? 1.38 : 1.40,
                eyeScale: thumbnailEyeScale(for: style),
                eyeOpacity: isAscii ? 1.18 : 1.20,
                blinkEnabled: 0,
                caretBlinkPhase: 0.0,
                directGazeWeight: 0.0,
                asciiPupilStyle: AsciiPupilStyle.block.shaderValue
            )

            encoder.setRenderPipelineState(ctx.pipelineState)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<NoFearPreviewUniforms>.stride, index: 0)
            encoder.setFragmentTexture(cleanTexture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()

            targets.append((style, targetTex))
        }

        if !ctx.device.hasUnifiedMemory, let blit = commandBuffer.makeBlitCommandEncoder() {
            for (_, texture) in targets where texture.storageMode == .managed {
                blit.synchronize(resource: texture)
            }
            blit.endEncoding()
        }

        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        let bitmapInfo = CGBitmapInfo(
            rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        )
        var readback = [UInt8](repeating: 0, count: byteCount)
        var rendered: [EyeStyle: NSImage] = [:]
        rendered.reserveCapacity(targets.count)

        for (style, texture) in targets {
            readback.withUnsafeMutableBytes { rawBuf in
                if let ptr = rawBuf.baseAddress {
                    texture.getBytes(
                        ptr,
                        bytesPerRow: bytesPerRow,
                        from: MTLRegionMake2D(0, 0, pixelWidth, pixelHeight),
                        mipmapLevel: 0
                    )
                }
            }

            let data = Data(readback)
            guard let provider = CGDataProvider(data: data as CFData),
                  let cgImage = CGImage(
                    width: pixelWidth,
                    height: pixelHeight,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: bytesPerRow,
                    space: ctx.colorSpace,
                    bitmapInfo: bitmapInfo,
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: true,
                    intent: .defaultIntent
                  ) else {
                continue
            }

            rendered[style] = NSImage(cgImage: cgImage, size: pointSize)
        }

        if rendered.count == EyeStyle.allCases.count {
            cachedThumbnails = rendered
        }
        return rendered
    }

    private static func ensureThumbnailContext() -> ThumbnailRenderContext? {
        if let existing = thumbnailContext {
            return existing
        }
        guard let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue(),
              let library = loadShaderLibrary(device: device),
              let pipelineState = makePreviewPipeline(device: device, library: library),
              let backdropClean = makeSolidTexture(device: device, bgra: [240, 232, 228, 255]),
              let darkBackdropClean = makeSolidTexture(device: device, bgra: [34, 27, 22, 255]) else {
            return nil
        }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let context = ThumbnailRenderContext(
            device: device,
            commandQueue: commandQueue,
            pipelineState: pipelineState,
            backdropCleanTexture: backdropClean,
            darkBackdropCleanTexture: darkBackdropClean,
            colorSpace: colorSpace
        )
        thumbnailContext = context
        return context
    }

    /// Tuned per-style scale so all 7 pairs fill their `160×92` Retina tiles generously
    /// with crisp silhouette/iris readability and zero edge clipping even at minimum window width.
    private static func thumbnailEyeScale(for style: EyeStyle) -> Float {
        switch style {
        case .cowsayEyesRed, .cowsayEyes, .cowsayEyesNofear:
            return 1.28
        case .nofearTwin:
            return 1.26
        case .nofearPerspective, .nofearPerspectiveRight:
            return 1.24
        case .nofearCocked:
            return 1.10
        case .cowsayEyesAscii:
            return 1.32
        }
    }

    // MARK: - Click-to-Move Simulated Ghostty Caret

    func handleClick(atViewPoint viewPoint: NSPoint, in view: MTKView) {
        let bounds = view.bounds
        guard bounds.width > 1, bounds.height > 1 else { return }

        let drawableW = max(CGFloat(view.drawableSize.width), bounds.width)
        let drawableH = max(CGFloat(view.drawableSize.height), bounds.height)
        let scaleX = drawableW / bounds.width
        let scaleY = drawableH / bounds.height

        // Convert AppKit view coords (Y-up unless flipped) to Metal top-left pixel coords.
        let pxX = viewPoint.x * scaleX
        let pxY = view.isFlipped ? (viewPoint.y * scaleY) : ((bounds.height - viewPoint.y) * scaleY)

        let targetCenter: SIMD2<Float>
        if showTerminalText {
            // Snap simulated Ghostty block cursor cleanly to character grid within safe padding.
            let col = max(0, Int(((pxX - cellOriginPx.x) / max(cellSizePx.width, 4.0)).rounded(.down)))
            let row = max(0, Int(((pxY - cellOriginPx.y) / max(cellSizePx.height, 8.0)).rounded(.down)))
            let maxY = max(cellOriginPx.y, drawableH - terminalBottomPadPx - cellSizePx.height)
            let snappedX = min(max(cellOriginPx.x + CGFloat(col) * cellSizePx.width, cellOriginPx.x), drawableW - cellSizePx.width - 8.0)
            let snappedY = min(max(cellOriginPx.y + CGFloat(row) * cellSizePx.height, cellOriginPx.y), maxY)

            activeCaretRectPx = CGRect(
                x: snappedX,
                y: snappedY,
                width: cellSizePx.width,
                height: cellSizePx.height * 0.86
            )

            targetCenter = SIMD2<Float>(
                Float(activeCaretRectPx.midX),
                Float(activeCaretRectPx.midY)
            )
        } else {
            targetCenter = SIMD2<Float>(Float(pxX), Float(pxY))
        }
        let now = Float(CACurrentMediaTime() - startTime)

        prevCursorPx = smoothedPointerPx ?? currCursorPx
        currCursorPx = targetCenter
        smoothedPointerPx = targetCenter
        timeCursorChange = now
        isHoldingClickTarget = true
        lastClickScreenMouse = NSEvent.mouseLocation
        hasInitializedCursor = true
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        guard showTerminalText, size.width > 1, size.height > 1 else { return }
        let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        rebuildTerminalTexturesIfNeeded(pixelSize: size, backingScale: scale)
    }

    func draw(in view: MTKView) {
        let nowWall = CACurrentMediaTime()
        let dt = Float(min(max(nowWall - lastFrameTime, 1.0 / 240.0), 0.1))
        lastFrameTime = nowWall
        let elapsed = Float(nowWall - startTime)

        let drawableSize = view.drawableSize
        guard drawableSize.width > 1, drawableSize.height > 1 else { return }

        if showTerminalText {
            let backingScale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            rebuildTerminalTexturesIfNeeded(pixelSize: drawableSize, backingScale: backingScale)
        }

        // Update smooth global + local pointer tracking.
        updatePointerTracking(in: view, drawableSize: drawableSize, elapsed: elapsed, dt: dt)

        let bgSRGB: SIMD3<Float>
        let fgSRGB: SIMD3<Float>
        let terminalTexture: MTLTexture?

        switch previewTheme {
        case .dark:
            bgSRGB = SIMD3<Float>(23.0 / 255.0, 27.0 / 255.0, 33.0 / 255.0)    // #171B21
            fgSRGB = SIMD3<Float>(230.0 / 255.0, 237.0 / 255.0, 243.0 / 255.0) // #E6EDF3
            view.clearColor = MTLClearColor(red: Double(bgSRGB.x), green: Double(bgSRGB.y), blue: Double(bgSRGB.z), alpha: 1.0)
            terminalTexture = showTerminalText ? darkTerminalTexture : darkCleanTexture
        case .light:
            bgSRGB = SIMD3<Float>(245.0 / 255.0, 247.0 / 255.0, 250.0 / 255.0) // #F5F7FA
            fgSRGB = SIMD3<Float>(36.0 / 255.0, 41.0 / 255.0, 47.0 / 255.0)    // #24292F
            view.clearColor = MTLClearColor(red: Double(bgSRGB.x), green: Double(bgSRGB.y), blue: Double(bgSRGB.z), alpha: 1.0)
            terminalTexture = showTerminalText ? lightTerminalTexture : lightCleanTexture
        }

        guard let pipelineState,
              let terminalTexture,
              let descriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }

        let clampedCfg = config.clamped()
        let activeAdj = clampedCfg.adjustments(for: previewTheme)
        let irisRGB = activeAdj.effectiveIrisColor(for: clampedCfg.style).simd3
        let useCustomIris: Float = activeAdj.customIrisColor != nil ? 1.0 : 0.0
        let browRGB = activeAdj.effectiveBrowColor(for: clampedCfg.style).simd3
        let useCustomBrow: Float = activeAdj.customBrowColor != nil ? 1.0 : 0.0

        // Only show the simulated Ghostty block caret when sample terminal text is toggled ON.
        let caretRectUniform: SIMD4<Float>
        let caretBlinkPhase: Float
        if showTerminalText {
            let caretAge = max(0.0, elapsed - timeCursorChange)
            caretBlinkPhase = (caretAge < 0.65)
                ? 1.0
                : Float(0.5 + 0.5 * cos(Double(elapsed) * 4.2))
            caretRectUniform = SIMD4<Float>(
                Float(activeCaretRectPx.minX),
                Float(activeCaretRectPx.minY),
                Float(activeCaretRectPx.width),
                Float(activeCaretRectPx.height)
            )
        } else {
            caretRectUniform = SIMD4<Float>(0.0, 0.0, 0.0, 0.0)
            caretBlinkPhase = 0.0
        }

        // Encode cursor centers as tiny valid Ghostty cursor rects (caretCenter(rect) == center)
        // while keeping visual block-caret protection tied strictly to `terminalCaretRect`.
        let currRect = SIMD4<Float>(currCursorPx.x - 0.5, currCursorPx.y + 0.5, 1.0, 1.0)
        let prevRect = SIMD4<Float>(prevCursorPx.x - 0.5, prevCursorPx.y + 0.5, 1.0, 1.0)

        var uniforms = NoFearPreviewUniforms(
            resolution: SIMD2<Float>(Float(drawableSize.width), Float(drawableSize.height)),
            time: elapsed,
            timeCursorChange: timeCursorChange,
            currentCursor: currRect,
            previousCursor: prevRect,
            backgroundColor: SIMD4<Float>(bgSRGB.x, bgSRGB.y, bgSRGB.z, 1.0),
            foregroundColor: SIMD4<Float>(fgSRGB.x, fgSRGB.y, fgSRGB.z, 1.0),
            irisColor: SIMD4<Float>(irisRGB.x, irisRGB.y, irisRGB.z, useCustomIris),
            browColor: SIMD4<Float>(browRGB.x, browRGB.y, browRGB.z, useCustomBrow),
            terminalCaretRect: caretRectUniform,
            styleIndex: Int32(clampedCfg.style.shaderIndex),
            browIntensity: Float(activeAdj.browIntensity),
            eyeScale: Float(activeAdj.eyeScale),
            eyeOpacity: Float(activeAdj.eyeOpacity),
            blinkEnabled: activeAdj.blinkMode.shaderValue,
            caretBlinkPhase: caretBlinkPhase,
            directGazeWeight: 0.0,
            asciiPupilStyle: activeAdj.asciiPupil.shaderValue
        )

        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<NoFearPreviewUniforms>.stride, index: 0)
        encoder.setFragmentTexture(terminalTexture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: - Pointer Tracking

    private func updatePointerTracking(in view: MTKView, drawableSize: CGSize, elapsed: Float, dt: Float) {
        let w = Float(drawableSize.width)
        let h = Float(drawableSize.height)

        if !hasInitializedCursor {
            let initialCenter = showTerminalText
                ? SIMD2<Float>(Float(activeCaretRectPx.midX), Float(activeCaretRectPx.midY))
                : SIMD2<Float>(w * 0.48, h * 0.52)
            currCursorPx = initialCenter
            prevCursorPx = initialCenter
            smoothedPointerPx = initialCenter
            timeCursorChange = -1.5
            hasInitializedCursor = true
        }

        let screenMouse = NSEvent.mouseLocation
        let mouseDelta = hypot(screenMouse.x - lastScreenMouse.x, screenMouse.y - lastScreenMouse.y)

        if isHoldingClickTarget {
            if let clickPt = lastClickScreenMouse {
                let movedSinceClick = hypot(screenMouse.x - clickPt.x, screenMouse.y - clickPt.y)
                if movedSinceClick > 8.0 {
                    isHoldingClickTarget = false
                }
            } else {
                isHoldingClickTarget = false
            }
        }

        if mouseDelta > 0.5 && !isHoldingClickTarget, let window = view.window {
            lastScreenMouse = screenMouse
            let winPoint = window.convertPoint(fromScreen: screenMouse)
            let viewPoint = view.convert(winPoint, from: nil)
            let bounds = view.bounds
            if bounds.width > 1 && bounds.height > 1 {
                let sx = Float(drawableSize.width / bounds.width)
                let sy = Float(drawableSize.height / bounds.height)
                let rawPx = SIMD2<Float>(
                    Float(viewPoint.x) * sx,
                    Float(view.isFlipped ? viewPoint.y : (bounds.height - viewPoint.y)) * sy
                )
                // Clamp generously outside bounds so eyes track smoothly even outside the window.
                let targetPx = SIMD2<Float>(
                    min(max(rawPx.x, -w * 1.25), w * 2.25),
                    min(max(rawPx.y, -h * 1.25), h * 2.25)
                )

                let alpha = 1.0 - exp(-dt * 20.0)
                if let prevSmooth = smoothedPointerPx {
                    smoothedPointerPx = prevSmooth + (targetPx - prevSmooth) * alpha
                } else {
                    smoothedPointerPx = targetPx
                }

                if let smooth = smoothedPointerPx {
                    prevCursorPx = smooth
                    currCursorPx = smooth
                    timeCursorChange = elapsed
                }
            }
        } else if !isHoldingClickTarget, let window = view.window, let smooth = smoothedPointerPx {
            // Let pointer finish settling smoothly for ~0.25s after mouse stops, then allow natural idle gaze.
            let sinceMove = elapsed - timeCursorChange
            if sinceMove < 0.25 {
                let winPoint = window.convertPoint(fromScreen: screenMouse)
                let viewPoint = view.convert(winPoint, from: nil)
                let bounds = view.bounds
                if bounds.width > 1 && bounds.height > 1 {
                    let sx = Float(drawableSize.width / bounds.width)
                    let sy = Float(drawableSize.height / bounds.height)
                    let targetPx = SIMD2<Float>(
                        min(max(Float(viewPoint.x) * sx, -w * 1.25), w * 2.25),
                        min(max(Float(view.isFlipped ? viewPoint.y : (bounds.height - viewPoint.y)) * sy, -h * 1.25), h * 2.25)
                    )
                    let alpha = 1.0 - exp(-dt * 18.0)
                    let nextSmooth = smooth + (targetPx - smooth) * alpha
                    smoothedPointerPx = nextSmooth
                    prevCursorPx = nextSmooth
                    currCursorPx = nextSmooth
                }
            }
        }
    }

    // MARK: - Solid Clean Preview Textures & Optional Simulated Ghostty Terminal Textures

    private static func makeCleanTexture(device: MTLDevice, theme: PreviewTheme) -> MTLTexture? {
        let bgra: [UInt8] = (theme == .dark)
            ? [33, 27, 23, 255]    // #171B21 in BGRA8Unorm
            : [250, 247, 245, 255] // #F5F7FA in BGRA8Unorm
        return makeSolidTexture(device: device, bgra: bgra)
    }

    private static func makeSolidTexture(device: MTLDevice, bgra: [UInt8]) -> MTLTexture? {
        let size = 8
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * size)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            pixels[i] = bgra[0]
            pixels[i + 1] = bgra[1]
            pixels[i + 2] = bgra[2]
            pixels[i + 3] = bgra[3]
        }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: size,
            height: size,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = device.hasUnifiedMemory ? .shared : .managed

        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        pixels.withUnsafeBytes { rawBuf in
            if let ptr = rawBuf.baseAddress {
                texture.replace(
                    region: MTLRegionMake2D(0, 0, size, size),
                    mipmapLevel: 0,
                    withBytes: ptr,
                    bytesPerRow: bytesPerRow
                )
            }
        }
        return texture
    }

    private func rebuildTerminalTexturesIfNeeded(pixelSize: CGSize, backingScale: CGFloat) {
        let targetW = max(Int(pixelSize.width.rounded()), 64)
        let targetH = max(Int(pixelSize.height.rounded()), 64)
        let roundedSize = CGSize(width: targetW, height: targetH)

        if darkTerminalTexture != nil,
           lightTerminalTexture != nil,
           texturePixelSize == roundedSize,
           abs(textureBackingScale - backingScale) < 0.05 {
            return
        }

        texturePixelSize = roundedSize
        textureBackingScale = backingScale

        darkTerminalTexture = makeTerminalTexture(width: targetW, height: targetH, backingScale: backingScale, theme: .dark)
        lightTerminalTexture = makeTerminalTexture(width: targetW, height: targetH, backingScale: backingScale, theme: .light)
    }

    private struct TerminalSpan {
        let text: String
        let color: NSColor
    }

    private func makeTerminalTexture(width: Int, height: Int, backingScale: CGFloat, theme: PreviewTheme) -> MTLTexture? {
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        let rendered: Bool = pixels.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let basePtr = rawBuf.baseAddress,
                  let ctx = CGContext(
                    data: basePtr,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }

            let isDark = (theme == .dark)
            let bgColor = isDark
                ? NSColor(srgbRed: 23.0 / 255.0, green: 27.0 / 255.0, blue: 33.0 / 255.0, alpha: 1.0)
                : NSColor(srgbRed: 245.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0, alpha: 1.0)

            ctx.setFillColor(bgColor.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.setAllowsFontSmoothing(true)
            ctx.setShouldSmoothFonts(true)
            ctx.setAllowsFontSubpixelPositioning(true)
            ctx.setShouldSubpixelPositionFonts(true)

            let scale = max(backingScale, 1.0)
            let fontSize = max(11.0, min(12.5, CGFloat(height) / (scale * 26.0))) * scale
            let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            let boldFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold)

            let fg     = isDark ? NSColor(srgbRed: 0.902, green: 0.929, blue: 0.953, alpha: 1.0)
                                : NSColor(srgbRed: 0.141, green: 0.161, blue: 0.184, alpha: 1.0)
            let muted  = isDark ? NSColor(srgbRed: 0.545, green: 0.580, blue: 0.620, alpha: 1.0)
                                : NSColor(srgbRed: 0.431, green: 0.467, blue: 0.506, alpha: 1.0)
            let green  = isDark ? NSColor(srgbRed: 0.494, green: 0.906, blue: 0.529, alpha: 1.0)
                                : NSColor(srgbRed: 0.067, green: 0.388, blue: 0.161, alpha: 1.0)
            let blue   = isDark ? NSColor(srgbRed: 0.475, green: 0.753, blue: 1.000, alpha: 1.0)
                                : NSColor(srgbRed: 0.020, green: 0.314, blue: 0.682, alpha: 1.0)
            let cyan   = isDark ? NSColor(srgbRed: 0.647, green: 0.839, blue: 1.000, alpha: 1.0)
                                : NSColor(srgbRed: 0.039, green: 0.188, blue: 0.412, alpha: 1.0)
            let red    = isDark ? NSColor(srgbRed: 1.000, green: 0.482, blue: 0.447, alpha: 1.0)
                                : NSColor(srgbRed: 0.812, green: 0.133, blue: 0.180, alpha: 1.0)
            let amber  = isDark ? NSColor(srgbRed: 0.824, green: 0.600, blue: 0.133, alpha: 1.0)
                                : NSColor(srgbRed: 0.604, green: 0.404, blue: 0.000, alpha: 1.0)
            let purple = isDark ? NSColor(srgbRed: 0.824, green: 0.659, blue: 1.000, alpha: 1.0)
                                : NSColor(srgbRed: 0.510, green: 0.314, blue: 0.875, alpha: 1.0)

            let lines: [[TerminalSpan]] = [
                [TerminalSpan(text: "~ ", color: blue), TerminalSpan(text: "❯ ", color: green), TerminalSpan(text: "ghostty ", color: fg), TerminalSpan(text: "+version", color: cyan)],
                [TerminalSpan(text: "Ghostty 1.4.0 ", color: fg), TerminalSpan(text: "(macOS Metal • custom-shader active)", color: muted)],
                [],
                [TerminalSpan(text: "~ ", color: blue), TerminalSpan(text: "❯ ", color: green), TerminalSpan(text: "cat ", color: fg), TerminalSpan(text: "~/.config/ghostty/config", color: cyan)],
                [TerminalSpan(text: "font-family ", color: blue), TerminalSpan(text: "= ", color: muted), TerminalSpan(text: "SF Mono", color: cyan)],
                [TerminalSpan(text: "font-size ", color: blue), TerminalSpan(text: "= ", color: muted), TerminalSpan(text: "13", color: amber)],
                [TerminalSpan(text: "# >>> nofear (managed by NoFear.app)", color: muted)],
                [TerminalSpan(text: "custom-shader ", color: blue), TerminalSpan(text: "= ", color: muted), TerminalSpan(text: "shaders/nofear-active.glsl", color: green)],
                [TerminalSpan(text: "# <<< nofear", color: muted)],
                [],
                [TerminalSpan(text: "~ ", color: blue), TerminalSpan(text: "❯ ", color: green), TerminalSpan(text: "git ", color: fg), TerminalSpan(text: "status -sb", color: cyan)],
                [TerminalSpan(text: "## ", color: muted), TerminalSpan(text: "main", color: green), TerminalSpan(text: "...", color: muted), TerminalSpan(text: "origin/main", color: red)],
                [TerminalSpan(text: " M ", color: amber), TerminalSpan(text: "NoFear/Shaders/NoFearShaders.metal", color: fg)],
                [TerminalSpan(text: " M ", color: amber), TerminalSpan(text: "NoFear/Core/MetalEyeRenderer.swift", color: fg)],
                [],
                [TerminalSpan(text: "~ ", color: blue), TerminalSpan(text: "❯ ", color: green), TerminalSpan(text: "swift ", color: fg), TerminalSpan(text: "test ", color: purple), TerminalSpan(text: "--filter ", color: cyan), TerminalSpan(text: "NoFearEngine", color: fg)],
                [TerminalSpan(text: "✔ ", color: green), TerminalSpan(text: "All 14 GLSL shaders verified via glslangValidator (0.04s)", color: muted)],
                [TerminalSpan(text: "~ ", color: blue), TerminalSpan(text: "❯ ", color: green)]
            ]

            let sampleGlyph = NSAttributedString(string: "M", attributes: [.font: font])
            let sampleLine = CTLineCreateWithAttributedString(sampleGlyph)
            let charWidth = max(CGFloat(CTLineGetTypographicBounds(sampleLine, nil, nil, nil)), fontSize * 0.60)
            let lineHeight = ceil(fontSize * 1.36)
            let padX = floor(18.0 * scale)
            let padTop = floor(44.0 * scale)
            let padBottom = floor(18.0 * scale)

            self.cellOriginPx = CGPoint(x: padX, y: padTop)
            self.cellSizePx = CGSize(width: charWidth, height: lineHeight)
            self.terminalBottomPadPx = padBottom

            // Draw lines top-to-bottom within safe area (clears both top-left and top-right preview pills).
            let usableHeight = max(lineHeight, CGFloat(height) - padTop - padBottom)
            let maxVisibleRows = max(1, Int(usableHeight / lineHeight))
            let visibleLines: [[TerminalSpan]]
            if maxVisibleRows >= lines.count {
                visibleLines = lines
            } else if maxVisibleRows == 1 {
                visibleLines = [lines.last ?? []]
            } else {
                visibleLines = Array(lines.prefix(maxVisibleRows - 1)) + [lines.last ?? []]
            }
            let lastPromptRow = max(0, visibleLines.count - 1)

            for (idx, spans) in visibleLines.enumerated() {
                if spans.isEmpty { continue }
                let attr = NSMutableAttributedString()
                for (spanIdx, span) in spans.enumerated() {
                    let f = (spanIdx == 1 && span.text == "❯ ") ? boldFont : font
                    attr.append(NSAttributedString(string: span.text, attributes: [
                        .font: f,
                        .foregroundColor: span.color
                    ]))
                }
                let ctLine = CTLineCreateWithAttributedString(attr)
                // Baseline Y in CG bottom-left coords corresponding to Metal top-down row `idx`.
                let rowTopFromTop = padTop + CGFloat(idx) * lineHeight
                let baselineFromTop = rowTopFromTop + fontSize * 0.92
                let cgBaselineY = CGFloat(height) - baselineFromTop

                ctx.textPosition = CGPoint(x: padX, y: cgBaselineY)
                CTLineDraw(ctLine, ctx)
            }

            // Set default simulated block caret position right after the final `~ ❯ ` prompt if not clicked yet.
            if !self.isHoldingClickTarget {
                let promptCols = 4 // "~ ❯ "
                let caretX = padX + CGFloat(promptCols) * charWidth
                let caretY = padTop + CGFloat(lastPromptRow) * lineHeight
                self.activeCaretRectPx = CGRect(
                    x: caretX,
                    y: caretY,
                    width: charWidth,
                    height: lineHeight * 0.86
                )
            }
            return true
        }

        guard rendered else { return nil }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = device.hasUnifiedMemory ? .shared : .managed

        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        pixels.withUnsafeBytes { rawBuf in
            if let ptr = rawBuf.baseAddress {
                texture.replace(
                    region: MTLRegionMake2D(0, 0, width, height),
                    mipmapLevel: 0,
                    withBytes: ptr,
                    bytesPerRow: bytesPerRow
                )
            }
        }
        return texture
    }
}
