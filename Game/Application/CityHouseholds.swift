import AegisCore
import Foundation
import MonsoonWorld
import simd

/// Game-authored identities. A worker is the same person at home, on the way
/// to work and at their counter. The clock can reconstruct any day on revisit.
enum CityHouseholds {
  enum Relation: String {
    case partner, son, daughter, twinSon, twinDaughter, sister, brother, parent

  }
  enum Appearance: Int {
    // Indices refer to the shared private LOD and walk clips loaded for the regional residents.
    // Slot zero is reserved for Idris. Keep the actor, eye height and stride in sync.
    case elena = 1, mahesh, lin, bisi, omar, sofia

    var gender: Gender {
      switch self {
      case .elena, .sofia: return .woman
      case .mahesh, .lin, .bisi, .omar: return .man
      }
    }
  }
  enum Gender { case woman, man }

  /// Stable across launches, streaming and job changes. Only garment slots receive pigments.
  struct Style: Equatable {
    let shirt, trousers, trim: SIMD3<Float>
    let pace, earlyHour, eveningHour: Float
    // Signed lateral and anterior offsets in metres for the fitted cheeks.
    let cheek: SIMD2<Float>
    let interest: Int

    init(id: String) {
      let key = id.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
      let shape = ProgressiveScatter2D(seed: key ^ 0x472d).point(at: 0)
      cheek = SIMD2((shape.x-0.5)*0.0048,(shape.y-0.5)*0.0036)
      let dye = ProgressiveScatter2D(seed: key).point(at: 0)
      let weave = ProgressiveScatter2D(seed: key ^ 0x96ca).point(at: 0)
      let timing = ProgressiveScatter2D(seed: key ^ 0xa835).point(at: 0)
      let fabric: [SIMD3<Float>] = [
        [0.064,0.163,0.218], [0.325,0.111,0.067], [0.076,0.186,0.123], [0.337,0.229,0.086],
        [0.238,0.106,0.172], [0.094,0.111,0.186], [0.387,0.325,0.236], [0.056,0.189,0.187]
      ]
      let bottoms: [SIMD3<Float>] = [[0.052,0.079,0.107], [0.102,0.088,0.073], [0.068,0.077,0.073]]
      shirt = fabric[Int(dye.x * 8)] * (0.68 + 0.61 * dye.y)
      trousers = bottoms[Int(weave.x * 3)] * (0.72 + 0.54 * weave.y)
      trim = weave.y < 0.5 ? shirt * 0.42 : shirt * 0.62 + SIMD3(0.14,0.102,0.065)
      pace = 1.36 + 0.22 * timing.x
      earlyHour = 6 + 4 * timing.y
      eveningHour = 16 + 5 * weave.x
      interest = Int((key >> 16) % 6)
    }

    // Small shifts of attention around the surveyed home position. Never
    // translate through furniture or advance a worker's departure clock.
    func homeTurn(hour: Float, rain: Float) -> Float {
      let distance = min(abs(hour - earlyHour), abs(hour - eveningHour))
      let focus = max(0, 1 - distance / 1.4)
      let sign: Float = interest.isMultiple(of: 2) ? 1 : -1
      return sign * (0.36 * focus * focus + 0.17 * rain)
    }

    func thought(hour: Float, rain: Float) -> String {
      let wet = rain > 0.35
      let later = hour >= eveningHour
      switch interest {
      case 0: return wet ? "The basil can stay out. I need to bring the chillies in."
        : later ? "I water the pots after sunset." : "I want to see if the basil has taken."
      case 1: return wet ? "I like to sketch the rain running down the glass."
        : later ? "I have one page left in my sketchbook." : "The shadows here are best before noon."
      case 2: return wet ? "The laundry will have to dry inside today."
        : later ? "I'm mending a torn cuff tonight." : "I need to get the washing out while it's clear."
      case 3: return wet ? "Rain like this always makes me want hot pakoras."
        : later ? "I promised to make dal tonight." : "I've left the lentils soaking for dinner."
      case 4: return wet ? "I can hear the drains filling from here."
        : later ? "I take a short walk once it cools off." : "I'm saving my walk for the cool of the evening."
      default: return wet ? "I can barely hear the radio over that rain."
        : later ? "I'm listening for the evening scores." : "I try to catch the local news before lunch."
      }
    }

    func pigment(slot: UInt16) -> SIMD3<Float>? {
      switch slot {
      case 3: return shirt
      case 4: return trousers
      case 9: return trim
      default: return nil
      }
    }
  }
  struct Person {
    let id, name: String
    let age: Int
    let relation: Relation
    let appearance: Appearance
    let workplace: String?
    let style: Style
    var usesTeaPerformance: Bool { id == "dev" }
    var walkingSpeed: Float { usesTeaPerformance ? 1.48 : style.pace }

    init(id: String, name: String, age: Int, relation: Relation, appearance: Appearance, workplace: String?) {
      self.id = id
      self.name = name
      self.age = age
      self.relation = relation
      self.appearance = appearance
      self.workplace = workplace
      style = Style(id: id)
    }
  }
  struct Family {
    let address, surname: String
    let members: [Person]

    func introduction(by person: Person) -> String {
      let others = members.filter { $0.id != person.id }
      let twins = members.filter { $0.relation == .twinSon || $0.relation == .twinDaughter }
      let adults = others.filter { $0.relation == .partner || $0.relation == .parent }
      let parents = adults.map(\.name).joined(separator:" and ")
      switch person.relation {
      case .twinSon, .twinDaughter:
        if let twin = twins.first(where: { $0.id != person.id }) {
          return "\(twin.name) and I are twins. We're \(person.age). We live here with \(parents)."
        }
      case .son, .daughter:
        return "I'm \(person.age). I live here with \(parents)."
      case .sister, .brother:
        if let sibling = others.first { return "I share this place with my \(sibling.relation.rawValue), \(sibling.name)." }
      case .partner, .parent:
        let partner = others.first { $0.relation == .partner }
        if twins.count == 2 {
          return "\(twins[0].name) and \(twins[1].name) are our twins. They're \(twins[0].age)."
        }
        if let child = others.first(where: { $0.relation == .son || $0.relation == .daughter }) {
          let whose = partner == nil ? "My" : "Our"
          return "\(whose) \(child.relation.rawValue) \(child.name) is \(child.age). This is our home."
        }
        if let partner { return "\(partner.name) and I live here together." }
      }
      return "Welcome to the \(surname) home."
    }
  }
  struct Errand {
    let destination: String
    let arrival, stay: Float
    let activity: String

    init(_ destination: String, hour: Float, stay: Float, activity: String) {
      self.destination = destination
      arrival = hour * 30
      self.stay = stay
      self.activity = activity
    }
  }

  static let errands: [String:Errand] = [
    "ashwin": Errand("city.north-produce-market",hour:11,stay:24,activity:"I came for vegetables. Aarti is at the iron market today."),
    "rhea": Errand("city.reading-rooms",hour:10.5,stay:30,activity:"I come here to read in the mornings. It is quieter than the court."),
    "ravi": Errand("city.primary-care",hour:11.5,stay:21,activity:"I’m here to ask about my next checkup. Anita is back at the court."),
    "tanya": Errand("city.east-pavilion",hour:16,stay:30,activity:"I take a walk out here most afternoons."),
    "salim": Errand("city.north-ward-office",hour:13,stay:22,activity:"I brought a form to the ward office. I’ll head home soon."),
    "asha": Errand("city.north-training-centre",hour:10,stay:26,activity:"I’m checking the training schedule before I head home."),
    "clara": Errand("city.north-arts-school",hour:14,stay:24,activity:"I came to ask when the next evening class starts."),
    "ajay": Errand("city.south-library",hour:11.5,stay:36,activity:"I make a library stop while Tara gets ready for her shift."),
    "ira": Errand("city.south-cricket-pavilion",hour:16,stay:28,activity:"I like to walk by the cricket grounds in the afternoon."),
    "ayaz": Errand("city.south-sports-club",hour:15.5,stay:24,activity:"I’m here to check when the court is free."),
    "leela": Errand("city.south-health-centre",hour:10,stay:24,activity:"I’m checking the clinic hours before I bring Narayan."),
  ]

  static let regionalErrands: [String:Errand] = [
    "regional.sangam.courtyard-07.venu": Errand(
      "regional.sangam.provisions",hour:11,stay:22,
      activity:"I'm picking up a few things for home. Meera is working today."),
    "regional.sangam.courtyard-05.urmi": Errand(
      "regional.sangam.provisions",hour:14,stay:22,
      activity:"I'm looking for supplies before I head back to the courtyard.")
  ]

  static let families: [Family] = {
    func member(_ id: String, _ name: String, _ age: Int, _ relation: Relation, _ appearance: Appearance,
                _ job: String? = nil) -> Person {
      Person(id:id,name:name,age:age,relation:relation,appearance:appearance,workplace:job)
    }
    return [
      Family(address:"city.tamarind-court",surname:"Desai",members:[
        member("nila","Nila",43,.partner,.sofia,"city.dispensary"),
        member("vivek","Vivek",46,.partner,.bisi),
        member("rhea","Rhea",18,.daughter,.elena)]),
      Family(address:"city.gulmohar-court",surname:"Naik",members:[
        member("anita","Anita",46,.partner,.sofia),member("ravi","Ravi",48,.partner,.mahesh)]),
      Family(address:"city.rain-court",surname:"D'Souza",members:[
        member("leon","Leon",42,.partner,.omar),member("mira","Mira",44,.partner,.elena),
        member("ruben","Ruben",18,.twinSon,.lin),member("tanya","Tanya",18,.twinDaughter,.sofia)]),
      Family(address:"city.north-terraces",surname:"Patil",members:[
        member("aarti","Aarti",39,.partner,.elena,"city.north-iron-market"),member("ashwin","Ashwin",40,.partner,.omar)]),
      Family(address:"city.north-garden-flats",surname:"Kamat",members:[
        member("farida","Farida",45,.partner,.sofia,"city.north-produce-market"),member("salim","Salim",47,.partner,.mahesh),
        member("amir","Amir",18,.son,.omar)]),
      Family(address:"city.north-workers-court",surname:"Bose",members:[
        member("asha","Asha",34,.sister,.sofia),member("arun","Arun",37,.brother,.mahesh)]),
      Family(address:"city.north-orchard-flats",surname:"Pinto",members:[
        member("clara","Clara",40,.partner,.elena),member("joel","Joel",43,.partner,.omar)]),
      Family(address:"city.south-courtyard-flats",surname:"Rao",members:[
        member("tara","Tara",32,.partner,.elena,"city.south-night-market"),member("ajay","Ajay",34,.partner,.omar)]),
      Family(address:"city.south-stepwell-flats",surname:"Joshi",members:[
        member("geeta","Geeta",49,.partner,.sofia,"city.south-potters-arcade"),
        member("manan","Manan",50,.partner,.mahesh,"city.south-flower-exchange"),member("ira","Ira",18,.daughter,.elena)]),
      Family(address:"city.south-veranda-flats",surname:"Shaikh",members:[
        member("iman","Iman",39,.parent,.elena),member("ayaz","Ayaz",18,.son,.omar)]),
      Family(address:"city.south-balcony-flats",surname:"Menon",members:[
        member("leela","Leela",47,.partner,.sofia),member("narayan","Narayan",50,.partner,.mahesh)]),
      Family(address:"quarter.west-gallery-north",surname:"Shah",members:[
        member("kabir","Kabir",48,.partner,.bisi,"city.cotton-exchange"),
        member("jaya","Jaya",47,.partner,.elena,"city.fabric-market"),
        member("diya","Diya",18,.daughter,.sofia)]),
      Family(address:"quarter.west-gallery-south",surname:"Sawant",members:[
        member("dev","Dev",50,.partner,.mahesh,"quarter.varsha-tea"),
        member("meenal","Meenal",48,.partner,.sofia,"city.spice-arcade")])
    ]
  }()
}

struct HouseholdRoutine {
  enum Activity { case atHome, goingToWork, atWork, goingOnErrand, atErrand, goingHome }
  struct Pose {
    let point: SIMD2<Float>
    let heading, speed: Float
    var cycle: Float
    let activity: Activity
  }
  let person: CityHouseholds.Person
  let family: CityHouseholds.Family
  let home: SIMD2<Float>
  let homeHeading: Float
  let workHeading: Float
  let errand: CityHouseholds.Errand?
  private let path: [SIMD2<Float>]
  private let cumulative: [Float]
  let opens, closes: Float
  let duration: Float
  let walkingSpeed: Float

  var walkCycleDistance: Float {
    person.usesTeaPerformance ? QuarterAdult.dev.walkingStrideLength
      : RegionalResident.roster[person.appearance.rawValue].walkCycleDistance
  }

  init(person: CityHouseholds.Person, family: CityHouseholds.Family, home: SIMD2<Float>,
       homeHeading: Float, workHeading: Float, route: [SIMD2<Float>], opens: Float, closes: Float,
       errand: CityHouseholds.Errand? = nil) {
    self.person = person
    self.family = family
    self.home = home
    self.homeHeading = homeHeading
    self.workHeading = workHeading
    self.errand = errand
    path = route
    var sums: [Float] = []
    for (i,p) in route.enumerated() {
      sums.append(i == 0 ? 0 : sums[i-1] + simd_distance(route[i-1],p))
    }
    cumulative = sums
    self.opens = opens
    self.closes = closes
    walkingSpeed = person.walkingSpeed
    duration = (sums.last ?? 0) / walkingSpeed
  }

  /// The twelve-minute local day starts at 09:00 in the normal game.
  func pose(daylightSeconds: Float) -> Pose {
    guard let end = path.last, path.count > 1, duration > 0 else {
      return Pose(point:home,heading:homeHeading,speed:0,cycle:0,activity:.atHome)
    }
    // Resolve both shift boundaries before adding the fractional walk time.
    // Otherwise changing a path by centimetres can keep a seller on duty at closing.
    func local(_ mark: Float) -> Float { (mark - 270 + 720).truncatingRemainder(dividingBy:720) }
    let remainder = daylightSeconds.truncatingRemainder(dividingBy:720)
    let clock = remainder < 0 ? remainder + 720 : remainder
    let start = local(opens), finish = local(closes)
    let onDuty = start <= finish ? clock >= start && clock < finish : clock >= start || clock < finish
    if onDuty {
      return Pose(point:end,heading:workHeading,speed:0,cycle:0,activity:errand == nil ? .atWork : .atErrand)
    }
    let untilStart = start - clock + (clock > start ? 720 : 0)
    let sinceEnd = clock - finish + (clock < finish ? 720 : 0)
    let outward = untilStart <= duration
    if !outward && sinceEnd >= duration {
      return Pose(point:home,heading:homeHeading,speed:0,cycle:0,activity:.atHome)
    }
    let elapsed = outward ? duration - untilStart : sinceEnd
    let total = cumulative[cumulative.count-1]
    let ramp = min(0.48,duration/2)
    let edge = min(elapsed,duration-elapsed)
    var travelled = elapsed*walkingSpeed
    var stride: Float = 1
    if errand != nil && edge < ramp {
      let t = edge/ramp
      let eased = walkingSpeed * edge*t*(2-t)
      travelled = elapsed < ramp ? eased : total-eased
      stride = min(1,t*(4-3*t))
    }
    let distance = outward ? travelled : total-travelled
    let before = point(at: max(0,distance-0.35))
    let after = point(at: min(total,distance+0.35))
    let direction = outward ? after-before : before-after
    var heading = atan2(direction.x,-direction.y)
    if errand != nil && edge < ramp {
      let facingHome = (elapsed < ramp) == outward
      let restHeading = facingHome ? homeHeading : workHeading
      let delta = atan2(sin(heading-restHeading),cos(heading-restHeading))
      let t = edge/ramp
      heading = restHeading + delta*t*t*(3-2*t)
    }
    let activity: Activity = outward ? (errand == nil ? .goingToWork : .goingOnErrand) : .goingHome
    return Pose(point:point(at:distance),heading:heading,speed:stride,
                cycle:(travelled / walkCycleDistance).truncatingRemainder(dividingBy:1),activity:activity)
  }

  private func point(at distance: Float) -> SIMD2<Float> {
    var low = 1, high = path.count-1
    while low < high {
      let mid = (low+high)/2
      if cumulative[mid] < distance { low = mid+1 } else { high = mid }
    }
    let length = max(0.0001,cumulative[low]-cumulative[low-1])
    let along = max(0,min(1,(distance-cumulative[low-1])/length))
    return path[low-1] + (path[low]-path[low-1])*along
  }
}

extension CityHouseholds {
  /// Each row belongs to one permanent surveyed home. HUD labels and resident
  /// IDs keep their identity when buildings are streamed out and back in.
  static let regionalFamilies: [Family] = {
    let rows: [(String,String,[String])] = [
      ("western.courtyard-01","Trivedi",["Kiran","Sarita","Neha"]),
      ("western.courtyard-02","Shinde",["Umesh","Prabha"]),
      ("western.courtyard-03","Fernandes",["Luis","Rosa","Alina","Evan"]),
      ("western.courtyard-04","Das",["Nikhil","Indira"]),
      ("western.courtyard-05","Mistry",["Pranav","Sonal","Krish"]),
      ("western.courtyard-06","Khan",["Yusuf","Zoya"]),
      ("sangam.courtyard-01","Pawar",["Suresh","Nanda","Tanvi"]),
      ("sangam.courtyard-02","Dey",["Anjan","Mala"]),
      ("sangam.courtyard-03","Samant",["Kedar","Vaiju","Kuhu","Omkar"]),
      ("sangam.courtyard-04","Rathod",["Hiren","Nita"]),
      ("sangam.courtyard-05","Choksi",["Lalit","Urmi","Ishaan"]),
      ("sangam.courtyard-06","Almeida",["Carlos","Olga"]),
      ("sangam.courtyard-07","Nair",["Venu","Meera","Anu"]),
      ("sangam.courtyard-08","Sethi",["Harsh","Rekha"]),
      ("foothill.hut-01","Dalvi",["Dilip","Sunita","Tejal"]),
      ("foothill.hut-02","Borkar",["Mohan","Prema"]),
      ("foothill.hut-03","More",["Satish","Gauri","Avni","Yash"]),
      ("foothill.hut-04","Koli",["Datta","Vimala"]),
      ("foothill.hut-05","Chavan",["Pankaj","Usha","Viraj"]),
      ("foothill.hut-06","Pal",["Harish","Sima"])
    ]
    return rows.enumerated().map { index, row in
      let (site,surname,names) = row
      let address = "regional." + site
      let fathers: [Appearance] = [.bisi,.omar,.mahesh]
      let mother: Appearance = index.isMultiple(of: 2) ? .elena : .sofia
      let members: [Person] = names.enumerated().map { slot,name in
        let relation: Relation
        switch slot {
        case 0,1: relation = .partner
        case 2 where names.count == 4: relation = .twinDaughter
        case 3: relation = .twinSon
        default: relation = index.isMultiple(of:3) ? .daughter : .son
        }
        let adult = names.count == 2 ? 23 + (index * 7) % 26 : 40 + index % 9
        let age = slot > 1 ? 18 + index % 5 : adult + slot
        let appearance: Appearance
        switch relation {
        case .daughter, .twinDaughter: appearance = mother == .elena ? .sofia : .elena
        case .son, .twinSon: appearance = .lin
        default: appearance = slot == 0 ? fathers[index % fathers.count] : mother
        }
        let id = address+"."+name.lowercased()
        let workplace = id == "regional.sangam.courtyard-07.meera" ? RegionalShops.sangam.id : nil
        return Person(id:id,name:name,age:age,relation:relation,appearance:appearance,workplace:workplace)
      }
      return Family(address:address,surname:surname,members:members)
    }
  }()
}
