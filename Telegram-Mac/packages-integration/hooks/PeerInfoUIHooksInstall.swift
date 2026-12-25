import AppWiring
import Foundation
import LoomUI
import MetalEngine
import PeerInfoUI
import PlatformServices

func installPeerInfoUIHooks() {
    AppHooks.installProfile(AccountContext.self) { hooks in
        hooks.profileGiftDropSupportsClubLighting = { MetalProfileGiftDropLayer.supportsClubLighting }
        hooks.makeProfileGiftDropSurface = { MetalProfileGiftDropLayer.isAvailable ? MetalProfileGiftDropLayer(pass: $0) : nil }
        hooks.makeProfileGiftSymbolAtlas = { MetalProfileGiftDropLayer.symbolAtlas($0) }
    }
}

private final class MetalProfileGiftDropLayer: MetalEngineSubjectLayer, MetalEngineSubject, ProfileGiftDropSurface {
    private struct Renderer { let pipelines: [ProfileGiftDropPass: MTLRenderPipelineState]; let emptyTexture: MTLTexture }
    private final class State: RenderToLayerState {
        let pipelineState: MTLRenderPipelineState
        required init?(device: MTLDevice) {
            guard let pipeline = renderer?.pipelines[.body] else { return nil }
            pipelineState = pipeline
        }
    }

    private static let renderer: Renderer? = {
        guard MTLCreateSystemDefaultDevice() != nil, let library = MetalEngine.shared.device.makeDefaultLibrary(),
              let dropVertex = library.makeFunction(name: "profileGiftDropVertex") else { return nil }
        let device = MetalEngine.shared.device, clubVertex = library.makeFunction(name: "profileClubVertex")
        var pipelines: [ProfileGiftDropPass: MTLRenderPipelineState] = [:]
        for pass in ProfileGiftDropPass.allCases {
            guard let vertex = pass == .club ? clubVertex : dropVertex, let fragment = library.makeFunction(name: pass.rawValue) else { if pass == .club { continue }; return nil }
            let descriptor = MTLRenderPipelineDescriptor()
            (descriptor.vertexFunction, descriptor.fragmentFunction) = (vertex, fragment)
            let attachment = descriptor.colorAttachments[0]!
            (attachment.pixelFormat, attachment.isBlendingEnabled) = (.bgra8Unorm, true)
            (attachment.sourceRGBBlendFactor, attachment.destinationRGBBlendFactor, attachment.sourceAlphaBlendFactor, attachment.destinationAlphaBlendFactor) = (.one, .oneMinusSourceAlpha, .one, .oneMinusSourceAlpha)
            guard let pipeline = MetalEngine.shared.pipelineCache.makeRenderPipelineState(descriptor: descriptor) else { if pass == .club { continue }; return nil }
            pipelines[pass] = pipeline
        }
        guard let empty = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)) else { return nil }
        var pixel: UInt32 = 0
        empty.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
        return Renderer(pipelines: pipelines, emptyTexture: empty)
    }()

    static var isAvailable: Bool { renderer != nil }
    static var supportsClubLighting: Bool { renderer?.pipelines[.club] != nil }
    var internalData: MetalEngineSubjectInternalData?
    var layer: LoomHostLayer { self }
    private let pass: ProfileGiftDropPass
    private var parameters: ProfileGiftDropParameters?, stars: [Float] = [], symbol: MTLTexture?

    override var contentsRect: CGRect {
        get { super.contentsRect }
        set { super.contentsRect = pass == .club ? CGRect(x: newValue.minX, y: 1 - newValue.maxY, width: newValue.width, height: newValue.height) : newValue }
    }

    init(pass: ProfileGiftDropPass) { self.pass = pass; super.init(); isOpaque = false; if pass == .rim { compositingFilter = "plusL" } }
    override init(layer: Any) { self.pass = (layer as? MetalProfileGiftDropLayer)?.pass ?? .body; super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func setCloneLayers(_ layers: [LoomHostLayer]) { self.cloneLayers = layers.compactMap(\.appKitLayer) }
    func clear() { parameters = nil; if contents != nil { releaseSurface() } }

    func update(frame: CGRect, parameters: ProfileGiftDropParameters, stars: [Float], symbol: AnyObject?) {
        let texture = symbol as? MTLTexture
        guard self.frame != frame || self.parameters != parameters || self.stars != stars || self.symbol !== texture || contents == nil else { return }
        (self.frame, self.parameters, self.stars, self.symbol) = (frame, parameters, stars, texture)
        setNeedsUpdate()
    }

    func update(context: MetalEngineSubjectContext) {
        guard let parameters, !bounds.isEmpty else { return }
        let scale = CGFloat(parameters.geometry.w), size = RenderSize(width: Int((bounds.width * scale).rounded()), height: Int((bounds.height * scale).rounded()))
        guard size.width > 0, size.height > 0 else { return }
        let stars = self.stars, pass = self.pass, symbol = self.symbol
        context.renderToLayer(spec: RenderLayerSpec(size: size, prefersDedicatedSurface: true), state: State.self, layer: self) { encoder, placement in
            Self.draw(pass, encoder: encoder, rect: placement.effectiveRect, size: CGSize(width: size.width, height: size.height), parameters: parameters, stars: stars, symbol: symbol)
        }
    }

    private static func draw(_ pass: ProfileGiftDropPass, encoder: MTLRenderCommandEncoder, rect: CGRect, size: CGSize, parameters: ProfileGiftDropParameters, stars: [Float], symbol: MTLTexture?) {
        guard let renderer, let pipeline = renderer.pipelines[pass] else { return }
        encoder.setRenderPipelineState(pipeline)
        var rect = SIMD4<Float>(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height)), resolution = SIMD2<Float>(Float(size.width), Float(size.height))
        encoder.setVertexBytes(&rect, length: MemoryLayout.size(ofValue: rect), index: 0)
        encoder.setVertexBytes(&resolution, length: MemoryLayout.size(ofValue: resolution), index: 1)
        let fragmentParams: [SIMD4<Float>] = pass == .rim
            ? [SIMD4(parameters.geometry.x, parameters.geometry.y, parameters.geometry.z, parameters.geometry.z), SIMD4(parameters.geometry.w, 1, parameters.geometry.z, 0)]
            : pass == .club
            ? [SIMD4(parameters.geometry.x, parameters.geometry.y, parameters.geometry.z, parameters.extra.x), parameters.motion, parameters.pullSquash]
            : [parameters.geometry, parameters.motion, parameters.pullSquash, parameters.tint, parameters.extra]
        encoder.setFragmentBytes(fragmentParams, length: MemoryLayout<SIMD4<Float>>.stride * fragmentParams.count, index: 0)
        if pass == .body || pass == .front || pass == .rim || pass == .club {
            var count = Int32(stars.count)
            if stars.isEmpty { var empty: Float = 0; encoder.setFragmentBytes(&empty, length: MemoryLayout<Float>.size, index: 1) }
            else { encoder.setFragmentBytes(stars, length: MemoryLayout<Float>.stride * stars.count, index: 1) }
            encoder.setFragmentBytes(&count, length: MemoryLayout.size(ofValue: count), index: 2)
            if pass == .body || pass == .front { encoder.setFragmentTexture(symbol ?? renderer.emptyTexture, index: 0) }
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
    }

    static func symbolAtlas(_ image: CGImage) -> AnyObject? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 118, height: 64, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = MetalEngine.shared.device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, 118, 64), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 118 * 64 * 4), bytesPerRow: 118 * 4)
        for (x, level) in [(0, 64), (66, 32), (100, 16)] {
            guard let pixels = PlatformImage(image).pixels(width: level, height: level) else { return nil }
            texture.replace(region: MTLRegionMake2D(x, 0, level, level), mipmapLevel: 0, withBytes: [UInt8](pixels.premultipliedRGBA), bytesPerRow: level * 4)
        }
        return texture
    }
}
