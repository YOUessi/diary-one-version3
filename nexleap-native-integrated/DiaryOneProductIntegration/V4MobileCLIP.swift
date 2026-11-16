import Foundation
import ImageIO
import CryptoKit
#if canImport(onnxruntime_objc)
import onnxruntime_objc
#endif

/// Exact integer bicubic kernel ported from the version4 TypeScript path.
/// UIKit resizing is intentionally not substituted for the frozen preprocessing.
enum V4MobileCLIPPixels {
    private struct Coefficient { let start: Int; let weights: [Int64] }
    private static func cubic(_ value: Double) -> Double {
        let x = abs(value)
        if x < 1 { return ((1.5 * x - 2.5) * x) * x + 1 }
        if x < 2 { return ((-0.5 * x + 2.5) * x - 4) * x + 2 }
        return 0
    }
    private static func coefficients(_ input: Int, _ output: Int) -> [Coefficient] {
        let scale = Double(input) / Double(output), filterScale = max(1, Double(input) / Double(output))
        return (0..<output).map { i in
            let center = (Double(i) + 0.5) * scale
            let start = max(0, Int(center - 2 * filterScale + 0.5))
            let end = min(input, Int(center + 2 * filterScale + 0.5))
            let weights = (start..<end).map { cubic((Double($0) - center + 0.5) / filterScale) }
            let sum = weights.reduce(0, +)
            return .init(start: start, weights: weights.map { Int64($0 / sum * 4_194_304 + ($0 < 0 ? -0.5 : 0.5)) })
        }
    }
    private static func channel(_ sum: Int64) -> UInt8 {
        UInt8(max(0, min(255, Int(floor(Double(sum) / 4_194_304)))))
    }
    static func preprocess(rgba: [UInt8], width: Int, height: Int) throws -> [Float] {
        guard width > 0, height > 0, width <= 4096, height <= 4096,
              rgba.count == width * height * 4 else { throw V4IntegrationError.invalidResponse }
        let w = width <= height ? 269 : Int(floor(269 * Double(width) / Double(height)))
        let h = width <= height ? Int(floor(269 * Double(height) / Double(width))) : 269
        guard w <= 16384, h <= 16384 else { throw V4IntegrationError.resourceLimit }
        let xc = coefficients(width, w), yc = coefficients(height, h)
        var horizontal = [UInt8](repeating: 0, count: w * height * 4)
        for y in 0..<height {
            try Task.checkCancellation()
            for x in 0..<w { for c in 0..<3 {
                var sum: Int64 = 2_097_152
                for (j, weight) in xc[x].weights.enumerated() { sum += Int64(rgba[(y * width + xc[x].start + j) * 4 + c]) * weight }
                horizontal[(y * w + x) * 4 + c] = channel(sum)
            } }
        }
        let left = Int((Double(w - 256) / 2).rounded(.toNearestOrEven))
        let top = Int((Double(h - 256) / 2).rounded(.toNearestOrEven))
        var output = [Float](repeating: 0, count: 3 * 256 * 256)
        for y in 0..<256 {
            try Task.checkCancellation()
            for x in 0..<256 { for c in 0..<3 {
                var sum: Int64 = 2_097_152
                for (j, weight) in yc[y + top].weights.enumerated() {
                    sum += Int64(horizontal[((yc[y + top].start + j) * w + x + left) * 4 + c]) * weight
                }
                output[c * 256 * 256 + y * 256 + x] = Float(channel(sum)) / 255
            } }
        }
        return output
    }
    static func decode(_ jpeg: Data) throws -> [Float] {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width <= 4096, image.height <= 4096 else { throw V4IntegrationError.invalidResponse }
        var rgba = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let success = rgba.withUnsafeMutableBytes { pixels -> Bool in
            guard let ctx = CGContext(data: pixels.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            ctx.translateBy(x: 0, y: CGFloat(image.height)); ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height)))
            return true
        }
        guard success else { throw V4IntegrationError.invalidResponse }
        return try preprocess(rgba: rgba, width: image.width, height: image.height)
    }
}

actor V4MobileCLIP {
    static let modelHash = "7ea0ab32ddbbd1c51b6158f12ccb669968de37125dd7455f04b6e1988cb9a141"
    static let modelID = "MOBILECLIP_S0_IMAGE_512_SCENE_PROMPTS_V01_FP16_INTERNAL"
    #if canImport(onnxruntime_objc)
    private var environment: ORTEnv?
    private var session: ORTSession?
    #endif
    func embedding(jpeg: Data) throws -> [Float] {
        #if canImport(onnxruntime_objc)
        if session == nil {
            guard let url = Bundle.main.url(forResource: "image_encoder", withExtension: "onnx"),
                  PinnedResearchSchema.digest(try Data(contentsOf: url)) == Self.modelHash else { throw V4IntegrationError.unavailableModel }
            let env = try ORTEnv(loggingLevel: .warning)
            let options = try ORTSessionOptions()
            try options.setIntraOpNumThreads(2)
            session = try ORTSession(env: env, modelPath: url.path, sessionOptions: options)
            environment = env
        }
        let pixels = try V4MobileCLIPPixels.decode(jpeg)
        let bytes = pixels.withUnsafeBytes { NSMutableData(bytes: $0.baseAddress!, length: $0.count) }
        let input = try ORTValue(tensorData: bytes, elementType: .float, shape: [1, 3, 256, 256])
        let outputs = try session!.run(withInputs: ["image": input], outputNames: ["embedding"], runOptions: nil)
        guard let result = outputs["embedding"] else { throw V4IntegrationError.invalidResponse }
        let data = try result.tensorData() as Data
        guard data.count == 512 * MemoryLayout<Float>.size else { throw V4IntegrationError.invalidResponse }
        let vector: [Float] = data.withUnsafeBytes { raw in (0..<512).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) } }
        guard vector.allSatisfy(\.isFinite) else { throw V4IntegrationError.invalidResponse }
        let norm = sqrt(vector.reduce(0.0) { $0 + Double($1) * Double($1) })
        guard norm > 0, norm.isFinite else { throw V4IntegrationError.invalidResponse }
        return vector.map { Float(Double($0) / norm) }
        #else
        // Missing runtime must stop the job, never upload fabricated vectors.
        throw V4IntegrationError.unavailableModel
        #endif
    }
}
