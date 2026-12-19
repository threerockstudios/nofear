// NoFear — © 2026 Three Rocks Studios. All rights reserved.

import AppKit
import CoreGraphics
import Foundation
import Metal
import simd

// MARK: - Dock Uniforms (48 bytes, exact match to NoFearShaders.metal)

struct NoFearDockUniforms {
    var resolution: SIMD2<Float>
    var gaze: SIMD2<Float>
    var headGaze: SIMD2<Float>
    var blinkL: Float
    var blinkR: Float
    var breath: Float
    var directContact: Float
    var _pad0: SIMD2<Float> = .zero
}

// MARK: - DockEyeAnimator

/// Animates the live Brushed Titanium NoFear eyes directly on the macOS Dock tile
/// using offscreen Metal rendering (`256×256` RGBA8) with autonomous organic blinking,
/// subtle idle glances, and gentle breathing micro-drift (no cursor tracking).
/// Intentionally runs regardless of `accessibilityDisplayShouldReduceMotion`.
@MainActor
final class DockEyeAnimator {
    static let shared = DockEyeAnimator()

    private let textureDimension = 256
    private let activeInterval: TimeInterval = 1.0 / 30.0
    private let visualDeltaEpsilon: Float = 0.0018

    private enum TimerMode {
        case stopped
        case active
        case sleeping
    }

    private enum GlanceDirection {
        case left
        case right
        case upRight
        case upLeft
        case downRight
        case downLeft
    }

    private struct BlinkEvent {
        let startTime: CFTimeInterval
        let durationScale: Float
        let depth: Float
        let hasDoubleBlink: Bool

        var totalDuration: CFTimeInterval {
            if hasDoubleBlink {
                return Double(0.29 * durationScale) + Double(0.265 * 0.88) + 0.025
            }
            return Double(0.265 * durationScale) + 0.025
        }

        var endTime: CFTimeInterval {
            startTime + totalDuration
        }
    }

    private var device: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    private var pipelineState: MTLRenderPipelineState?
    private var offscreenTexture: MTLTexture?
    private var readbackBuffer: [UInt8] = []
    private let srgbColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private var dockImageView: NSImageView?
    private var timer: Timer?
    private var timerMode: TimerMode = .stopped
    private var isRunning: Bool = false

    private var startTime: CFTimeInterval = 0
    private var lastTickTime: CFTimeInterval = 0

    // Autonomous gaze & head state
    private var baseGaze: SIMD2<Float> = .zero
    private var baseHeadGaze: SIMD2<Float> = .zero
    private var targetGaze: SIMD2<Float> = .zero
    private var isGlancingAway: Bool = false
    private var lastGlanceDirection: GlanceDirection?
    private var glanceTransitionStart: CFTimeInterval = 0
    private var nextGlanceTime: CFTimeInterval = 0

    // Autonomous organic blink state
    private var activeBlink: BlinkEvent?
    private var nextBlinkTime: CFTimeInterval = 0

    // Last rendered uniform values for zero-idle GPU gating
    private var lastRenderedGaze: SIMD2<Float> = SIMD2<Float>(99, 99)
    private var lastRenderedHeadGaze: SIMD2<Float> = SIMD2<Float>(99, 99)
    private var lastRenderedBlinkL: Float = -1.0
    private var lastRenderedBlinkR: Float = -1.0
    private var lastRenderedBreath: Float = -99.0

    private init() {}

    // MARK: - Lifecycle

    func start() {
        guard !isRunning else { return }
        guard ensureMetalPipeline() else { return }

        isRunning = true
        let now = CACurrentMediaTime()
        startTime = now
        lastTickTime = now

        // Start strictly at neutral forward gaze so static AppIcon -> live Dock icon wakes up with zero jump.
        baseGaze = .zero
        baseHeadGaze = .zero
        targetGaze = .zero
        isGlancingAway = false
        lastGlanceDirection = nil
        glanceTransitionStart = now - 10.0

        activeBlink = nil
        nextBlinkTime = now + Double.random(in: 1.5 ... 2.2)
        nextGlanceTime = now + Double.random(in: 3.2 ... 4.6)

        lastRenderedGaze = SIMD2<Float>(99, 99)
        lastRenderedHeadGaze = SIMD2<Float>(99, 99)
        lastRenderedBlinkL = -1.0
        lastRenderedBlinkR = -1.0
        lastRenderedBreath = -99.0

        let dockTile = NSApplication.shared.dockTile
        let tileSize = dockTile.size
        let viewRect = NSRect(origin: .zero, size: tileSize.width > 0 ? tileSize : NSSize(width: 128, height: 128))
        let imageView = NSImageView(frame: viewRect)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        dockImageView = imageView
        dockTile.contentView = imageView

        // Render initial neutral frame immediately (matches AppIcon-1024.png verbatim).
        if let cgImage = renderOffscreen(
            gaze: .zero,
            headGaze: .zero,
            blinkL: 0.0,
            blinkR: 0.0,
            breath: 0.0,
            directContact: 0.0
        ) {
            presentDockImage(cgImage)
            lastRenderedGaze = .zero
            lastRenderedHeadGaze = .zero
            lastRenderedBlinkL = 0.0
            lastRenderedBlinkR = 0.0
            lastRenderedBreath = 0.0
        }

        // Sleep with zero GPU/CPU work until the first scheduled blink or glance.
        scheduleSleepTimer(until: min(nextBlinkTime, nextGlanceTime), now: now)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        timerMode = .stopped
        isRunning = false
        activeBlink = nil
        dockImageView = nil

        let dockTile = NSApplication.shared.dockTile
        dockTile.contentView = nil
        dockTile.display()
    }

    /// Renders a single `256×256` RGBA8 Dock icon frame at an explicit gaze (`x, y in [-1, 1]`)
    /// and blink amount (`0...1`) for automated visual verification.
    func renderDebugFrame(gaze: CGPoint, blink: Float) -> CGImage? {
        guard ensureMetalPipeline() else { return nil }
        let g = SIMD2<Float>(
            Float(min(max(gaze.x, -1.0), 1.0)),
            Float(min(max(gaze.y, -1.0), 1.0))
        )
        let b = min(max(blink, 0.0), 1.0)
        return renderOffscreen(
            gaze: g,
            headGaze: g * 0.85,
            blinkL: b,
            blinkR: b,
            breath: 0.0,
            directContact: 0.0
        )
    }

    // MARK: - Event-Driven Timer & Animation Tick

    private func scheduleActiveTimer() {
        timer?.invalidate()
        timerMode = .active
        let t = Timer(timeInterval: activeInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        t.tolerance = 0.005
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func scheduleSleepTimer(until wakeupTime: CFTimeInterval, now: CFTimeInterval) {
        timer?.invalidate()
        timerMode = .sleeping
        let delay = min(max(wakeupTime - now, activeInterval), 6.0)
        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.wakeFromSleep()
            }
        }
        t.tolerance = min(0.025, delay * 0.1)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func wakeFromSleep() {
        guard isRunning else { return }
        let now = CACurrentMediaTime()
        lastTickTime = now - activeInterval
        scheduleActiveTimer()
        tick()
    }

    private func tick() {
        guard isRunning else { return }

        let now = CACurrentMediaTime()
        let dt = Float(min(max(now - lastTickTime, 1.0 / 120.0), 0.08))
        lastTickTime = now
        let elapsed = Float(now - startTime)

        // 1. Trigger autonomous organic blink (~4.0–5.2s cycle + occasional crisp double-blink).
        //    Always anchored to `now` so system sleep or App Nap never bursts or starves blinks.
        if activeBlink == nil && now >= nextBlinkTime {
            let slowRoll = Float.random(in: 0.0 ... 1.0)
            let durScale: Float = slowRoll > 0.78 ? 1.28 : Float.random(in: 0.92 ... 1.08)
            let depth: Float = slowRoll > 0.86 ? 0.95 : 1.0
            let hasDoubleBlink = Float.random(in: 0.0 ... 1.0) > 0.76
            activeBlink = BlinkEvent(
                startTime: now - 0.010,
                durationScale: durScale,
                depth: depth,
                hasDoubleBlink: hasDoubleBlink
            )
            nextBlinkTime = now + Double.random(in: 4.0 ... 5.2)
        }

        // 2. Trigger subtle autonomous idle glances every ~3.2–5.5s, then return calmly forward.
        if now >= nextGlanceTime {
            if !isGlancingAway {
                targetGaze = pickNextGlanceTarget()
                isGlancingAway = true
                glanceTransitionStart = now
                // Hold the glance calmly (~1.1s ease-out + ~1.0–1.7s steady hold) before returning forward.
                nextGlanceTime = now + Double.random(in: 2.1 ... 2.8)
            } else {
                targetGaze = .zero
                isGlancingAway = false
                glanceTransitionStart = now
                // Rest calmly looking straight forward before the next tasteful glance.
                nextGlanceTime = now + Double.random(in: 3.6 ... 5.5)
            }
        }

        // 3. Damped eye+head ease-out (eyes lead smoothly, head/brows follow with realistic inertia).
        let eyeAlpha = 1.0 - exp(-dt * 11.2)
        let headAlpha = 1.0 - exp(-dt * 5.4)
        baseGaze += (targetGaze - baseGaze) * eyeAlpha
        baseHeadGaze += (targetGaze - baseHeadGaze) * headAlpha

        if simd_length(targetGaze - baseGaze) < 0.0012 {
            baseGaze = targetGaze
        }
        if simd_length(targetGaze - baseHeadGaze) < 0.0012 {
            baseHeadGaze = targetGaze
        }

        // 4. Subtle organic breathing + micro-drift envelope during active transitions,
        //    settling smoothly to 0.0 so steady holds consume zero GPU renders.
        let transitionAge = Float(now - glanceTransitionStart)
        let microEnvelope: Float
        if transitionAge > 0.0 && transitionAge < 1.15 {
            let rampIn = quintic(transitionAge / 0.18)
            let rampOut = 1.0 - quintic((transitionAge - 0.30) / 0.85)
            microEnvelope = rampIn * rampOut
        } else {
            microEnvelope = 0.0
        }

        let drift = computeMicroDrift(t: elapsed) * microEnvelope
        let finalGaze = baseGaze + drift
        let finalHeadGaze = baseHeadGaze + drift * 0.35
        let finalBreath = sin(1.38 * elapsed) * microEnvelope

        // 5. Evaluate shader-matched quintic blink curves with natural 11ms binocular lag.
        var blinkL: Float = 0.0
        var blinkR: Float = 0.0
        if let blink = activeBlink {
            if now >= blink.endTime {
                activeBlink = nil
            } else {
                blinkL = evaluateBlink(event: blink, at: now, eyeLag: 0.0)
                blinkR = evaluateBlink(event: blink, at: now, eyeLag: 0.011)
            }
        }

        let gazeSettled = (baseGaze == targetGaze) &&
                          (baseHeadGaze == targetGaze) &&
                          (transitionAge >= 1.15 || transitionAge < 0.0)
        let blinkingNow = (activeBlink != nil) || (blinkL > 0.0) || (blinkR > 0.0)
        let isSettled = gazeSettled && !blinkingNow

        // 6. Zero-idle GPU gate: render only when blink/gaze/breath actually changed,
        //    or once on settling to guarantee an exact clean resting frame.
        let visualDelta = simd_length(finalGaze - lastRenderedGaze) +
                          simd_length(finalHeadGaze - lastRenderedHeadGaze) +
                          abs(blinkL - lastRenderedBlinkL) +
                          abs(blinkR - lastRenderedBlinkR) +
                          abs(finalBreath - lastRenderedBreath) * 0.25

        let needsFinalCleanFrame = isSettled && (
            lastRenderedGaze != finalGaze ||
            lastRenderedHeadGaze != finalHeadGaze ||
            lastRenderedBlinkL != 0.0 ||
            lastRenderedBlinkR != 0.0 ||
            lastRenderedBreath != 0.0
        )

        if visualDelta > visualDeltaEpsilon || needsFinalCleanFrame {
            if let cgImage = renderOffscreen(
                gaze: finalGaze,
                headGaze: finalHeadGaze,
                blinkL: blinkL,
                blinkR: blinkR,
                breath: finalBreath,
                directContact: 0.0
            ) {
                presentDockImage(cgImage)
                lastRenderedGaze = finalGaze
                lastRenderedHeadGaze = finalHeadGaze
                lastRenderedBlinkL = blinkL
                lastRenderedBlinkR = blinkR
                lastRenderedBreath = finalBreath
            }
        }

        // 7. Pause the 30fps timer completely while holding steady between events (0 idle renders).
        let nextEventTime = min(nextBlinkTime, nextGlanceTime)
        let eventImminent = (nextEventTime - now) <= 0.06
        let shouldBeActive = !isSettled || eventImminent

        if shouldBeActive {
            if timerMode != .active {
                scheduleActiveTimer()
            }
        } else {
            scheduleSleepTimer(until: nextEventTime, now: now)
        }
    }

    private func presentDockImage(_ cgImage: CGImage) {
        let dockTile = NSApplication.shared.dockTile
        let tileSize = dockTile.size.width > 0 ? dockTile.size : NSSize(width: 128, height: 128)
        let image = NSImage(cgImage: cgImage, size: tileSize)
        dockImageView?.image = image
        dockTile.display()
    }

    // MARK: - Autonomous Glance Choreography

    private func pickNextGlanceTarget() -> SIMD2<Float> {
        let weightedCandidates: [(GlanceDirection, Double)] = [
            (.left, 0.24),
            (.right, 0.24),
            (.upRight, 0.20),
            (.upLeft, 0.16),
            (.downRight, 0.08),
            (.downLeft, 0.08)
        ].filter { $0.0 != lastGlanceDirection }

        let totalWeight = weightedCandidates.reduce(0.0) { $0 + $1.1 }
        var roll = Double.random(in: 0.0 ..< totalWeight)
        var chosen: GlanceDirection = weightedCandidates.first?.0 ?? .upRight
        for (dir, weight) in weightedCandidates {
            roll -= weight
            if roll <= 0.0 {
                chosen = dir
                break
            }
        }
        lastGlanceDirection = chosen

        switch chosen {
        case .left:
            return SIMD2<Float>(Float.random(in: -0.48 ... -0.36), Float.random(in: -0.06 ... 0.08))
        case .right:
            return SIMD2<Float>(Float.random(in: 0.36 ... 0.48), Float.random(in: -0.06 ... 0.08))
        case .upRight:
            return SIMD2<Float>(Float.random(in: 0.30 ... 0.46), Float.random(in: 0.16 ... 0.26))
        case .upLeft:
            return SIMD2<Float>(Float.random(in: -0.46 ... -0.30), Float.random(in: 0.14 ... 0.24))
        case .downRight:
            return SIMD2<Float>(Float.random(in: 0.32 ... 0.44), Float.random(in: -0.22 ... -0.10))
        case .downLeft:
            return SIMD2<Float>(Float.random(in: -0.44 ... -0.32), Float.random(in: -0.20 ... -0.10))
        }
    }

    private func computeMicroDrift(t: Float) -> SIMD2<Float> {
        let dx: Float = 0.011 * sin(0.73 * t + 0.4)
                      + 0.006 * sin(1.91 * t + 2.1)
                      + 0.0025 * cos(4.13 * t)
        let dy: Float = 0.008 * cos(0.61 * t + 1.2)
                      + 0.0045 * sin(1.57 * t + 3.7)
                      + 0.0020 * sin(3.67 * t)
        return SIMD2<Float>(dx, dy)
    }

    // MARK: - Organic Blink Curve (Identical to Ghostty Shaders)

    private func quintic(_ uIn: Float) -> Float {
        let u = min(max(uIn, 0.0), 1.0)
        return u * u * u * (u * (u * 6.0 - 15.0) + 10.0)
    }

    private func singleBlink(dt: Float, durScale: Float) -> Float {
        let dur = 0.265 * durScale
        if dt <= 0.0 || dt >= dur { return 0.0 }
        let u = dt / dur
        let down = quintic(u / 0.30)
        let up = 1.0 - quintic((u - 0.43) / 0.57)
        return min(max(min(down, up), 0.0), 1.0)
    }

    private func evaluateBlink(event: BlinkEvent, at now: CFTimeInterval, eyeLag: Float) -> Float {
        let dt = Float(now - event.startTime) - eyeLag
        var b = event.depth * singleBlink(dt: dt, durScale: event.durationScale)
        if event.hasDoubleBlink {
            let secondDt = dt - (0.29 * event.durationScale)
            b = max(b, 0.92 * singleBlink(dt: secondDt, durScale: 0.88))
        }
        return b
    }

    // MARK: - Offscreen Metal Rendering

    private func ensureMetalPipeline() -> Bool {
        if pipelineState != nil && offscreenTexture != nil && commandQueue != nil {
            return true
        }

        guard let device = self.device ?? MTLCreateSystemDefaultDevice(),
              let queue = self.commandQueue ?? device.makeCommandQueue(),
              let library = MetalEyeRenderer.loadShaderLibrary(device: device),
              let vertexFn = library.makeFunction(name: "nofear_vertex"),
              let fragmentFn = library.makeFunction(name: "nofearDockFragment") else {
            return false
        }

        let pipeDesc = MTLRenderPipelineDescriptor()
        pipeDesc.vertexFunction = vertexFn
        pipeDesc.fragmentFunction = fragmentFn
        pipeDesc.colorAttachments[0].pixelFormat = .rgba8Unorm

        guard let pipeline = try? device.makeRenderPipelineState(descriptor: pipeDesc) else {
            return false
        }

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: textureDimension,
            height: textureDimension,
            mipmapped: false
        )
        texDesc.usage = [.renderTarget, .shaderRead]
        texDesc.storageMode = device.hasUnifiedMemory ? .shared : .managed

        guard let texture = device.makeTexture(descriptor: texDesc) else {
            return false
        }

        self.device = device
        self.commandQueue = queue
        self.pipelineState = pipeline
        self.offscreenTexture = texture
        self.readbackBuffer = [UInt8](repeating: 0, count: textureDimension * textureDimension * 4)
        return true
    }

    private func renderOffscreen(
        gaze: SIMD2<Float>,
        headGaze: SIMD2<Float>,
        blinkL: Float,
        blinkR: Float,
        breath: Float,
        directContact: Float
    ) -> CGImage? {
        guard let queue = commandQueue,
              let pipeline = pipelineState,
              let texture = offscreenTexture,
              let commandBuffer = queue.makeCommandBuffer() else {
            return nil
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return nil
        }

        var uniforms = NoFearDockUniforms(
            resolution: SIMD2<Float>(Float(textureDimension), Float(textureDimension)),
            gaze: gaze,
            headGaze: headGaze,
            blinkL: blinkL,
            blinkR: blinkR,
            breath: breath,
            directContact: directContact
        )

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<NoFearDockUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        if texture.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }

        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        let bytesPerRow = textureDimension * 4
        let byteCount = bytesPerRow * textureDimension
        if readbackBuffer.count != byteCount {
            readbackBuffer = [UInt8](repeating: 0, count: byteCount)
        }

        readbackBuffer.withUnsafeMutableBytes { rawBuf in
            if let ptr = rawBuf.baseAddress {
                texture.getBytes(
                    ptr,
                    bytesPerRow: bytesPerRow,
                    from: MTLRegionMake2D(0, 0, textureDimension, textureDimension),
                    mipmapLevel: 0
                )
            }
        }

        let data = Data(readbackBuffer)
        guard let provider = CGDataProvider(data: data as CFData) else {
            return nil
        }

        return CGImage(
            width: textureDimension,
            height: textureDimension,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: srgbColorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
