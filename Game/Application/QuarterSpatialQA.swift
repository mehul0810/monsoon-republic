import AegisCore
import AegisMetal
import Foundation
import Metal

enum QuarterSpatialQA {
  private static let outputWidth = 3840
  private static let outputHeight = 2160
  private static let captureNames: Set<String> = [
    "idle", "threshold", "pour", "driver-latch", "drive", "intersection",
  ]

  static func run(renderer: QuarterPlayRenderer, layout: StreetLayout, outputDirectory: String?) throws {
    let scaler = try HDRSpatialUpscalePass(
      device: renderer.device, inputWidth: 2560, inputHeight: 1440,
      outputWidth: outputWidth, outputHeight: outputHeight, maximumOutputBytes: 64 * 1024 * 1024
    )
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: ToneMapPass.outputFormat, width: outputWidth, height: outputHeight, mipmapped: false
    )
    descriptor.usage = .renderTarget
    descriptor.storageMode = .private
    guard let output = renderer.device.makeTexture(descriptor: descriptor) else {
      throw QuarterDrawError.allocation
    }
    func render(
      _ state: QuarterSession, _ target: any MTLTexture, _ upscale: HDRSpatialUpscalePass?
    ) throws -> Double {
      guard let command = renderer.queue.makeCommandBuffer() else { throw QuarterDrawError.command }
      // A failed encode ends the comparison and releases the serial scaler. Do
      // not retry with an output that the unsubmitted command may still own.
      try renderer.encode(state, into: target, command: command, upscale: upscale)
      command.commit()
      command.waitUntilCompleted()
      guard command.status == .completed else { throw QuarterDrawError.command }
      let milliseconds = (command.gpuEndTime - command.gpuStartTime) * 1000
      guard milliseconds.isFinite, milliseconds > 0 else { throw QuarterMotionQA.Failure.gpu }
      return milliseconds
    }

    let initial = QuarterSession(layout)
    for _ in 0..<8 {
      _ = try render(initial, output, nil)
      _ = try render(initial, output, scaler)
    }
    var native: [Double] = []
    var spatial: [Double] = []
    var views: [(name: String, state: QuarterSession)] = []
    try QuarterMotionQA.replay(layout: layout, visitResident: false) { state, name in
      if native.count.isMultiple(of: 2) {
        native.append(try render(state, output, nil))
        spatial.append(try render(state, output, scaler))
      } else {
        spatial.append(try render(state, output, scaler))
        native.append(try render(state, output, nil))
      }
      if outputDirectory != nil, let name, captureNames.contains(name) {
        views.append((name, state))
        if name == "idle" {
          var raining = state
          raining.weather.advance(60)
          views.append(("street-shower", raining))
        } else if name == "threshold" {
          var evening = state
          evening.daylightSeconds = 360
          views.append(("threshold-evening", evening))
        }
      }
    }
    print("Paired Varsha route | \(renderer.device.name) | 3840×2160 output | \(native.count) pairs")
    let nativeTargetBytes = outputWidth * outputHeight * 12
    let spatialTargetBytes = scaler.inputWidth * scaler.inputHeight * 12 + scaler.logicalOutputBytes
    print("Logical color/depth and spatial output bytes | native \(nativeTargetBytes) | spatial \(spatialTargetBytes)")
    print("Common SDR output, contact and road-reflection targets, driver padding and MetalFX scratch are excluded from the logical estimate.")
    print("Peak allocation of either path cannot be inferred from this paired run because both target sets are resident.")
    for (label, values) in [("native 3840×2160", native), ("spatial 2560×1440", spatial)] {
      guard let stats = FrameStatistics(milliseconds: values, budget: 1000 / 60) else {
        throw QuarterMotionQA.Failure.gpu
      }
      print(String(format: "%@ GPU ms | p50 %.3f | p95 %.3f | p99 %.3f | max %.3f | over 60 FPS budget %d/%d",
        label, stats.medianMilliseconds, stats.p95Milliseconds, stats.p99Milliseconds,
        stats.maxMilliseconds, stats.overBudget, stats.count))
    }
    if let outputDirectory {
      guard Set(views.map(\.name)) == captureNames.union(["street-shower", "threshold-evening"]),
            views.count == captureNames.count + 2 else { throw QuarterMotionQA.Failure.route }
      let export = try SmokeFrameExport(path: outputDirectory)
      descriptor.storageMode = .shared
      guard let capture = renderer.device.makeTexture(descriptor: descriptor) else {
        throw QuarterDrawError.allocation
      }
      var pixels = [UInt32](repeating: 0, count: outputWidth * outputHeight)
      for view in views {
        for (label, upscale) in [("native", nil), ("spatial", scaler)] as [(String, HDRSpatialUpscalePass?)] {
          _ = try render(view.state, capture, upscale)
          pixels.withUnsafeMutableBytes {
            capture.getBytes(
              $0.baseAddress!, bytesPerRow: outputWidth * 4,
              from: MTLRegionMake2D(0, 0, outputWidth, outputHeight), mipmapLevel: 0
            )
          }
          guard let low = pixels.min(), let high = pixels.max(), low != high
          else { throw QuarterMotionQA.Failure.image }
          try export.write(pixels, width: outputWidth, height: outputHeight, name: "\(view.name)-\(label).png")
        }
      }
      print("Exported \(views.count) matched 4K views after timing.")
    }
    print("The same scripted shop and driving route completed in both paths. Timing is serial and offscreen.")
  }
}
