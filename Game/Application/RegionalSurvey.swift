import AegisCore
import Foundation
import CoreText
import CoreGraphics
import MonsoonWorld
import simd

enum RegionalSurvey {
  struct Interrupted: Error, CustomStringConvertible {
    let description: String
  }
  /// Seed only the initial parked car at the harbour. After entry all position,
  /// heading and speed changes come from the normal player controller at 60 Hz.
  @discardableResult static func drive(_ layout: StreetLayout,
      capturePassMotion: ((QuarterSession,Int) throws -> Void)? = nil,
      sample: (QuarterSession,String) throws -> Void) throws -> Int {
    let nodes=RegionalAtlas.road.map { SIMD2($0.x,$0.z) }
    var s=QuarterSession(layout)
    let start=nodes[0], delta=nodes[1]-start, heading=atan2(delta.x,-delta.y)
    s.scene.car=Pose(position:start,heading:heading)
    let f=s.scene.car.forward
    let door=start + SIMD2(-f.y,f.x)*1.7
    s.scene.player=Pose(position:door,heading:heading)
    s.input.key(14,pressed:true); s.advance(StreetSimulation.fixedStep)
    s.input.key(14,pressed:false)
    for _ in 0..<360 where s.transfer != nil { s.advance(StreetSimulation.fixedStep) }
    guard s.scene.driving && s.transfer == nil else { throw Interrupted(description:"harbour entry failed: \(s.interaction) at \(door); \(s.event)") }
    try sample(s,"harbour")
    // An independent branch of the same arrival uses the normal brake, E exit and
    // walking input for a close inspection; the main drive continues uninterrupted.
    func inspectGate(_ arrival: QuarterSession) throws {
      var visitor=arrival
      for key: UInt16 in [0,2,13,1] { visitor.input.key(key,pressed:false) }
      visitor.input.key(1,pressed:true)
      for _ in 0..<240 where visitor.scene.speed>0.10 { visitor.advance(StreetSimulation.fixedStep) }
      visitor.input.key(1,pressed:false)
      visitor.input.key(14,pressed:true);visitor.advance(StreetSimulation.fixedStep)
      visitor.input.key(14,pressed:false)
      for _ in 0..<150 where visitor.transfer != nil { visitor.advance(StreetSimulation.fixedStep) }
      guard !visitor.scene.driving else { throw Interrupted(description:"gate exit failed") }
      let dest=SIMD2<Float>(-1340,-1364.3)
      for _ in 0..<420 {
        let v=dest-visitor.scene.player.position
        if simd_length(v)<0.2 { break }
        let heading=atan2(v.x,-v.y)
        visitor.look(dx:atan2(sin(heading-visitor.yaw),cos(heading-visitor.yaw))/0.0028,dy:0)
        visitor.input.key(13,pressed:true)
        visitor.advance(StreetSimulation.fixedStep)
      }
      visitor.input.key(13,pressed:false)
      guard simd_distance(visitor.scene.player.position,dest)<0.4 else {
        throw Interrupted(description:"gate walking approach failed at \(visitor.scene.player.position)")
      }
      let sight=SIMD2<Float>(-1338,-1358)-dest
      let heading=atan2(sight.x,-sight.y)
      visitor.look(dx:atan2(sin(heading-visitor.yaw),cos(heading-visitor.yaw))/0.0028,dy:(0.015-visitor.pitch)/0.0025)
      visitor.daylightSeconds=0;visitor.weather=QuarterWeather()
      try sample(visitor,"toll-lodge-on-foot")
    }
    let labels=[5:"varsha-east",12:"heritage",18:"rail-town",20:"foothills"]
    var peak:Float=0, capturedBridge=false, total=0
    for i in 1..<nodes.count {
      let a=nodes[i-1], b=nodes[i], axis=simd_normalize(b-a)
      var arrived=false
      let maxSteps=Int(simd_distance(a,b)*22)+900
      for _ in 0..<maxSteps {
        let p=s.scene.car.position, along=simd_dot(p-a,axis)
        if simd_distance(b,p)<3.2 || along>=simd_distance(b,a) { arrived=true;break }
        let target=a+axis*min(simd_distance(b,a),along+7)
        let v=target-p, front=s.scene.car.forward
        let error=atan2(front.x*v.y-front.y*v.x,simd_dot(front,v))
        let limit:Float=abs(error)>0.40 || simd_distance(p,b)<18 ? 3.5 : 12
        s.input.key(13,pressed:s.scene.speed<limit)
        s.input.key(1,pressed:s.scene.speed>limit+0.85)
        s.input.key(0,pressed:error < -0.015)
        s.input.key(2,pressed:error > 0.015)
        s.advance(StreetSimulation.fixedStep);total+=1
        if !capturedBridge && i==15 && p.x > -1354 {
          try sample(s,"gate-approach");try inspectGate(s); capturedBridge=true
        }
        peak=max(peak,RegionalAtlas.carriageway(p).distance)
      }
      guard arrived else { throw Interrupted(description:"leg \(i) stopped at \(s.scene.car.position) heading \(s.scene.car.heading) speed \(s.scene.speed)") }
      if let name=labels[i] { try sample(s,name) }
    }
    for key:UInt16 in [0,2,13,1] { s.input.key(key,pressed:false) }
    for _ in 0..<900 where s.scene.speed>0.03 { s.advance(StreetSimulation.fixedStep) }
    guard peak < 5.5 else { throw Interrupted(description:"path deviated \(peak) metres") }
    try sample(s,"kesar-pass")
    s.input.key(14,pressed:true);s.advance(StreetSimulation.fixedStep);s.input.key(14,pressed:false)
    for _ in 0..<150 { s.advance(StreetSimulation.fixedStep) }
    guard !s.scene.driving && s.transfer == nil else { throw Interrupted(description:"pass exit failed") }
    try sample(s,"pass-on-foot")
    // Branch from the real arrival. Movement and camera changes use the same
    // input path as play, leaving the main drive and reset state untouched.
    var visitor = s
    let rock = KesarOutcrop.instances[0]
    let startFoot = visitor.scene.player.position
    var motionSteps = 0
    func captureStep() throws {
      guard let capturePassMotion else { return }
      motionSteps += 1
      if motionSteps.isMultiple(of: 2) {
        let frame = motionSteps / 2 - 1
        guard frame < 210 else { throw Interrupted(description:"outcrop motion exceeds 210 frames") }
        try capturePassMotion(visitor, frame)
      }
    }
    visitor.input.key(13,pressed:true)
    var contact = false
    for tick in 0..<900 {
      let position = visitor.scene.player.position
      let toward = rock.center - position
      let direction = simd_normalize(toward)
      let heading = atan2(direction.x, -direction.y)
      visitor.look(dx:atan2(sin(heading-visitor.yaw),cos(heading-visitor.yaw))/0.0028,
                   dy:tick == 0 ? (0.12-visitor.pitch)/0.0025 : 0)
      visitor.advance(StreetSimulation.fixedStep)
      try captureStep()
      if tick == 60 { try sample(visitor,"pass-outcrop-approach") }
      let next = visitor.scene.player.position
      if simd_distance(next,rock.center) < 3
          && simd_distance(position,next) < 0.003
          && KesarOutcrop.blocksWalk(from: next, to: next + direction * 0.08, radius: 0.28) {
        contact = true
        break
      }
    }
    visitor.input.key(13,pressed:false)
    guard contact, simd_distance(startFoot,visitor.scene.player.position) > 1 else {
      throw Interrupted(description:"outcrop approach failed at \(visitor.scene.player.position)")
    }
    let touch = visitor.scene.player.position
    try sample(visitor,"pass-outcrop-contact")
    var lightCheck = visitor
    lightCheck.daylightSeconds = 0
    lightCheck.weather = QuarterWeather()
    try sample(lightCheck,"pass-outcrop-dry-day")
    lightCheck.daylightSeconds = 360
    lightCheck.weather.advance(62)
    try sample(lightCheck,"pass-outcrop-wet-dusk")
    visitor.input.key(1,pressed:true)
    for _ in 0..<120 {
      visitor.advance(StreetSimulation.fixedStep)
      try captureStep()
    }
    visitor.input.key(1,pressed:false)
    guard simd_distance(touch,visitor.scene.player.position) > 1 else {
      throw Interrupted(description:"outcrop retreat failed at \(visitor.scene.player.position)")
    }
    try sample(visitor,"pass-outcrop-retreat")
    s.input.key(15,pressed:true);s.advance(StreetSimulation.fixedStep)
    guard s.scene.player.position==layout.playerStart && !s.scene.driving else {
      throw Interrupted(description:"regional restart failed")
    }
    print("Harbour to Kesar Pass · \(total) driving steps · maximum centreline offset \(peak) m")
    return total
  }

  /// Reproducible close checks at the resident's own destination. These seed Kavya
  /// beside each errand independently; the continuous harbour drive remains separate.
  static func meetResidents(_ layout:StreetLayout, sample:(QuarterSession,String)throws->Void)throws {
    let leads = RegionalLead.allCases.map { "\($0.rawValue) (\($0.age))" }
    print("Lead cast · "+leads.joined(separator:" and "))
    for (i,person) in RegionalResident.roster.enumerated() {
      var visitor=QuarterSession(layout)
      let period=2*(simd_distance(person.start,person.end)/person.speed+person.dwell)
      visitor.time=period-person.phase+0.7
      let pose=person.scheduled(visitor.time), front=SIMD2(sin(pose.heading),-cos(pose.heading))
      visitor.scene.player.position=pose.position+front*1.59
      // Keep Kavya facing the resident and use the normal player-controlled orbit
      // from the side so their head and work clothes stay visible beside her.
      visitor.facing=atan2(-front.x,front.y)
      visitor.yaw=visitor.facing+0.94
      visitor.pitch=0.18
      visitor.advance(StreetSimulation.fixedStep)
      guard case .greetRegional(let who)=visitor.interaction,who==i else {
        throw Interrupted(description:"missing greeting for \(person.name)")
      }
      let prefix="resident-"+person.name.lowercased()
      try sample(visitor,prefix+"-approach")
      visitor.input.key(14,pressed:true);visitor.advance(StreetSimulation.fixedStep)
      visitor.input.key(14,pressed:false)
      for _ in 0..<22 { visitor.advance(StreetSimulation.fixedStep) }
      guard visitor.event.hasPrefix(person.name+":") else { throw Interrupted(description:"missing reply for \(person.name)") }
      print("\(person.name) · \(person.job) · \(person.goal) · \(visitor.event)")
      try sample(visitor,prefix+"-reply")
    }
  }
  static func overview(_ export:SmokeFrameExport) throws {
    let w=1152,h=768
    var pixels=[UInt32](repeating:0,count:w*h)
    for j in 0..<h { for i in 0..<w {
      let p=RegionalAtlas.bounds.lower+SIMD2((Float(i)+0.5)*6000/Float(w),(Float(j)+0.5)*4000/Float(h))
      let y=RegionalAtlas.ground(p), xSlope=RegionalAtlas.ground(p+[4,0])-y
      let relief=min(1.18,max(0.63,0.94+xSlope*0.052))
      var color=SIMD3<Float>(0.43,0.55,0.34)
      if y>400 { color=y>660 ? [0.91,0.93,0.94] : [0.52,0.55,0.51] }
      if RegionalAtlas.bank(p)<0 { color=[0.23,0.53,0.61] }
      else if CityPlan.bounds.contains(p) { color=[0.69,0.61,0.53] }
      color *= relief
      if RegionalAtlas.carriageway(p).distance<7 { color=[0.97,0.75,0.35] }
      if RegionalAtlas.stops.contains(where:{simd_distance(p,$0.point)<25}) { color=[0.97,0.96,0.85] }
      let c=simd_clamp(color*255,.zero,SIMD3(repeating:255))
      pixels[j*w+i]=0xff000000|UInt32(c.x)<<16|UInt32(c.y)<<8|UInt32(c.z)
    }}
    try pixels.withUnsafeMutableBytes { bytes in
      guard let cg=CGContext(data:bytes.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue|CGImageAlphaInfo.premultipliedFirst.rawValue)
      else { throw Interrupted(description:"overview context") }
      func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat) {
        let attr=[NSAttributedString.Key(kCTFontAttributeName as String):CTFontCreateWithName("HelveticaNeue-Medium" as CFString,size,nil),
                  NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:1,alpha:1)] as [NSAttributedString.Key:Any]
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:attr))
        let width=CTLineGetTypographicBounds(line,nil,nil,nil)
        cg.setFillColor(CGColor(gray:0.09,alpha:0.77))
        cg.fill(CGRect(x:x-4,y:y-4,width:width+8,height:size+6))
        cg.textPosition=CGPoint(x:x,y:y);CTLineDraw(line,cg)
      }
      for site in RegionalAtlas.sites {
        let b=site.bounds
        cg.setFillColor(CGColor(red:0.46,green:0.31,blue:0.19,alpha:1))
        cg.fill(CGRect(x:Double(b.lower.x+3000)*0.192,y:Double(1000-b.upper.y)*0.192,
          width:Double(b.upper.x-b.lower.x)*0.192,height:Double(b.upper.y-b.lower.y)*0.192))
      }
      for stop in RegionalAtlas.stops {
        label(stop.name,CGFloat(stop.point.x+3000)*0.192+8,CGFloat(1000-stop.point.y)*0.192+6,15)
      }
      label("Kesar Range",890,713,16);label("Mangrove Estuary",69,154,15)
      label("Monsoon Sea",488,40,16);label("1 km",50,687,13)
      cg.setFillColor(CGColor(gray:1,alpha:1));cg.fill(CGRect(x:48,y:680,width:192,height:3))
    }
    try export.write(pixels,width:w,height:h,name:"regional-survey.png")
  }
}
