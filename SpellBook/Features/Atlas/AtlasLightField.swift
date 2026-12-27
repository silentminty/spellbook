import Metal
import QuartzCore
import UIKit

/// The lights, drawn by the GPU in one call: a dense city can put a few thousand on screen in every frame.
final class AtlasLightField: UIView {
    struct Dot {
        let point: CGPoint
        let diameter: Double
        let opacity: Double
    }

    /// The tile only draws a cropped whole-earth cut. Reuse one glow texture for those lights so
    /// Core Animation can keep the settled frame without a Metal drawable.
    final class Sprites: UIView {
        private var lights: [CALayer] = []

        /// The Table's globe draws its lights with the same glow.
        static let glow: CGImage? = {
            let colors = [
                UIColor(red: 1, green: 248 / 255, blue: 230 / 255, alpha: 1),
                UIColor(red: 1, green: 220 / 255, blue: 160 / 255, alpha: 1),
                UIColor(red: 1, green: 160 / 255, blue: 70 / 255, alpha: 0.32),
                UIColor(red: 1, green: 160 / 255, blue: 70 / 255, alpha: 0),
            ]
            guard
                let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: colors.map(\.cgColor) as CFArray,
                    locations: [0, 0.12, 0.35, 1])
            else { return nil }
            let center = CGPoint(x: 32, y: 32)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).image { renderer in
                renderer.cgContext.drawRadialGradient(
                    gradient, startCenter: center, startRadius: 0,
                    endCenter: center, endRadius: 32, options: [])
            }.cgImage
        }()

        func render(_ dots: [Dot]) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            while lights.count < dots.count {
                let light = CALayer()
                light.contents = Self.glow
                layer.addSublayer(light)
                lights.append(light)
            }
            for (light, dot) in zip(lights, dots) {
                light.isHidden = false
                light.bounds = CGRect(x: 0, y: 0, width: dot.diameter, height: dot.diameter)
                light.position = dot.point
                light.opacity = Float(dot.opacity)
            }
            for light in lights.dropFirst(dots.count) where !light.isHidden { light.isHidden = true }
            CATransaction.commit()
        }
    }

    /// Matches `Light` in the shader: center and radius in pixels.
    private struct Instance {
        let center: SIMD2<Float>
        let radius: Float
        let opacity: Float
    }

    private struct Renderer {
        let device: any MTLDevice
        let queue: any MTLCommandQueue
        let pipeline: any MTLRenderPipelineState

        static let shared = Renderer()

        private init?() {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                let library = try? device.makeLibrary(source: shader, options: nil)
            else { return nil }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "lightVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "lightFragment")
            guard let attachment = descriptor.colorAttachments[0] else { return nil }
            attachment.pixelFormat = .bgra8Unorm
            // Lights add up where they overlap.
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .one
            guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
            self.device = device
            self.queue = queue
            self.pipeline = pipeline
        }
    }

    // Compiled from source, so building the app doesn't need Xcode's separate Metal toolchain.
    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;
        struct Light { float2 center; float radius; float opacity; };
        struct Fragment { float4 position [[position]]; float2 offset; float opacity; };

        vertex Fragment lightVertex(uint vertexID [[vertex_id]], uint id [[instance_id]],
                                    constant Light *lights [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
            float2 corner = float2(vertexID & 1, vertexID >> 1) * 2 - 1;
            float2 point = (lights[id].center + corner * lights[id].radius) / size * 2 - 1;
            return { float4(point.x, -point.y, 0, 1), corner, lights[id].opacity };
        }

        fragment float4 lightFragment(Fragment in [[stage_in]]) {
            float r = length(in.offset);
            float4 core = float4(255, 248, 230, 255) / 255, warm = float4(255, 220, 160, 255) / 255;
            float4 glow = float4(255, 160, 70, 81.6) / 255, clear = float4(255, 160, 70, 0) / 255;
            float4 color = r < 0.12 ? mix(core, warm, r / 0.12)
                : r < 0.35 ? mix(warm, glow, (r - 0.12) / 0.23)
                : mix(glow, clear, min(1.0, (r - 0.35) / 0.65));
            float alpha = color.a * in.opacity;
            return float4(color.rgb * alpha, alpha);
        }
        """

    var dots: [Dot] = []

    override class var layerClass: AnyClass { CAMetalLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        guard let layer = layer as? CAMetalLayer else { return }
        layer.device = Renderer.shared?.device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = false
        // The lights must land on screen together with the land, the map and the photos under and over them.
        layer.presentsWithTransaction = true
    }

    required init?(coder: NSCoder) { nil }

    func render() {
        guard let renderer = Renderer.shared, let layer = layer as? CAMetalLayer, bounds.width > 0, bounds.height > 0
        else { return }
        let scale = traitCollection.displayScale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if layer.drawableSize != size { layer.drawableSize = size }
        guard let drawable = layer.nextDrawable(), let commands = renderer.queue.makeCommandBuffer() else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        let instances = dots.map { dot in
            Instance(
                center: SIMD2(Float(dot.point.x * scale), Float(dot.point.y * scale)),
                radius: Float(dot.diameter * scale / 2), opacity: Float(dot.opacity))
        }
        if !instances.isEmpty,
            let buffer = renderer.device.makeBuffer(
                bytes: instances, length: MemoryLayout<Instance>.stride * instances.count)
        {
            var viewport = SIMD2(Float(size.width), Float(size.height))
            encoder.setRenderPipelineState(renderer.pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&viewport, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances.count)
        }
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
    }
}
