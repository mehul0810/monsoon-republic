import AegisCore
import simd

/// The Last Launch. Only actual interactions submit events. No proximity
/// trigger can accept the job, give away the delivery or release a line.
public struct HarbourRun {
    public enum Stage: UInt16, CaseIterable {
        case available = 1, delivering, moored, bowOnly, sternOnly, departing, complete
    }
    public enum Line: CaseIterable, Sendable {
        case stern, bow
        public var bollard: SIMD2<Float> { [self == .stern ? 2152 : 2184, 439.82] }
        public var name: String { self == .stern ? "stern" : "bow" }
    }

    private enum Event: UInt16 { case packed = 1, delivered, bowFree, sternFree, clear }
    private static let start: GameplayRules = {
        func edge(_ from: Stage, _ input: Event, _ to: Stage) -> GameplayRules.Rule {
            .init(from: from.rawValue, input: input.rawValue, to: to.rawValue, action: to.rawValue)
        }
        do {
            return try GameplayRules(version: 1, states: Stage.allCases.map(\.rawValue),
                                     start: Stage.available.rawValue, rules: [
                edge(.available, .packed, .delivering),
                edge(.delivering, .delivered, .moored),
                edge(.moored, .bowFree, .sternOnly),
                edge(.moored, .sternFree, .bowOnly),
                edge(.bowOnly, .bowFree, .departing),
                edge(.sternOnly, .sternFree, .departing),
                edge(.departing, .clear, .complete),
            ])
        } catch {
            preconditionFailure("Invalid harbour run graph: \(error)")
        }
    }()

    private var rules = Self.start
    public var stage: Stage { Stage(rawValue: rules.state)! }
    public private(set) var handling: Line?
    public private(set) var progress: Float = 0
    public private(set) var elapsed: Float = 0
    public private(set) var lastReleased: Line?
    public private(set) var releaseAge: Float = 1
    public static let releaseDuration: Float = 1.25
    public init() {}

    private mutating func send(_ event: Event) {
        do { _ = try rules.advance(input: event.rawValue) }
        catch { preconditionFailure("Missing harbour transition: \(error)") }
    }

    public mutating func accept() {
        guard stage == .available else { return }
        send(.packed)
    }

    public mutating func handOver() {
        guard stage == .delivering else { return }
        send(.delivered)
    }

    public func attached(_ line: Line) -> Bool {
        switch stage {
        case .available, .delivering, .moored: true
        case .bowOnly: line == .bow
        case .sternOnly: line == .stern
        case .departing, .complete: false
        }
    }

    public var working: Bool { stage == .moored || stage == .bowOnly || stage == .sternOnly }

    public mutating func interrupt() {
        handling = nil
        progress = 0
    }

    /// Advance on simulation ticks only. Losing contact, changing ends or
    /// releasing the key cancels partial work. Freed lines stay free.
    @discardableResult
    public mutating func tick(_ dt: Float, holding line: Line?) -> Line? {
        guard dt.isFinite, dt > 0, dt <= 0.1 else { interrupt(); return nil }
        releaseAge = min(1,releaseAge+dt)
        if stage == .departing || stage == .complete {
            elapsed = min(elapsed + dt, Self.endTime)
            if stage == .departing && elapsed >= 12 { send(.clear) }
            return nil
        }
        guard working, let line, attached(line) else { interrupt(); return nil }
        if line != handling { progress = 0; handling = line }
        progress = min(1, progress + dt / Self.releaseDuration)
        guard progress >= 1 - 0.00001 else { return nil }
        interrupt()
        lastReleased = line
        releaseAge = 0
        send(line == .bow ? .bowFree : .sternFree)
        return line
    }

    public struct LaunchPose {
        public let center: SIMD2<Float>
        public let heading: Float  // radians from +X toward +Z
        public let speed: Float
    }
    public static let origin = SIMD2<Float>(2168, 452.6)
    private static let endTime: Float = 128

    /// Integrate uniform acceleration for the first eight seconds. Turn at
    /// constant radius through the channel, then head out past the breakwater.
    public var launch: LaunchPose { launch(secondsAgo: 0) }

    /// Replay the same path at a past instant. The wash stays on the
    /// course already travelled even while the vessel turns or streams out.
    public func launch(secondsAgo age: Float) -> LaunchPose {
        let elapsed = max(0, self.elapsed - (age.isFinite ? max(0, age) : 0))
        let ramp = min(elapsed, 8)
        // Ease down to rest on the far reach rather than churning water
        // forever once the bounded trip clock stops.
        let braking = max(0, elapsed - (Self.endTime - 8))
        let distance = 0.25 * ramp * ramp + 4 * (elapsed - ramp) - 0.25 * braking * braking
        let radius: Float = 24
        let angle = min(distance / radius, .pi / 2)
        let straight = max(0, distance - radius * (.pi / 2))
        let offset = SIMD2(radius * sin(angle), radius * (1 - cos(angle)) + straight)
        return LaunchPose(center: Self.origin + offset, heading: angle, speed: (ramp - braking) * 0.5)
    }
}
