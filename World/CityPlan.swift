import AegisCore

/// Local coordinates are metres; the surveyed quarter remains at its original origin.
public enum CityPlan {
    public enum Use: CaseIterable, Sendable {
        case flats, bazaar, school, civic, depot, mill, emergency, recreation
    }
    public struct Lot: Sendable {
        public let name: String
        public let use: Use
        public let bounds: Bounds
        public let floors: Int
    }
    public struct StreetTree: Sendable {
        public let center: SIMD2<Float>
        public let seed: Int
        public var bed: Bounds {
            let half = SIMD2<Float>(repeating: 0.83)
            return Bounds(center-half, center+half)
        }
    }
    /// Raised planting beds are solid at foot and wheel height. Canopies clear pedestrians.
    public static let trees: [StreetTree] = lots.enumerated().flatMap { index, lot -> [StreetTree] in
        let b = lot.bounds
        switch lot.use {
        case .mill, .emergency, .depot: return []
        case .bazaar where index % 2 == 0: return []
        default: break
        }
        let ends = lot.use == .recreation || lot.use == .school ? [b.lower.x+2, b.upper.x-2] : [b.lower.x+2]
        return ends.enumerated().map { offset, x in
            StreetTree(center: [x,b.upper.y+3.5], seed: index*3+offset)
        }
    }
    public static let bounds = Bounds([-250,-250], [250,250])
    public static let ringRoads: [Float] = [-232,-177,-122,122,177,232]
    public static let crossings: [Float] = [-95,-63,26,80]
    public static let avenueCrossings = crossings + ringRoads
    public static func neighborhood(at point: SIMD2<Float>) -> String {
        if point.y < -122 { return "North Works" }
        if point.y > 122 { return "South Maidan" }
        if point.x < -122 { return "Mill Exchange" }
        if point.x > 122 { return "East Gardens" }
        return "Varsha Quarter"
    }
    public static let lots: [Lot] = {
        var result = [Lot]()
        func place(_ name: String, _ use: Use, _ x: Float, _ z: Float,
                   _ width: Float, _ depth: Float, _ floors: Int = 1) {
            let center = SIMD2(x,z), half = SIMD2(width,depth) / 2
            result.append(Lot(name: name, use: use, bounds: Bounds(center-half,center+half), floors: floors))
        }
        // West of the quarter, textile work gives way to the bus interchange.
        place("Cotton exchange", .bazaar, -203,-150,38,27)
        place("Loom hall", .mill, -203,-80,38,18)
        place("Dye house", .mill, -150,-80,36,19)
        place("Bus workshop", .mill, -203,-33,38,30)
        place("West bus station", .depot, -150,-38,37,18)
        place("Parcel exchange", .depot, -151,1,38,20)
        place("Water works", .mill, -203,1,35,24)
        place("Cooperative bank", .civic, -149,51,29,24,2)
        place("Fabric market", .bazaar, -203,54,38,24)
        place("Spice arcade", .bazaar, -150,101,40,23)
        place("Union house", .civic, -202,102,31,22,2)
        // On the eastern side, households share a school, clinic and play court.
        place("Tamarind court", .flats, 149,-79,34,19,4)
        place("Gulmohar court", .flats, 201,-79,38,18,3)
        place("Municipal school", .school, 151,-38,40,28,3)
        place("Reading rooms", .civic, 201,-33,30,22,2)
        place("Primary care", .school, 149,2,32,20,2)
        place("Dispensary", .bazaar, 202,3,29,18)
        place("East pavilion", .recreation, 149,44,23,9)
        place("Community hall", .civic, 203,54,38,28)
        place("Post office", .civic, 150,101,30,22)
        place("Rain court", .flats, 203,101,38,24,5)
        // Two inhabited cross-city belts, with an open, through-running central avenue.
        for side: Float in [-1,1] {
            let north = side < 0
            let prefix = north ? "North " : "South "
            for (i,x) in [Float(-201),-150,-91,-36,37,91,149,202].enumerated() {
                if !(north && i == 0) {
                    let uses: [Use] = north ? [.mill,.emergency,.school,.flats,.bazaar,.depot,.flats,.school]
                                             : [.bazaar,.civic,.recreation,.school,.flats,.civic,.emergency,.flats]
                    let names = north ? ["goods hall","fire station","engineering college","terraces","produce market","tram terminus","garden flats","arts school"]
                                      : ["flower exchange","registry","cricket pavilion","secondary school","courtyard flats","health centre","ambulance garage","balcony flats"]
                    let use = uses[i]
                    place(prefix + names[i], use, x, 149*side, Float(28+(i%3)*5), use == .recreation ? 10 : 24,
                          use == .flats ? 4 : use == .school ? 2 : 1)
                }
                let uses: [Use] = north ? [.mill,.mill,.depot,.bazaar,.civic,.school,.flats,.flats]
                                         : [.depot,.bazaar,.flats,.civic,.bazaar,.school,.flats,.recreation]
                let names = north ? ["weaving sheds","print works","goods station","iron market","ward office","training centre","workers court","orchard flats"]
                                  : ["bus exchange","potters arcade","stepwell flats","library","night market","nursery school","veranda flats","sports club"]
                place(prefix + names[i], uses[i], x, 205*side, Float(30+(i%3)*4), 25,
                      uses[i] == .flats ? 3+i%3 : uses[i] == .civic ? 2 : 1)
            }
        }
        return result
    }()
}
