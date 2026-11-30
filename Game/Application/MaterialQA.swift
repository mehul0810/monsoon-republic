import AegisCore
import AegisMetal
import Metal

/// Fixed diagnostic snapshots, independent of the playable route and camera session.
enum MaterialQA {
    enum Failure: Error { case missingLight, resources, render, emptyFrame }
    struct Shot {
        let name: String
        let scene: SceneSnapshot
    }

    static func shots(layout: StreetLayout) -> [Shot] {
        let initial = StreetSimulation(layout: layout).snapshot
        var car = initial
        car.player = Pose(position: [9.6, -14.1], heading: -2.05)
        car.car = Pose(position: [5.4, -11.9], heading: 0)
        var wall = initial
        wall.player = Pose(position: [8, -14], heading: .pi / 2)
        return [Shot(name: "car-highlight.png", scene: car), Shot(name: "wall-grain.png", scene: wall)]
    }

    static func run(layout: StreetLayout, decoration: SceneMesh, pointLight: ScenePointLight?,
                    cameraOccluders: CameraOccluders, export: SmokeFrameExport) throws {
        guard let pointLight else { throw Failure.missingLight }
        // Deliberately use the stateless legacy follow view. This is a material fixture,
        // not a test of the interactive continuity camera.
        let renderer = try StreetRenderer(color: .bgra8Unorm_srgb, layout: layout, decoration: decoration,
                                          pointLight: pointLight, cameraOccluders: cameraOccluders)
        try capture(renderer: renderer, samples: shots(layout: layout).map { ($0.scene, $0.name, true) }, export: export)
    }

    static func captureQuarter(layout: StreetLayout, renderer: StreetRenderer, export: SmokeFrameExport) throws {
        let route = try DistrictBenchmark.route(layout: layout)
        var labels = [0: "street", 148: "approach", 178: "resident-approach", 198: "resident-pass",
                      218: "threshold", 278: "room", 396: "exit", 635: "driving", 924: "departure"]
        if let arrival = route.firstIndex(where: { $0.goalReached }) {
            labels[arrival] = "marker"
        }
        var driving = false
        var samples = route.enumerated().map { index, state in
            let reset = index == 0 || driving != state.driving
            driving = state.driving
            return (state, labels[index].map { "\($0).png" }, reset)
        }
        // A second walk starts from the ordinary spawn. Walk west of the car,
        // turn north and pass the resident near the destination.
        var walk = StreetSimulation(layout: layout)
        samples.append((walk.snapshot, nil, true))
        for (steps, controls) in [(45, Controls(steer: -1)), (104, Controls(throttle: 1)),
                                  (45, Controls(steer: 1)), (590, Controls(throttle: 1))] {
            for step in 1...steps {
                walk.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
                let name = steps == 590 ? [465: "ritu-approach.png", 545: "ritu-pass.png"][step] : nil
                samples.append((walk.snapshot, name, false))
            }
        }
        try capture(renderer: renderer, samples: samples, export: export)
    }

    private static func capture(renderer: StreetRenderer, samples: [(SceneSnapshot, String?, Bool)],
                                export: SmokeFrameExport) throws {
        let width = 1024, height = 576
        let colorDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
                                                                  width: width, height: height, mipmapped: false)
        colorDesc.usage = .renderTarget
        colorDesc.storageMode = .shared
        let depthDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StreetRenderer.depthFormat,
                                                                  width: width, height: height, mipmapped: false)
        depthDesc.usage = .renderTarget
        depthDesc.storageMode = .private
        guard let color = renderer.device.makeTexture(descriptor: colorDesc),
              let depth = renderer.device.makeTexture(descriptor: depthDesc) else { throw Failure.resources }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = StreetRenderer.sky
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        for (scene, filename, reset) in samples {
            if reset { renderer.resetCamera() }
            guard let command = renderer.queue.makeCommandBuffer(),
                  renderer.encode(scene: scene, aspect: Float(width) / Float(height), pass: pass,
                                  command: command, elapsed: Float(StreetSimulation.fixedStep)) else { throw Failure.render }
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else { throw Failure.render }
            guard let filename else { continue }
            var pixels = [UInt32](repeating: 0, count: width * height)
            pixels.withUnsafeMutableBytes {
                color.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                               from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
            guard let first = pixels.first, pixels.contains(where: { $0 != first }) else { throw Failure.emptyFrame }
            try export.write(pixels, width: width, height: height, name: filename)
        }
        print("Frame capture | \(renderer.device.name) | 1024×576 sRGB | offscreen snapshots saved to \(export.directory.path).")
        print("Diagnostic only: images do not measure interactive play or presentation cadence.")
    }
}
