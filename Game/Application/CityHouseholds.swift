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
    case idris, elena, mahesh, lin, bisi, omar, sofia
  }
  struct Person {
    let id, name: String
    let age: Int
    let relation: Relation
    let appearance: Appearance
    let workplace: String?
    var usesTeaPerformance: Bool { id == "dev" }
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
        member("nila","Nila",43,.partner,.bisi,"city.dispensary"),
        member("vivek","Vivek",46,.partner,.idris),
        member("rhea","Rhea",18,.daughter,.lin)]),
      Family(address:"city.gulmohar-court",surname:"Naik",members:[
        member("anita","Anita",70,.partner,.sofia),member("ravi","Ravi",73,.partner,.mahesh)]),
      Family(address:"city.rain-court",surname:"D'Souza",members:[
        member("leon","Leon",42,.partner,.omar),member("mira","Mira",44,.partner,.elena),
        member("ruben","Ruben",18,.twinSon,.idris),member("tanya","Tanya",18,.twinDaughter,.lin)]),
      Family(address:"city.north-terraces",surname:"Patil",members:[
        member("aarti","Aarti",39,.partner,.elena,"city.north-iron-market"),member("ashwin","Ashwin",40,.partner,.omar)]),
      Family(address:"city.north-garden-flats",surname:"Kamat",members:[
        member("farida","Farida",45,.partner,.bisi,"city.north-produce-market"),member("salim","Salim",47,.partner,.mahesh),
        member("amir","Amir",18,.son,.omar)]),
      Family(address:"city.north-workers-court",surname:"Bose",members:[
        member("asha","Asha",58,.sister,.sofia),member("arun","Arun",61,.brother,.mahesh)]),
      Family(address:"city.north-orchard-flats",surname:"Pinto",members:[
        member("clara","Clara",65,.partner,.elena),member("joel","Joel",68,.partner,.idris)]),
      Family(address:"city.south-courtyard-flats",surname:"Rao",members:[
        member("tara","Tara",32,.partner,.lin,"city.south-night-market"),member("ajay","Ajay",34,.partner,.omar)]),
      Family(address:"city.south-stepwell-flats",surname:"Joshi",members:[
        member("geeta","Geeta",49,.partner,.sofia,"city.south-potters-arcade"),
        member("manan","Manan",50,.partner,.idris,"city.south-flower-exchange"),member("ira","Ira",18,.daughter,.elena)]),
      Family(address:"city.south-veranda-flats",surname:"Shaikh",members:[
        member("iman","Iman",39,.parent,.bisi),member("ayaz","Ayaz",18,.son,.omar)]),
      Family(address:"city.south-balcony-flats",surname:"Menon",members:[
        member("leela","Leela",74,.partner,.sofia),member("narayan","Narayan",76,.partner,.mahesh)]),
      Family(address:"quarter.west-gallery-north",surname:"Shah",members:[
        member("kabir","Kabir",48,.partner,.idris,"city.cotton-exchange"),
        member("jaya","Jaya",47,.partner,.elena,"city.fabric-market"),
        member("diya","Diya",18,.daughter,.lin)]),
      Family(address:"quarter.west-gallery-south",surname:"Sawant",members:[
        member("dev","Dev",51,.partner,.mahesh,"quarter.varsha-tea"),
        member("meenal","Meenal",48,.partner,.bisi,"city.spice-arcade")])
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

  static func walkingSpeed(age: Int) -> Float { age >= 65 ? 1.10 : 1.48 }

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
    walkingSpeed = Self.walkingSpeed(age:person.age)
    duration = (sums.last ?? 0) / walkingSpeed
  }

  /// The twelve-minute local day starts at 09:00 in the normal game.
  func pose(daylightSeconds: Float) -> Pose {
    guard let end = path.last, path.count > 1, duration > 0 else {
      return Pose(point:home,heading:homeHeading,speed:0,cycle:0,activity:.atHome)
    }
    // Center the morning departure on zero so a route may span midnight.
    let sinceDeparture = (daylightSeconds + 270 - (opens-duration) + 720)
      .truncatingRemainder(dividingBy:720)
    let shiftEnd = duration + closes-opens
    if sinceDeparture >= duration, sinceDeparture < shiftEnd {
      return Pose(point:end,heading:workHeading,speed:0,cycle:0,activity:errand == nil ? .atWork : .atErrand)
    }
    if sinceDeparture >= shiftEnd + duration {
      return Pose(point:home,heading:homeHeading,speed:0,cycle:0,activity:.atHome)
    }
    let outward = sinceDeparture < duration
    let elapsed = min(duration,max(0,outward ? sinceDeparture : sinceDeparture-shiftEnd))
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
      let seniors = names.count == 2 && index % 4 == 1
      let parents: [Appearance] = [.idris,.omar,.mahesh]
      let partners: [Appearance] = [.elena,.bisi,.sofia]
      let members: [Person] = names.enumerated().map { slot,name in
        let relation: Relation
        switch slot {
        case 0,1: relation = .partner
        case 2 where names.count == 4: relation = .twinDaughter
        case 3: relation = .twinSon
        default: relation = index.isMultiple(of:3) ? .daughter : .son
        }
        let age = slot > 1 ? 18 : (seniors ? 69 : 39)+index%8+slot
        let appearance: Appearance = slot == 0 ? parents[index%3] :
          slot == 1 ? partners[index%3] : (relation == .daughter || relation == .twinDaughter ? .lin : .omar)
        let id = address+"."+name.lowercased()
        let workplace = id == "regional.sangam.courtyard-07.meera" ? RegionalShops.sangam.id : nil
        return Person(id:id,name:name,age:age,relation:relation,appearance:appearance,workplace:workplace)
      }
      return Family(address:address,surname:surname,members:members)
    }
  }()
}
