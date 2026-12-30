#include <metal_stdlib>
#ifndef MR_DISTRICT_DETAIL
#define MR_DISTRICT_DETAIL 0
#endif
using namespace metal;

inline float4 districtProject(float4x4 vp,float4 point,int finish=-1) {
#if MR_LANDSCAPE
    // The rigid velocity pass compares against raster depth. Keep the same
    // product for every hatch, door, steering and wheel material assigned
    // by QuarterPlayRenderer.draws, including the untagged mesh slot.
    if(finish==0 || finish==10 || finish==14 || finish==15 || finish==22) return vp*point;
    return aegis_land::project_forward(vp,point);
#else
    return vp*point;
#endif
}

struct Vtx { float4 p,n,uv,tint; };
struct Uniforms { float4x4 vp, light, model, inverseVP; float4 eye, color, surface, motion, phase, interaction, posture, weather, sunlight, carLamps, clipPlane, roadReflection, ambientContact, bedrock, teaMinimum, teaMaximum, roomLight, roomBounds, homeWindow, homeOpening, castClimate, shopBounds, shopDoor, shopCanopy, shopHeight, phonePose, skeletal, bungalowLighting, garmentDynamics, faceOverlay, garmentGrip, neighborMotion, neighborPosture, photoCastPosture, lowlandAir, teaStudy, teaPeople; float4x4 teaTracksA, teaTracksB; float4 teaTrackBounds, refinement, regionalWindow, terrainWindow, districtStudy, shopFloors, timber, timberLayer, timberDetail, stone, stoneLayer, stoneDetail, living, trafficA, trafficB, quality; float4x4 shoes, walkers; float4 marketCar, marketAxle; float4 textile; float4x4 playerSoles; float4 launch, wheelPlane; float4x4 commuterFrames, vehicleClip, washNear, washFar; };
// Cull all three vertices of a resident horizon triangle together before
// rasterization. Use the same committed half-open window as the fragment guard.
inline float4 horizonClip(float4 projected, int finish, float2 sector, constant Uniforms &u) {
    if(finish==28 && u.terrainWindow.z>u.terrainWindow.x &&
       all(sector>=u.terrainWindow.xy) && all(sector<u.terrainWindow.zw))
        return float4(0.,0.,-1.,1.);
    return projected;
}
inline float4 objectClip(float3 local,float3 world,constant Uniforms &u) {
    if(u.quality.z>.5) return u.vehicleClip*float4(local,1.);
    return districtProject(u.vp,float4(world,1.),int(u.surface.z));
}
struct PlayerJointUniform { float4 bodyMotion, waistAndTurn, neckPivot, headPivot, headAngles, skullRotation, skullOrigin; float steeringCycle; };
struct SkeletalInfluence { ushort4 joints; float4 weights; };
struct PackedPose { packed_short3 pos; packed_short3 norm; };
struct FootFit { float4x4 joints[6]; float4 enabled; };
struct VertexOut { float4 position [[position]]; float clip [[clip_distance]]; float3 world, normal; float2 uv; float4 color; float4 light; float3 backsplash [[flat]]; };
// The ordinary regional game has no optional landscape, market, bungalow,
// tea-study or district-study modes. Callers leave this undefined or false
// unless all corresponding uniform flags are guaranteed to be inactive.
constant bool ordinaryDistrict [[function_constant(5)]];
inline bool isOrdinaryDistrict() { return is_function_constant_defined(ordinaryDistrict) ? ordinaryDistrict : false; }

inline float3 districtLeafPosition(float3 p,float mobility,constant Uniforms &u) {
    if(u.living.x>0. || u.living.w>0.) {
        float phase=u.living.y*2.4+dot(p.xz,float2(.49,.3));
        float2 wind=aegis::wind_offset(float2(.07,.028)*(1.+u.weather.y),mobility,phase);
        if(u.shopFloors.w>0. && abs(p.x-1184.)<58. && abs(p.z-288.)<23.)
            p+=aegis::wet_branch(wind,mobility,u.weather.z,.034);
        else p.xz+=wind;
    } else if(u.quality.y>.5) {
        float cycle=u.weather.w*(6.2831853/180.);
        float gust=sin(dot(p.xz,float2(.084,.056))-cycle*11.);
        float phase=cycle*49.+dot(p.xz,float2(.49,.3))+.7*gust;
        // Follow CastClimate's weather bearing. Keep the local gust
        // travelling across crowns and the original displacement budget.
        float bearing=.48+.84*sin(cycle);
        float2 breeze=.04338*float2(cos(bearing),sin(bearing));
        float2 wind=aegis::wind_offset(breeze*(1.+u.weather.y+.37*gust),saturate(mobility),phase);
        p+=aegis::wet_branch(wind,saturate(mobility),u.weather.z,.024);
    }
    return p;
}



float hash2(float2 p) { return fract(sin(dot(p,float2(127.1,311.7)))*4375.5453); }
// Fraction of a pixel's projected span overlapping a strip in metres.
// Unlike a widened smoothstep, the two edges cancel for subpixel lines.
inline float quayStripCoverage(float distanceToCenter, float halfWidth, float footprint) {
    float span=max(.0001,footprint);
    float nearEdge=distanceToCenter-.5*span;
    float farEdge=distanceToCenter+.5*span;
    return saturate((min(farEdge,halfWidth)-max(nearEdge,-halfWidth))/span);
}
float noise2(float2 p) {
    float2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash2(i),hash2(i+float2(1,0)),f.x),mix(hash2(i+float2(0,1)),hash2(i+1),f.x),f.y);
}
// Sealed Sangam panes. The back wall and lamps move behind the stationary
// mullions with the eye ray. Fade the small fittings as they become subpixel.
inline float3 stationGlazing(float3 reflection, float2 uv, float3 view, float marker,
                             float dusk, float footprint, float bay) {
    bool upper=marker<2.5, door=marker>3.5;
    float height=upper ? 1.98 : (door ? 2.48 : 1.36);
    float width=upper ? 2.63 : 1.675;
    float2 ray=view.xy/max(.12,view.z);
    float2 back=uv-ray*(upper ? 1.10 : .65);
    float detail=1.-smoothstep(.04,.30,footprint);
    float side=smoothstep(width-.24,width+.07,abs(back.x));
    float head=smoothstep(height-.36,height,back.y);
    float lower=1.-smoothstep(.04,.48,back.y);
    float noise=fract((bay+7.)*.381966);
    float lit=smoothstep(.34+.19*noise,.78+.18*noise,dusk);
    float3 plaster=mix(float3(.085,.097,.091),float3(.58,.335,.138),lit);
    float3 room=plaster*(.52+.30*head-.29*side-.35*lower)*(.77+.32*noise);
    float lamp=quayStripCoverage(back.y-.84*height,.047,max(.01,footprint));
    lamp*=1.-smoothstep(.33,.48,abs(back.x)/width);
    float post=quayStripCoverage(abs(back.x)-.62*width,.064,max(.01,footprint));
    room*=1.-.69*post*detail;
    room+=float3(1.1,.79,.41)*lamp*detail*(.05+.91*lit);
    if(!upper) {
        float bar=quayStripCoverage(uv.x,.024,max(.01,footprint));
        float rail=quayStripCoverage(uv.y-.74*height,.032,max(.01,footprint));
        room*=1.-.75*max(bar,rail)*detail;
    }
    float fresnel=.28+.72*powr(1.-saturate(view.z),4.);
    return mix(max(room,0.),reflection,fresnel);
}

// Shared by the near mesh and the horizon. Plot lines and drainage follow
// world metres, so a sector swap cannot move a furrow or a concrete joint.
inline void districtSoil(thread float3 &base, thread float &rough, float2 p,
                         float up, float footprint, float rain) {
    float2 station=abs(p-float2(720.,-1251.))-float2(35.,10.);
    float2 freight=abs(p-float2(1881.,376.))-float2(64.,12.);
    float edge=min(max(station.x,station.y),max(freight.x,freight.y));
    // Match the eight staggered plots in RegionalSites. Join the paved
    // approaches at the foot of the blocks, leaving green strips between.
    float courtyard=1.e4;
    if(p.x>981. && p.x<1445. && p.y>181. && p.y<297.) {
        float lot=clamp(round((p.x-1010.)/58.),0.,7.);
        float2 local=p-float2(1010.+58.*lot,210.+23.*fmod(lot,3.));
        float walk=max(abs(local.x)-2.6,max(13.-local.y,p.y-285.));
        float path=max(abs(p.y-284.)-3.2,abs(p.x-1213.)-211.);
        courtyard=min(max(abs(local.x)-16.5,abs(local.y)-18.),min(walk,path));
        edge=min(edge,courtyard);
    }
    float aa=max(.01,footprint);
    if(edge<2.+aa) {
        float grit=noise2(p*.54);
        float apron=1.-smoothstep(-.8-aa,.8+aa,edge+.59*(grit-.5));
        float2 bay=courtyard<2.+aa ? float2(1.4,.92) : float2(3.75,5.);
        float2 joints=(.5-abs(fract(p/bay)-.5))*bay;
        float groove=quayStripCoverage(min(joints.x,joints.y),.016,aa);
        float damp=rain*(.58+.42*noise2(p*.19));
        float3 slab=float3(.237,.218,.186)*(.78+.29*grit+.14*hash2(floor(p/bay)))
                   *(1.-groove*.49)*(1.-damp*.38);
        if(courtyard<2.+aa) {
            slab*=float3(1.16,1.08,.98);
            slab*=.76+.24*smoothstep(.12,.54,min(joints.x,joints.y)+aa);
        }
        base=mix(base,slab,apron);
        rough=mix(rough,mix(.85,.27,damp),apron);
        if(apron>.99) return;
    }
    if(p.y > -700. || p.y < -2020. || p.x < -1420. || p.x > 1320. || up<.89 || aa>=24.) return;
    float farm=smoothstep(-2020.,-1890.,p.y)*(1.-smoothstep(-820.,-700.,p.y))
        *smoothstep(-1420.,-1130.,p.x)*(1.-smoothstep(1160.,1320.,p.x))
        *smoothstep(.89,.985,up)*(1.-smoothstep(6.,24.,aa))*smoothstep(0.,18.,edge);
    // Follow the valley and divide successive terraces at different points.
    float2 field=p+float2(19.*sin(p.y*.024),11.*sin(p.x*.018)+4.*sin(p.x*.035));
    float band=floor(field.y/33.);
    float2 parcel=float2(34.+48.*hash2(float2(2.,band)),33.);
    field.x+=64.*hash2(float2(band,1.));
    float2 cell=floor(field/parcel);
    float2 side=(.5-abs(fract(field/parcel)-.5))*parcel;
    float bund=quayStripCoverage(min(side.x,side.y),.54,aa);
    float crop=hash2(cell);
    float rows=sin((crop<.49 ? field.x : field.y)*6.2)*(1.-smoothstep(.12,.57,aa));
    float3 leaf=mix(float3(.079,.154,.029),float3(.392,.333,.094),crop);
    float patch=noise2(p*.061+crop)*.32+noise2(p*.24)*.12*(1.-smoothstep(.5,3.,aa));
    float3 earth=mix(leaf*(.79+patch+rows*.14),float3(.19,.123,.052),bund);
    base=mix(base,earth*(1.-.26*rain),farm*.66);
    rough=mix(rough,.82-rain*(.19+bund*.23),farm);
}
// Find the nearest point on the actual stern track. Width grows with age.
// Speed is sampled at emission, so a stationary launch cannot leave a trail.
inline float3 sternWash(float2 p,float4x4 nearTrack,float4x4 farTrack) {
    float4 a=nearTrack[0];
    float3 best=float3(1.e5,0.,0.);
    for(int j=1;j<8;j++) {
        float4 b=j<4 ? nearTrack[j] : farTrack[j-4];
        float2 axis=b.xy-a.xy;
        float h=saturate(dot(p-a.xy,axis)/max(1.e-7,dot(axis,axis)));
        float4 sample=mix(a,b,h);
        float d=distance(p,sample.xy);
        if(d<best.x) best=float3(d,sample.zw);
        a=b;
    }
    return best;
}
float cloud(float2 p) { return noise2(p)*.54+noise2(p*2.1+19.)*.27+noise2(p*4.3+3.)*.13+noise2(p*8.6)*.06; }
float3 atmosphere(float3 dir) {
    float h=max(dir.y,0.);
    float2 uv=dir.xz/(.16+h)*.72;
    float c=smoothstep(.32,.76,cloud(uv+float2(2,6)));
    float3 horizon=float3(.55,.62,.65), upper=mix(float3(.34,.50,.63),float3(.68,.70,.69),c);
    return mix(horizon,upper, smoothstep(-.03,.46,h))*(.85+.28*smoothstep(.45,.84,cloud(uv*1.63-9.)));
}
// All keys here are signed 16-bit local positions. A zero slope at a reversal
// keeps a planted sole or a relaxed fingertip inside its two authored poses.
float3 gaitTangent(float3 before, float3 after) {
    bool3 monotone = before * after > 0.;
    float3 divisor = select(float3(1.), before + after, monotone);
    return select(float3(0.), 2. * before * after / divisor, monotone);
}
float3x2 poseSample(device const PackedPose *poses,uint id,int count,int clip,float cycle,
                    bool curvedGait = false) {
    float phase=fract(cycle)*12.;int k=int(phase);
    PackedPose a=poses[(clip*12+k)*count+id],b=poses[(clip*12+(k+1)%12)*count+id];
    float f=fract(phase);
    float3 start=float3(a.pos), end=float3(b.pos);
    float3 p=mix(start,end,f);
    if(curvedGait) {
        float3 previous = float3(poses[(clip*12+(k+11)%12)*count+id].pos);
        float3 next = float3(poses[(clip*12+(k+2)%12)*count+id].pos);
        float3 step = end - start;
        float3 enter = gaitTangent(start - previous, step);
        float3 leave = gaitTangent(step, next - end);
        float3 arc = start + f * (enter + f * ((3.*step - 2.*enter - leave) + f*(enter + leave - 2.*step)));
        p=clamp(arc,min(start,end),max(start,end));
    }
    p*=.001;
    float3 n=mix(float3(a.norm),float3(b.norm),f)/32767.;
    return float3x2(float2(p.x,n.x),float2(p.y,n.y),float2(p.z,n.z));
}
float2 regionalRunSprintBlend(Uniforms u) {
    bool photoCast = u.photoCastPosture.z > 0.5;
    bool neighbor = !photoCast && u.neighborPosture.z > 0.5;
    if (u.interaction.w <= 1.5 || !(photoCast || neighbor)) return float2(0.);
    float speed = photoCast ? u.photoCastPosture.y : u.neighborPosture.y;
    return float2(smoothstep(1.15, 2.2, speed), smoothstep(2.2, 4.2, speed));
}
float2 yawPlane(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c*p.x + s*p.y, c*p.y - s*p.x);
}

// Angles are yaw, pitch and roll in the baked character's model space.
void rotateJoint(thread float3 &p, thread float3 &n, float3 pivot, float3 angles) {
    float3 d = p - pivot;
    d.yz = yawPlane(d.yz,-angles.y);
    n.yz = yawPlane(n.yz,-angles.y);
    d.xz = yawPlane(d.xz,angles.x);
    n.xz = yawPlane(n.xz,angles.x);
    d.xy = yawPlane(d.xy,angles.z);
    n.xy = yawPlane(n.xy,angles.z);
    p = pivot + d;
}

float3 rotateSkull(float4 q, float3 v) {
    float3 twice = 2.*cross(q.xyz,v);
    return v + q.w*twice + cross(q.xyz,twice);
}

void upperBody(thread float3 &p, thread float3 &n, float2 weights,
               float4 motion, float4 waistAndTurn, float3 neck, float3 head, float4 headAngles,
               float4 skullRotation, float3 skullOrigin, float seatBlend = 0.) {
    // Correct the skull first, then carry it with the parent neck. The braid,
    // eyelids and garment use the original rig's influences at every height.
    if(weights.y==1.) {
        p = skullOrigin + rotateSkull(skullRotation,p-head);
        n = rotateSkull(skullRotation,n);
    } else {
        if(weights.y>0.)
            rotateJoint(p,n,head,weights.y*headAngles.xyz);
        float cervical = weights.x + weights.y;
        if(cervical>0.)
            rotateJoint(p,n,neck,cervical*float3(.55*motion.z,.45*motion.w,headAngles.w));
    }
    // The driver sits against the seat with hands on the wheel. Only the
    // authored neck and skull influences participate in a seated glance.
    if(seatBlend==1.) return;
    // Turn and lean the rib cage through horizontal slices. Hands, trousers
    // and cloth at the same height receive exactly the same planar transform.
    float3 waist = waistAndTurn.xyz;
    float span = max(.12,neck.y-waist.y);
    float t = saturate((p.y-waist.y)/span);
    if(t>0.) {
        float w = t*t*(3.-2.*t), dw = 6.*t*(1.-t)/span;
        float twist = (1.-seatBlend)*waistAndTurn.w;
        float2 lean = (1.-seatBlend)*span*(motion.xy + float2(0.,.12*motion.w));
        float2 arm = yawPlane(p.xz-waist.xz, w*twist);
        p.xz = waist.xz + arm + w*lean;
        n.xz = yawPlane(n.xz,w*twist);
        n.y -= dot(n.xz,dw*(twist*float2(arm.y,-arm.x)+lean));
    }
}

// Bind coordinates alone overlap the thigh. Require the elevated forearm
// in the sampled pose before driving either the grip or the skin response.
float teaHandWeight(float3 bind, float3 posed) {
    if(bind.x>=-.10 || bind.y<.68) return 0;
    return (1.-smoothstep(.82,.97,bind.y))*smoothstep(1.02,1.16,posed.y);
}

inline void poseRig(thread Vtx &a,thread float3 &p,thread float3 &n,thread float3 &hairAcross,
                    uint id,constant Uniforms &u,device const SkeletalInfluence *skin,constant float4x4 *palette) {
    SkeletalInfluence influence=skin[id];
    float4x4 matrix=palette[influence.joints.x]*influence.weights.x
        +palette[influence.joints.y]*influence.weights.y
        +palette[influence.joints.z]*influence.weights.z
        +palette[influence.joints.w]*influence.weights.w;
    if(u.surface.z==38. && u.refinement.y==13. && u.teaStudy.x<=.5) {
        // Rotate the across-lock direction with the head. Use the flat
        // patch-light channel only outside the tea-room lighting pass.
        float3 across=float3(1.,0.,mix(.32,2.2*p.x,smoothstep(1.48,1.62,p.y)));
        hairAcross=(u.model*(matrix*float4(across,0.))).xyz;
    }
    // Household residents share fitted rigs. Shape only the lateral cheek
    // below the lids, outside the lips and forward of the ear in bind space.
    // Leave the original pigment coordinates and the optical rig unchanged.
    if(u.skeletal.x>1.5 && u.surface.z==40. && u.refinement.y==13. &&
       u.refinement.z==1. && any(u.faceOverlay.zw!=float2(0.))) {
        bool high=u.refinement.w==2.;
        float side=p.x<0. ? -1. : 1.;
        float3 center=float3(side*.048,high ? 1.599 : 1.488,high ? .148 : .139);
        float3 scale=1./float3(.016,.043,.040);
        float3 q=(p-center)*scale;
        float mask=max(0.,1.-dot(q,q));
        float3 shift=float3(side*u.faceOverlay.z,0.,u.faceOverlay.w);
        float3 gradient=-4.*mask*q*scale;
        p+=shift*mask*mask;
        // Inverse transpose of I + shift * gradient^T.
        n-=gradient*(dot(shift,n)/(1.+dot(gradient,shift)));
    }
    // The two greeting heads store their measured response in bind
    // space. The face material still receives the undeformed landmarks.
    if(u.refinement.y==13. && u.surface.z==40. && u.refinement.z==1. && a.tint.w<0. && u.skeletal.w>0.) {
        p+=a.tint.xyz*saturate(u.skeletal.w);
    }
    if(u.surface.z==83. && u.refinement.y==12.) {
        // Vertex colour stores a prefit blink displacement. Only the
        // iris chart follows the independent optical axes. Position
        // and depth stay fixed for a glance.
        if(a.tint.w<.5) {
            float4x4 iris=palette[p.x<0. ? 52 : 53];
            float3 dir=normalize((matrix*float4(a.uv.xyz,0.)).xyz);
            // The same measured optical axis steers the distant pigment
            // and this close chart, even when the resting eye tilts up.
            float3 optic=normalize((iris*float4(a.tint.xyz,0.)).xyz);
            float3 up=normalize(cross(optic,iris[0].xyz));
            // Preserve the stationary globe direction before the moving
            // iris chart replaces it. Negative points toward the nose.
            a.uv.z=a.uv.x*sign(a.p.x);
            a.uv.xy=float2(dot(dir,cross(up,optic)),dot(dir,up))*2.21;
        } else {
            float blink=u.skeletal.w;
            p+=a.tint.xyz*blink;
            if(a.tint.w==1.) p.z+=a.uv.z*4.*blink*(1.-blink);
        }
    }
    if(u.skeletal.x>1.5 && u.surface.z==45. && u.refinement.z==3. && u.castClimate.w>0.) {
        // Move the shirt before skinning so all depth and colour passes
        // agree. Pin the tucked waist, collar and sleeves. The outward
        // offset never pulls the cloth back through the torso.
        float waist=smoothstep(1.00,1.10,p.y)*(1.-smoothstep(1.24,1.34,p.y));
        float panel=(1.-smoothstep(.14,.205,abs(p.x)))*(1.-smoothstep(.0,.01,a.uv.w));
        // Project apparent airflow onto the posed panel. The windward side
        // presses flat while the lee side lifts. Smoothly release on reversal.
        float3 panelNormal=(u.model*(matrix*float4(n,0.))).xyz;
        float2 air=u.castClimate.xy;
        float pressure=dot(air,panelNormal.xz)*rsqrt(max(.0001,dot(panelNormal,panelNormal)));
        float lift=.22+.78*smoothstep(-.18,.24,pressure);
        float across=dot(air,u.model[0].xz);
        float frequency=16.-12.*across;
        // Integer cycles meet at the 180 second weather clock wrap.
        float clothPhase=u.weather.w*(2.*M_PI_F/180.);
        float wave=48.*p.y+frequency*p.x-143.*clothPhase;
        float travel=.008*waist*panel*lift*saturate(u.castClimate.w);
        // A diagonal secondary fold trails the panel. Keep both waves
        // within the original outward displacement and pinning envelope.
        float ripple=31.*p.y-24.*p.x-89.*clothPhase;
        p+=n*(travel*(.72+.20*sin(wave)+.08*sin(ripple)));
        float3 slope=travel*(float3(frequency,48.,0.)*(.20*cos(wave))
                            +float3(-24.,31.,0.)*(.08*cos(ripple)));
        n-=slope-n*dot(n,slope);
    }
    p=(matrix*float4(p,1.)).xyz;
    float3 skinnedNormal=(matrix*float4(n,0.)).xyz;
    if(a.tint.w==-2. && (u.surface.z==40. || u.surface.z==45.)) {
        // One polar iteration on just the radial component of the elbow.
        // A rigid transform contributes zero. Leave axial travel and the
        // animated centre alone, and cap recovery on deep flexion.
        float3x3 m=float3x3(matrix[0].xyz,matrix[1].xyz,matrix[2].xyz);
        float3 radial=m*a.tint.xyz;
        float3 delta=.5*(radial-m*(transpose(m)*radial));
        p+=delta*min(1.,.007*rsqrt(max(1.e-12,dot(delta,delta))));
        float fade=smoothstep(0.,.030,length(a.tint.xyz));
        skinnedNormal+=.5*fade*(skinnedNormal-m*(transpose(m)*skinnedNormal));
        a.tint=float4(1.);
    }
    // Linear blends can cancel an interpolated direction at a joint.
    // Retain a finite geometric normal rather than shading NaNs.
    if(dot(skinnedNormal,skinnedNormal)>1.e-10) n=normalize(skinnedNormal);
}

inline VertexOut finishVertex(Vtx a,float3 p,float3 n,float3 hairAcross,int finish,float teaHand,constant Uniforms &u);

VertexOut originalVertex(uint id,device const Vtx *v,constant Uniforms &u,device const PackedPose *poses,
                 constant FootFit &fit,device const uchar *legWeights,constant PlayerJointUniform &joints,
                 device const float4 *greeting,device const float4 *phoneSkin,
                 device const SkeletalInfluence *skin,constant float4x4 *palette,
                 device const PackedPose *homeA,device const PackedPose *homeB,
                 device const PackedPose *faceA,device const PackedPose *faceB,device const PackedPose *faceRest) {
    Vtx a=v[id];float3 p=a.p.xyz,n=a.n.xyz;
    float3x2 held=float3x2(0.);
    float3 hairAcross=0.;
    if(u.skeletal.y>0.5) {
        p=mix(float3(homeA[id].pos),float3(homeB[id].pos),u.skeletal.z)*.001;
        float3 normal=mix(float3(homeA[id].norm),float3(homeB[id].norm),u.skeletal.z)/32767.;
        n=dot(normal,normal)>1e-8 ? normalize(normal) : float3(0.,1.,0.);
        if(u.faceOverlay.x>1.5) {
            // The same pose buffers are reused for the previous gait clip.
            // All body and garment vertices receive the same phase-matched blend.
            float3 previous=mix(float3(faceA[id].pos),float3(faceB[id].pos),u.faceOverlay.y)*.001;
            float3 oldNormal=mix(float3(faceA[id].norm),float3(faceB[id].norm),u.faceOverlay.y)/32767.;
            p=mix(p,previous,u.faceOverlay.z);
            float3 blended=mix(n,oldNormal,u.faceOverlay.z);
            if(dot(blended,blended)>1e-8) n=normalize(blended);
        } else if(u.faceOverlay.x>0. && a.uv.z>0.) {
            float weight=u.faceOverlay.z*a.uv.z;
            float3 facePosition=mix(float3(faceA[id].pos),float3(faceB[id].pos),u.faceOverlay.y);
            float3 faceNormal=mix(float3(faceA[id].norm),float3(faceB[id].norm),u.faceOverlay.y);
            float3 offset=(facePosition-float3(faceRest[id].pos))*.001;
            float amount=length(offset);
            if(amount>.012) offset*=.012/amount;
            float3 normalOffset=(faceNormal-float3(faceRest[id].norm))/32767.;
            float normalAmount=length(normalOffset);
            if(normalAmount>.25) normalOffset*=.25/normalAmount;
            p+=offset*weight;
            n=normalize(n+normalOffset*weight);
        }
        // Two-mass garment rig: waist and hem lag independently under gravity.
        // Vertex-height interpolation and compression form folds near the ankles.
        float4 cloth=u.garmentDynamics;
        if(cloth.z>=4. && cloth.w>0.) {
            // Older packs use their existing lowered body pose. Preserve
            // both leg openings and keep the cloth visible above the shins.
            float gather=smoothstep(0.,1.,cloth.w);
            float3 kneeBand=float3(p.x*1.10,.38+(p.y-.76)*.32,p.z*.62+.12);
            p=mix(p,kneeBand,gather);
        } else if(cloth.w>0.0 || cloth.x>0.001 || cloth.y>0.001) {
            float3 original=p;
            bool wardrobe=cloth.z>=2.;
            bool upper=fmod(cloth.z,2.)>0.5;
            float bottom=upper ? 0.92 : 0.48;
            float top=upper ? 1.50 : 1.03;
            float t=clamp((p.y-bottom)/(top-bottom),0.,1.);
            float drop=mix(cloth.y,cloth.x,t);
            float bunch=smoothstep(0.35,0.72,drop)*(1.-t);
            // Tops lift upward; bottoms slide down toward the ankles.
            p.y=max(0.06,p.y+(upper ? drop : -drop) + bunch*0.035*sin(p.x*55.+p.z*37.));
            // Guide the final part of the removal toward the nearby garment stack.
            if(!wardrobe) p.x+=0.40*smoothstep(0.65,1.,cloth.w);
            // Ease fabric outward while it passes the hips and thighs.
            float clearance=0.15*sin(clamp(cloth.w,0.,1.)*3.14159265);
            p.xz*=1.+clearance+bunch*0.08;
            // During the lift, guide fabric toward the sampled palm midpoint.
            // The authored pack supplies positions rather than a grip orientation.
            if(u.garmentGrip.w>0.5 && upper) {
                // Tops gather toward the hands; compress the free fabric
                // vertically rather than carrying a rigid torso-shaped shell.
                // Bottoms stay on their downward leg path instead of being
                // pulled back up toward waist-height palms.
                float3 center=float3(0.,1.25,0.02);
                float influence=smoothstep(0.15,0.65,cloth.w);
                float3 local=original-center;
                local.y*=1.-0.35*influence;
                local.x*=1.-0.12*influence;
                float3 held=u.garmentGrip.xyz+local;
                p=mix(p,held,influence*0.72);
            } else if(u.garmentGrip.w>0.5 && wardrobe && !upper) {
                // During the guided portion of a wardrobe change, keep the
                // waistband near both sampled palms. The pose exporter uses
                // the same bounded hip drop, so the estimate follows the bend.
                float bend=smoothstep(.10,.45,cloth.w)*(1.-smoothstep(.86,1.,cloth.w));
                float3 center=float3(0.,.88-.30*bend,.02);
                float3 held=original+(u.garmentGrip.xyz-center);
                float guide=smoothstep(.10,.32,cloth.w)*(1.-smoothstep(.78,.96,cloth.w));
                p=mix(p,held,guide*.82);
            }
        }
    } else if(u.skeletal.x>0.5) {
        poseRig(a,p,n,hairAcross,id,u,skin,palette);
    } else if(u.interaction.w>0) {
        int count=int(u.phase.z);
        float3x2 pose=poseSample(poses,id,count,0,u.phase.x);
        float3x2 stride=poseSample(poses,id,count,1,u.phase.y,fract(u.interaction.w)>.1);
        float2 regionalBlend = regionalRunSprintBlend(u);
        if(regionalBlend.x>0.) {
            float3x2 faster=poseSample(poses,id,count,4,u.phase.y,fract(u.interaction.w)>.1);
            faster+=(poseSample(poses,id,count,5,u.phase.y,fract(u.interaction.w)>.1)-faster)*regionalBlend.y;
            stride+=(faster-stride)*regionalBlend.x;
        }
        pose+=(stride-pose)*u.motion.y;
        if(u.photoCastPosture.x>0.)
            pose+=(poseSample(poses,id,count,2,u.phase.y)-pose)*clamp(u.photoCastPosture.x,0.,1.);
        if(u.photoCastPosture.w>0.)
            pose+=(poseSample(poses,id,count,3,0)-pose)*clamp(u.photoCastPosture.w,0.,1.);
        if(u.interaction.w<1.5) {
            pose+=(poseSample(poses,id,count,2,0)-pose)*u.motion.w;
            pose+=(poseSample(poses,id,count,3,u.phase.x)-pose)*u.motion.z;
        }
        p=float3(pose[0].x,pose[1].x,pose[2].x);n=float3(pose[0].y,pose[1].y,pose[2].y);
    } else if(u.phase.z>0) {
        int count=int(u.phase.z);
        float3x2 result=poseSample(poses,id,count,0,u.phase.x);
        if(u.motion.y>0. && u.motion.x<1.) {
            // Walk, run and sprint share a phase while their poses blend.
            int from=u.motion.z<=1. ? 1 : 10, to=u.motion.z<=1. ? 10 : 2;
            float blend=u.motion.z<=1. ? u.motion.z : u.motion.z-1.;
            float3x2 stride=poseSample(poses,id,count,blend==1. ? to : from,u.phase.y,true);
            if(blend>0. && blend<1.) stride+=(poseSample(poses,id,count,to,u.phase.y,true)-stride)*blend;
            result+=(stride-result)*u.motion.y;
        }
        if(u.motion.x>0.) {
            float3x2 low=poseSample(poses,id,count,3,u.phase.x);
            if(u.motion.y>0.) low+=(poseSample(poses,id,count,4,u.phase.y,true)-low)*u.motion.y;
            result+=(low-result)*u.motion.x;
        }
        if(u.posture.z>0) result+=(poseSample(poses,id,count,9,0)-result)*u.posture.z;
        if(u.posture.x>0) result+=(poseSample(poses,id,count,7,u.phase.x)-result)*u.posture.x;
        if(u.posture.y>0) {
            float t=u.posture.y;
            float weight=smoothstep(0.,.14,t)*(1.-smoothstep(.85,1.,t));
            result+=(poseSample(poses,id,count,8,t*(11./12.))-result)*weight;
        } else if(u.posture.y<0) {
            result+=(poseSample(poses,id,count,11,0)-result)*(-u.posture.y);
        }
        if(u.interaction.x>0) {
            held=poseSample(poses,id,count,6,u.phase.x);
            result+=(held-result)*u.interaction.x;
        }
        if(u.motion.w>0) result+=(poseSample(poses,id,count,5,joints.steeringCycle)-result)*u.motion.w;
        p=float3(result[0].x,result[1].x,result[2].x);n=float3(result[0].y,result[1].y,result[2].y);
    }
    if(u.skeletal.x<.5 && u.castClimate.w>0. && u.motion.w<.001) {
        // Original rig weights move the shoulder and forearm independently.
        // The pose overlay touches only the right arm and blends out before
        // the steering pose becomes active.
        device const uchar *weights=(device const uchar *)(greeting+2);
        float shoulder=float(weights[id*2])/255.;
        float elbow=float(weights[id*2+1])/255.;
        float weight=clamp(u.castClimate.w,0.,1.);
        if(shoulder>0.) {
            float3 originalP=p, originalN=n;
            float3 upperP=p, upperN=n;
            float3 angles=float3(0.,-.16,.50)*weight;
            rotateJoint(upperP,upperN,greeting[0].xyz,angles);
            p+=shoulder*(upperP-originalP);
            n+=shoulder*(upperN-originalN);
            if(elbow>0.) {
                float3 elbowPivot=greeting[1].xyz;
                float3 unused=float3(0.,1.,0.);
                rotateJoint(elbowPivot,unused,greeting[0].xyz,angles);
                float3 bentP=upperP, bentN=upperN;
                float wave=.06*sin(u.weather.w*8.0);
                rotateJoint(bentP,bentN,elbowPivot,float3(0.,(-.78+wave)*weight,0.));
                p+=elbow*(bentP-upperP);
                n+=elbow*(bentN-upperN);
            }
        }
    }
    if(u.skeletal.x<.5 && u.phonePose.x>0. && u.motion.w<.001) {
        // The handset uses the same two-joint transform as the arm. Finger
        // curl is a soft hand-only deformation around the sampled idle wrist.
        device const uchar *weights=(device const uchar *)(phoneSkin+3);
        float shoulder=float(weights[id*3])/255.;
        float elbow=float(weights[id*3+1])/255.;
        float hand=float(weights[id*3+2])/255.;
        float weight=clamp(u.phonePose.x,0.,1.);
        // The grasp closes first. The handset emerges from the closed hand
        // and contracts into it during stow, avoiding fingers through glass.
        float grip=smoothstep(0.,.20,weight);
        if(u.phonePose.y>.5) {
            float3 center=phoneSkin[2].xyz+float3(.0253477,-.1142368,.0999055);
            p=center+(p-center)*smoothstep(.20,.30,weight);
        }
        if(hand>0. && u.phonePose.y<.5) {
            float3 axis=normalize(float3(-.32,-.947,0.));
            float3 base=phoneSkin[2].xyz+axis*.100;
            float depth=dot(p-base,axis);
            if(depth>0.) {
                float3 hinge=float3(0.,0.,1.);
                float angle=0.75*grip*hand*saturate(depth/.055);
                float c=cos(angle), sn=sin(angle);
                float3 d=p-base;
                p=base+d*c+cross(hinge,d)*sn+hinge*dot(hinge,d)*(1.-c);
                n=n*c+cross(hinge,n)*sn+hinge*dot(hinge,n)*(1.-c);
            }
            // Fit the palm to the rear plane in its lengthwise/across basis.
            float3 center=phoneSkin[2].xyz+float3(.0253477,-.1142368,.0999055);
            float3 across=axis;
            float3 lengthwise=float3(0.,0.,-1.);
            float3 facing=normalize(cross(across,lengthwise));
            float3 d=p-center;
            float edgeX=1.-smoothstep(.028,.040,abs(dot(d,across)));
            float edgeY=1.-smoothstep(.065,.080,abs(dot(d,lengthwise)));
            float distance=dot(d,facing);
            float nearBack=smoothstep(-.065,-.035,distance);
            float lift=min(.035,max(0.,-.007-distance))*edgeX*edgeY*nearBack*grip*hand;
            p+=facing*lift;
        }
        if(shoulder>0.) {
            float3 originalP=p,originalN=n,upperP=p,upperN=n;
            float3 shoulderAngles=float3(0.,-.50,.12)*weight;
            rotateJoint(upperP,upperN,phoneSkin[0].xyz,shoulderAngles);
            p+=shoulder*(upperP-originalP);
            n+=shoulder*(upperN-originalN);
            if(elbow>0.) {
                float3 pivot=phoneSkin[1].xyz,unused=float3(0.,1.,0.);
                rotateJoint(pivot,unused,phoneSkin[0].xyz,shoulderAngles);
                float3 bentP=upperP,bentN=upperN;
                rotateJoint(bentP,bentN,pivot,float3(0.,-1.0*weight,0.));
                p+=elbow*(bentP-upperP);
                n+=elbow*(bentN-upperN);
                float wrist=u.phonePose.y>.5 ? 1. : hand;
                if(wrist>0.) {
                    float3 wristPivot=phoneSkin[2].xyz;
                    float3 scratch=float3(0.,1.,0.);
                    rotateJoint(wristPivot,scratch,phoneSkin[0].xyz,shoulderAngles);
                    rotateJoint(wristPivot,scratch,pivot,float3(0.,-1.0*weight,0.));
                    float3 turnedP=bentP,turnedN=bentN;
                    rotateJoint(turnedP,turnedN,wristPivot,float3(1.40,-.70,.40)*weight);
                    p+=wrist*(turnedP-bentP);
                    n+=wrist*(turnedN-bentN);
                }
            }
        }
        if(hand>0. && u.phonePose.y<.5 && weight>.20) {
            float3 side=normalize(float3(-.32,-.947,0.));
            float3 axis=float3(0.,0.,-1.);
            float3 face=normalize(cross(side,axis));
            float3 center=phoneSkin[2].xyz+float3(.0253477,-.1142368,.0999055);
            float3 a=center, b=center+side, c=center+axis, d=center+face;
            float3 dummy=float3(0.,1.,0.);
            float3 shoulderAngles=float3(0.,-.50,.12)*weight;
            rotateJoint(a,dummy,phoneSkin[0].xyz,shoulderAngles);
            rotateJoint(b,dummy,phoneSkin[0].xyz,shoulderAngles);
            rotateJoint(c,dummy,phoneSkin[0].xyz,shoulderAngles);
            rotateJoint(d,dummy,phoneSkin[0].xyz,shoulderAngles);
            float3 pivot=phoneSkin[1].xyz;
            rotateJoint(pivot,dummy,phoneSkin[0].xyz,shoulderAngles);
            float3 elbowAngles=float3(0.,-1.0*weight,0.);
            rotateJoint(a,dummy,pivot,elbowAngles);
            rotateJoint(b,dummy,pivot,elbowAngles);
            rotateJoint(c,dummy,pivot,elbowAngles);
            rotateJoint(d,dummy,pivot,elbowAngles);
            float3 wrist=phoneSkin[2].xyz;
            rotateJoint(wrist,dummy,phoneSkin[0].xyz,shoulderAngles);
            rotateJoint(wrist,dummy,pivot,elbowAngles);
            float3 wristAngles=float3(1.40,-.70,.40)*weight;
            rotateJoint(a,dummy,wrist,wristAngles);
            rotateJoint(b,dummy,wrist,wristAngles);
            rotateJoint(c,dummy,wrist,wristAngles);
            rotateJoint(d,dummy,wrist,wristAngles);
            side=normalize(b-a); axis=normalize(c-a); face=normalize(d-a);
            float3 rel=p-a;
            float factor=smoothstep(.20,.30,weight);
            float x=abs(dot(rel,side));
            float y=abs(dot(rel,axis));
            float mask=(1.-smoothstep(.0365*factor+.045,.0365*factor+.065,x))
                *(1.-smoothstep(.073*factor+.045,.073*factor+.065,y));
            float back=-.005*factor-.006;
            // Keep the fitted hand behind the handset as it rotates.
            float penetration=min(.060,max(0.,dot(rel,face)-back));
            p-=face*penetration*mask;
        }
    }
    if(u.skeletal.x<.5 && fit.enabled.x>0.) {
        float3 baseP=p, baseN=n;
        for(int i=0;i<6;i++) {
            float w=float(legWeights[id*8+i])/255.;
            if(w>0.) {
                p+=w*((fit.joints[i]*float4(baseP,1)).xyz-baseP);
                n+=w*((fit.joints[i]*float4(baseN,0)).xyz-baseN);
            }
        }
    }
    // Millimetre-scale cheek and lip shaping on the bundled head. Displace
    // before the upper-body turn, identically across split UV edges.
    if(int(u.surface.z)==23 && u.refinement.y==1. && a.p.y>1.43 && a.p.y<1.534 && a.p.z>-.058) {
        // Ease the projecting cheek corners into the narrower lower jaw.
        float side=smoothstep(.040,.063,abs(a.p.x))*smoothstep(-.058,-.013,a.p.z);
        float2 contour=(a.p.y-float2(1.514,1.476))/float2(.014,.017);
        float2 taper=exp(-contour*contour);
        p.x+=sign(a.p.x)*side*dot(taper,float2(-.0036,.0016))
             *smoothstep(1.43,1.45,a.p.y)*(1.-smoothstep(1.525,1.534,a.p.y));
        float2 cheek=(abs(a.p.xy)-float2(.044,1.508))/float2(.024,.017);
        float2 lip=(a.p.xy-float2(0,1.477))/float2(.019,.006);
        float relief=.0018*exp(-dot(cheek,cheek))+.0012*exp(-dot(lip,lip));
        p.z+=relief*smoothstep(-.01,.016,a.p.z)*(1.-smoothstep(1.524,1.534,a.p.y));
    }
    if(u.skeletal.x<1.5 && (u.phase.z>0. && u.interaction.w==0. || u.phonePose.y>.5) && joints.neckPivot.w>0.) {
        float2 weights = float2(0.);
        if(u.phonePose.y<.5) weights = float2(legWeights[id*8+6],legWeights[id*8+7])/255.;
        upperBody(p,n,weights,joints.bodyMotion,joints.waistAndTurn,joints.neckPivot.xyz,joints.headPivot.xyz,joints.headAngles,
                  joints.skullRotation,joints.skullOrigin.xyz,
                  u.skeletal.x>.5 && u.phonePose.x>0. ? 1. : u.motion.w);
    }
    if(u.interaction.w>1.5 && u.neighborPosture.x>0.001) {
        // Keep the pelvis at the cushion and bring both feet forward to the floor.
        float sit=clamp(u.neighborPosture.x,0.,1.);
        float arm=smoothstep(.15,.21,abs(a.p.x))*smoothstep(.62,.80,a.p.y);
        float torso=max(smoothstep(.86,.98,a.p.y),arm);
        float lowerY=a.p.y<.50 ? p.y : .50+(p.y-.50)*.16;
        float lowered=mix(lowerY,p.y-.35,torso);
        p.y=mix(p.y,lowered,sit);
        float forward=1.-smoothstep(.50,.93,a.p.y);
        p.z+=.34*sit*(1.-torso)*forward;
    }
    if(u.interaction.w>1.5 && u.neighborMotion.x>0.001) {
        // Actor-specific V14 arm skin weights preserve topology during handoff.
        device const uchar *weights=(device const uchar *)(greeting+2);
        float shoulder=float(weights[id*2])/255.;
        float elbow=float(weights[id*2+1])/255.;
        float weight=clamp(u.neighborMotion.x,0.,1.);
        // The original hand has one wrist bone. Curl the distal weighted
        // vertices gently before applying the arm transforms.
        float fingertip=elbow*smoothstep(.005,.070,u.neighborMotion.w-a.p.y)*weight;
        p.y+=.022*fingertip; p.z+=.036*fingertip;
        if(shoulder>0.) {
            float3 offset=float3(0.,-.35*u.neighborPosture.x,0.);
            float3 shoulderPivot=greeting[0].xyz+offset;
            float3 upperP=p, upperN=n;
            float3 angles=float3(0.,-.40,.10)*weight;
            rotateJoint(upperP,upperN,shoulderPivot,angles);
            float3 originalP=p, originalN=n;
            p+=shoulder*(upperP-originalP); n+=shoulder*(upperN-originalN);
            if(elbow>0.) {
                float3 elbowPivot=greeting[1].xyz+offset, scratch=float3(0.,1.,0.);
                rotateJoint(elbowPivot,scratch,shoulderPivot,angles);
                float3 bentP=upperP, bentN=upperN;
                rotateJoint(bentP,bentN,elbowPivot,float3(0.,-u.neighborPosture.w*weight,0.));
                p+=elbow*(bentP-upperP); n+=elbow*(bentN-upperN);
            }
        }
    }
    if(u.interaction.w>1.5 && u.neighborMotion.y>0.001) {
        // A brief neck-led glance follows the cup before attention returns.
        float neck=u.neighborMotion.z-.16;
        float influence=smoothstep(neck-.06,neck+.07,a.p.y);
        float3 pivot=float3(0.,neck-.35*u.neighborPosture.x,0.);
        rotateJoint(p,n,pivot,float3(0.,.16*u.neighborMotion.y*influence,0.));
    }
    if(u.interaction.w>1.5 && abs(u.skeletal.w)>.01) {
        // Localized mouth-corner motion for a neighboring walker. The source
        // mesh remains unchanged; walking and face cues share the same pose.
        float2 mouth=float2(a.p.x/.075,(a.p.y-(u.phonePose.z-.075))/.050);
        float mask=(1.-smoothstep(.55,1.25,length(mouth)))*smoothstep(.015,.055,a.p.z);
        float corners=smoothstep(.012,.055,abs(a.p.x));
        p.y+=u.skeletal.w*.035*mask*(corners-.35);
        p.x*=1.+u.skeletal.w*.055*mask;
    }
    // Rotate all head-bound parts about the same neck, including the hair.
    if(u.teaStudy.z!=0. && u.interaction.w==1.) {
        float angle=u.teaStudy.z*smoothstep(1.39,1.58,a.p.y);
        float2x2 turn=float2x2(float2(cos(angle),sin(angle)),float2(-sin(angle),cos(angle)));
        p.xz=turn*p.xz;
        n.xz=turn*n.xz;
    }
    int finish=int(u.surface.z);
    float teaHand=0;
    // Fit the shirt to the animated torso above the shorts. The sampled
    // islands are separated at bind heights 1.122 and 1.134 metres.
    if(u.refinement.y==8. && a.p.y>1.128 && a.p.y<1.255) {
        float hem=1.-smoothstep(1.134,1.255,a.p.y);
        float reach=smoothstep(.1,1.,u.interaction.x);
        float side=smoothstep(.025,.13,abs(a.p.x));
        float fold=sin(94.*a.p.y+11.*a.p.x+reach)*hem*(1.-hem);
        p.y-=(.110+.008*side+.004*reach)*hem;
        p.xz+=(a.p.xz-float2(0,.019))*(float2(.61,.48)*hem+.085*fold);
    }
    // Keep the upper shorts inside the drape, with a small overlap
    // on the two independently sampled garment islands.
    if(u.refinement.y==8. && u.refinement.w==1. && a.p.y>1.128) {
        float loose=(1.-smoothstep(1.14,1.43,a.p.y))*smoothstep(.028,.10,abs(a.p.x));
        float wet=saturate(u.castClimate.z);
        float phase=a.p.y*82.+a.p.x*29.+1.5*u.interaction.x;
        float fold=.0035*sin(phase)*(.65+.35*u.interaction.x);
        float ripple=.004*dot(u.castClimate.xy,float2(1.,.45))*sin(phase*.22+u.phase.x*18.);
        p+=n*loose*(fold+ripple)*(1.-.52*wet);
        // Differentiate the fold in bind space so highlights follow the cloth.
        float3 grad=float3(29,82,0)*(.0035*cos(phase)*(.65+.35*u.interaction.x));
        n=normalize(n-(grad-n*dot(grad,n))*loose*(1.-.52*wet));
        float overlap=1.-smoothstep(1.14,1.22,a.p.y);
        p.y-=.004*wet*loose+.014*overlap;
    }
    if(u.refinement.y==8. && a.p.y<=1.128) {
        float waist=smoothstep(.991,1.072,a.p.y);
        p.xz-=float2(.067,.06)*(a.p.xz-float2(0,.019))*waist;
        p.y+=.012*waist;
    }
    if((u.refinement.y==7. || u.refinement.y==8.) && u.refinement.z==1.) {
        float chest=smoothstep(1.12,1.36,a.p.y)*(1.-smoothstep(1.38,1.50,a.p.y));
        chest*=1.-smoothstep(.12,.23,abs(a.p.x));
        float breath=sin(4.9*u.phase.x)*chest;
        p.y+=.0017*breath;
        p.z+=.0030*breath*smoothstep(-.03,.11,a.p.z);
    }
    // The eye movement leads the head. Sample the same neck motion on
    // all three attachment landmarks and the original body near the seam.
    if(((u.refinement.y==9. || u.refinement.y==10.) || (u.refinement.y==7. && u.refinement.z==1.)) && a.p.y>1.43) {
        float nod=smoothstep(.21,.93,u.interaction.x)*smoothstep(1.43,1.55,a.p.y)
                  *(1.-smoothstep(.085,.155,abs(a.p.x)));
        float3 neck=float3(0.,1.54,.012);
        float2x2 pitch=aegis::weighted_turn(.128,nod);
        float2x2 turn=aegis::weighted_turn(.078,nod);
        p.yz=neck.yz+pitch*(p.yz-neck.yz);
        p.xz=neck.xz+turn*(p.xz-neck.xz);
        n.yz=pitch*n.yz;
        n.xz=turn*n.xz;
    }
    // Local wardrobe clip 6 has a longer reach and a different wrist plane.
    if(u.refinement.y==7. && finish==46 && u.interaction.x>0. && a.p.x<-.31) {
        float reach=smoothstep(.42,1.,u.interaction.x);
        float grip=smoothstep(.37,.92,u.interaction.x)*smoothstep(.385,.546,-a.p.x);
        if(u.refinement.w==1.) {
            // Start pronation before the final lift, distributing the roll
            // down the forearm so the thumb does not lead the fingertips.
            grip=smoothstep(.22,.87,u.interaction.x)*smoothstep(.375,.536,-a.p.x);
        }
        float lever=.28*u.interaction.x;
        float3 center=float3(19.71-.034*cos(lever)-.14*sin(lever),
                             1.16-.034*sin(lever)+.14*cos(lever),4.25);
        float3 anchor=(transpose(u.model)*float4(center-u.model[3].xyz,0)).xyz;
        // Follow the idle-to-reach interpolation before applying any roll.
        float3 pivot=mix(float3(-.290,.885,.118),float3(-.34,1.387,.449),u.interaction.x);
        if(u.refinement.z==1.) {
            // Sampled elbow centres for the idle and serving clips. Restore
            // the arc lost by blending the two forearm offsets linearly.
            float3 idle=float3(-.230,1.062,0), serving=float3(-.246,1.324,.268);
            float3 correction=aegis::radial_corrective(float3(-.290,.885,.118)-idle,
                float3(-.34,1.387,.449)-serving,u.interaction.x,.028);
            float forearm=smoothstep(.392,.51,-a.p.x);
            p+=forearm*correction;
            pivot+=correction;
            // Restore the sampled hand shape through the middle of the
            // transition, rotating about the moving palm rather than the root.
            float blend=smoothstep(.25,.68,u.interaction.x)*(1.-smoothstep(.76,1.,u.interaction.x));
            float rigid=blend*smoothstep(.37,.47,-a.p.x);
            if(rigid>0. && u.phase.z>0. && u.skeletal.x<.5 && u.skeletal.y<.5) {
                float3 offset=float3(held[0].x,held[1].x,held[2].x)-float3(-.34,1.387,.449);
                float3 direction=float3(held[0].y,held[1].y,held[2].y);
                float2x2 tip=aegis::weighted_turn(.75,1.-u.interaction.x);
                offset.yz=tip*offset.yz;
                direction.yz=tip*direction.yz;
                p=mix(p,pivot+offset,rigid);
                float3 adjusted=mix(n,direction,rigid);
                if(dot(adjusted,adjusted)>1.e-8) n=normalize(adjusted);
            }
        }
        float3 palm=p-pivot;
        // Roll around the sampled forearm centreline, not around the
        // distant grip target. Interpolate angles to retain wrist thickness.
        float2x2 roll=aegis::weighted_turn(M_PI_F*.5,grip);
        float2 axis=float2(.044,-.012)*(1.-smoothstep(-.125,0.,palm.z));
        if(u.refinement.w==1.) {
            float3 elbow=mix(float3(-.230,1.062,0),float3(-.246,1.324,.268),u.interaction.x);
            float3 bone=pivot-elbow;
            float t=saturate(dot(palm,-bone)/max(.0001,dot(bone,bone)));
            float w=4.*u.interaction.x*(1.-u.interaction.x)*(1.-smoothstep(.44,.51,-a.p.x));
            axis=mix(axis,-bone.xy*t,w);
        }
        float2 section=roll*(palm.xy-axis)+axis;
        float3 shift=anchor+float3(0,.036,0)-pivot;
        // Approach above the handle and withdraw along the same arc.
        shift.y+=(u.refinement.w==1. ? .136 : .145)*(1.-smoothstep(.67,1.,u.interaction.x));
        shift.z-=.018*(1.-smoothstep(.67,1.,u.interaction.x));
        p+=shift*reach*smoothstep(.31,.52,-a.p.x);
        if(u.refinement.w==1.) {
            float3 shoulder=float3(-.173,1.405,.018);
            float3 goal=pivot+shift*reach;
            float3 elbow=mix(float3(-.230,1.062,0),float3(-.246,1.324,.268),u.interaction.x);
            float4 joint=aegis::limb_joint(goal-shoulder,float3(-.63,-1.,-.12),float2(.306,.292));
            // Preserve the authored endpoints and fall back at unreachable
            // targets. Move only the elbow band, never the grip itself.
            float band=smoothstep(.31,.37,-a.p.x)*(1.-smoothstep(.37,.545,-a.p.x));
            float3 adjust=shoulder+joint.xyz-elbow;
            float fade=smoothstep(.02,.06,length(goal-shoulder))*(1.-smoothstep(.56,.598,length(goal-shoulder)));
            p+=adjust*min(1.,.018/max(.0001,length(adjust)))*joint.w*band*fade*(4.*reach*(1.-reach));
        }
        if(u.refinement.z==1.) {
            float transition=4.*reach*(1.-reach);
            float wrist=smoothstep(.408,.466,-a.p.x)*(1.-smoothstep(.49,.535,-a.p.x));
            // Counter the pinched middle pose without widening the final grip.
            float2 radial=section-axis;
            section+=radial*min(.28,.009/max(length(radial),.001))*transition*wrist;
        }
        p.xy+=section-palm.xy;
        n.xy=roll*n.xy;
        if(u.refinement.w==1.) {
            // Restore the forearm cross section during the lift. Fade at
            // both clip endpoints and before the finger groups begin.
            float3 jointCentre=mix(float3(-.230,1.062,0),float3(-.246,1.324,.268),u.interaction.x);
            float mask=smoothstep(.31,.37,-a.p.x)*(1.-smoothstep(.409,.489,-a.p.x));
            float lift=sin(M_PI_F*saturate(u.interaction.x));
            p+=aegis::section_offset(n,pivot+shift*reach-jointCentre,.009*mask*lift*lift);
        }
        // Curl only past the palm. Join continuously to an uncompressed
        // cross section at the base of the fingers.
        float curl=smoothstep(.85,1.,u.interaction.x)*smoothstep(.52,.55,-a.p.x);
        float radius=.036, angle=2.42;
        if(u.refinement.w==1.) {
            // Thumb, index, middle, ring and little finger from the
            // original hand groups. Stagger closure around the same bar.
            float4 fingers=float4(a.tint.yzw,a.uv.z);
            float combined=dot(fingers,float4(1));
            float4 weights=fingers/max(1.,combined);
            float close=dot(weights,smoothstep(float4(.82,.835,.85,.865),float4(.98,.99,1.,1.),float4(u.interaction.x)));
            float thumb=a.tint.x*smoothstep(.78,.98,u.interaction.x);
            curl=mix(curl,close,saturate(combined))*(1.-.85*a.tint.x);
            radius+=dot(weights,float4(.001,0.,-.001,-.002));
            angle+=dot(weights,float4(-.10,.06,.10,.14));
            p.x+=thumb*.011;
            p.y-=thumb*.009;
        }
        float radial=section.y*mix(1.,.72,curl);
        float3 bend=aegis::arc_wrap(float2(radial,palm.z),radius,angle*curl);
        p.yz+=float2(bend.x-section.y,bend.y-palm.z);
        n.yz=aegis::weighted_turn(bend.z,1.)*n.yz;
    }
    // Default cast only. Align the palm to the moving lever in actor space.
    // Bind-height weights keep the wrist continuous through interrupted reaches.
    if(u.teaStudy.x>0. && finish==23 && u.interaction.x>0. && u.interaction.w==0.
       && a.p.x<-.10 && a.p.y<.97) {
        teaHand=teaHandWeight(a.p.xyz,p);
        float grip=smoothstep(.58,1.,u.interaction.x)*teaHand;
        float lever=.28*u.interaction.x;
        float3 center=float3(19.71-.034*cos(lever)-.14*sin(lever),
                             1.16-.034*sin(lever)+.14*cos(lever),4.25);
        float3 anchor=(transpose(u.model)*float4(center-u.model[3].xyz,0)).xyz;
        float turn=1.10;
        float2x2 roll=float2x2(float2(cos(turn),-sin(turn)),float2(sin(turn),cos(turn)));
        float2 hand=roll*(p.xy-float2(-.198,1.309));
        float3 bend=aegis::arc_wrap(float2(hand.y*.88,p.z-.337),.035,2.46);
        float3 target=anchor+float3(hand.x,.035+bend.x,bend.y);
        float3 rotated=float3(roll*n.xy,n.z);
        rotated.yz=float2x2(float2(cos(bend.z),sin(bend.z)),
                            float2(-sin(bend.z),cos(bend.z)))*rotated.yz;
        p=mix(p,target,grip);
        float3 result=mix(n,rotated,grip);
        if(dot(result,result)>1e-6) n=normalize(result);
    }
    if(finish==17) {
        float fill=u.interaction.y;
        p.y=1.018+(p.y-1.018)*fill;
        p.xz=float2(19.676,4.25)+(p.xz-float2(19.676,4.25))*(.77+.23*fill);
        if(fill<=0.)p=float3(19.676,1.018,4.25);
    } else if(finish==18) {
        p.y+=u.interaction.y*.076*(1.-clamp((p.y-1.018)/.103,0.,1.));
        if(u.interaction.z==0.)p=float3(19.676,1.121,4.25);
    } else if(finish==19) {
        float angle=.28*u.interaction.x;
        float2 d=p.xy-float2(19.71,1.16);
        p.xy=float2(19.71,1.16)+float2(d.x*cos(angle)-d.y*sin(angle),d.x*sin(angle)+d.y*cos(angle));
    }
    return finishVertex(a,p,n,hairAcross,finish,teaHand,u);
}

inline VertexOut finishVertex(Vtx a,float3 p,float3 n,float3 hairAcross,int finish,float teaHand,constant Uniforms &u) {
    VertexOut o;
    o.backsplash=hairAcross;
    if(finish==91 || finish==95) p=districtLeafPosition(p,finish==95 ? 1.-a.uv.y : a.uv.y,u);
    o.world=(u.model*float4(p,1)).xyz;
    if(u.teaStudy.x>.5 && finish==37) {
        // The lower, raised locks travel with the head. Only the free ends
        // lag behind the actor in world space. Damp hair moves less.
        float loose=1.-smoothstep(1.31,1.52,a.p.y);
        o.world.xz+=u.castClimate.xy*loose*(.016-.010*saturate(u.castClimate.z))
                    *(.81+.19*sin(u.weather.w*2.3+a.p.y*13.));
    }
    if(finish==38 || finish==44) {
        // The groom is bound to the head. Only authored free lengths respond,
        // in world wind direction, so the roots stay on the moving scalp.
        float mobility=clamp(a.uv.y,0.,1.);
        // The fitted short locks span a few millimetres. Leave the
        // original long plait and loose lengths free to respond to wind.
        if(finish==38 && u.refinement.y==13. && a.uv.z>=1.) mobility*=.065;
        if(finish==44) {
            // Roots lie on the fitted skull. Only the tail behind the nape flexes.
            mobility=smoothstep(.106,.14,-a.p.z)*(1.-smoothstep(1.47,1.73,a.p.y));
        }
        float phase=u.weather.w*1.88495559+a.p.y*19.+a.p.x*15.;
        // Wet lengths hang heavier and flutter less as water accumulates.
        float wet=saturate(u.castClimate.z);
        // The export already scales each short strand by its free length.
        // Applying that mask twice made short hair look fixed in a gust.
        float scale=mobility*(mix(.052,.041,wet)+mix(.018,.007,wet)*sin(phase));
        o.world.xz+=u.castClimate.xy*scale;
    }
    o.position=horizonClip(objectClip(p,o.world,u),finish,a.uv.zw,u);
    o.clip=dot(u.clipPlane,float4(o.world,1));
    o.light=u.light*float4(o.world,1);
    if(finish==94 && dot(n,n)<1e-8) n=float3(0,1,0);
#if MR_LANDSCAPE
    // Lift both edges before interpolation. Opposite horizontal rim normals
    // otherwise cancel at the midpoint and cannot be normalized.
    if(finish==28 && a.uv.x>500.) n.y+=.32;
#endif
    o.normal=normalize((u.model*float4(n,0)).xyz);
    o.uv=a.uv.xy;
    o.color=float4((finish==23 || finish==24) ? a.p.xyz : (finish>=64 && finish<=68) ? a.tint.xyz : a.tint.xyz*u.color.xyz,1.);
    if(u.refinement.y==7. && u.refinement.w==1.) o.color.xyz=u.color.xyz;
    if(u.living.w>0. && (finish==28 || finish==32)) o.color.w=a.tint.w;
#if MR_LANDSCAPE
    // Quantize the signed plane offset once per vertex, before interpolation.
    // All six vertices in an axial bay wall share the same integer key.
    if(finish==25 && a.uv.x < -4000.) o.color.w=round(dot(a.p.xz,n.xz)*4.);
#endif
    if(finish==94) o.color.w=a.tint.w;
    if(finish==23) o.color.w=teaHand;
    if(u.refinement.y==13. && (finish==40 || finish==38)) o.color.xyz=a.p.xyz;
    if(u.refinement.y==13. && finish==38) o.color.w=a.uv.z;
    if(u.refinement.y==13. && finish==40) o.color.w=1.-a.uv.w;
    if(finish==83 && u.refinement.y==12.) {
        // AEGIS lash ribbons store the two edges in separate halves of V.
        float edge=step(.5,a.uv.y);
        o.color=float4(a.uv.w,edge,(a.uv.y-.5*edge)/.48,a.tint.w);
        if(a.tint.w<.5) o.color.y=a.uv.z;
    }
    if(finish==13 && u.refinement.y>0.) o.color.xyz=a.p.xyz;
    if(finish==45 && u.refinement.z==3.) o.color.w=a.uv.w;
    if(finish==3) o.color.w=1.-a.uv.z;
    if(finish==2 || finish==4 || finish==7) o.color.w=a.tint.w; // Crossfall, glass or crate.
    if(finish==34) o.color=a.tint; // Room dimensions and the bay's stable style.
    return o;
}
VertexOut placed(uint id,device const Vtx *v,constant Uniforms &u,device const PackedPose *poses,
                 constant FootFit &fit,device const uchar *legWeights,constant PlayerJointUniform &joints,
                 device const float4 *greeting,device const float4 *phoneSkin,
                 device const SkeletalInfluence *skin,constant float4x4 *palette,
                 device const PackedPose *homeA,device const PackedPose *homeB,
                 device const PackedPose *faceA,device const PackedPose *faceB,device const PackedPose *faceRest) {
    if(u.refinement.y==6. || (u.refinement.y==9. || u.refinement.y==10.)) {
        // Only the wardrobe landmarks index animation data. The dense local
        // surface follows the resulting rigid frame in every pass.
        uint3 ids=uint3(u.refinement.xzw);
        float3 posed[3];
        #pragma clang loop unroll(disable)
        for(uint k=0;k<3;++k) {
            posed[k]=originalVertex(ids[k],v,u,poses,fit,legWeights,joints,greeting,phoneSkin,skin,palette,
                                     homeA,homeB,faceA,faceB,faceRest).world;
        }
        float3 origin=v[ids.x].p.xyz;
        float3x3 rest=aegis::landmark_basis(origin,v[ids.y].p.xyz,v[ids.z].p.xyz);
        float3x3 frame=aegis::landmark_basis(posed[0],posed[1],posed[2])*transpose(rest);
        if(dot(frame[0],frame[0])<.5) frame=float3x3(u.model[0].xyz,u.model[1].xyz,u.model[2].xyz);
        VertexOut o;
        float3 local=v[id].p.xyz;
        // Local face coordinates in metres. Lift the lip corners and
        // cheeks as the cup fills, easing out with the release.
        float focus=smoothstep(.05,.85,u.interaction.x);
        bool rig=(u.refinement.y==9. || u.refinement.y==10.);
        float3 localN=v[id].n.xyz;
        float3 eyeRay=0.;
        if(rig) {
            float side=sign(local.x);
            float seconds=u.phase.x*3.4;
            float aim=smoothstep(.01,.53,u.interaction.x);
            float smile=focus*smoothstep(.19,.96,u.interaction.y);
            float4 muscle=v[id].tint;
            if(u.surface.z==47. || u.surface.z==90.) {
                float jaw=muscle.w*(.024*smile+.004*(1.+sin(seconds*1.44)));
                float2x2 hinge=aegis::weighted_turn(jaw,1.);
                float2 originYZ=float2(1.63385,.00094);
                local.yz=originYZ+hinge*(local.yz-originYZ);
                localN.yz=hinge*localN.yz;
                float expression=smile*(1.+.075*side);
                if(u.refinement.y==10.) {
                    // Brow anticipation precedes the head turn. The right
                    // cheek follows the lip corner a little later.
                    float anticipate=aim*(1.-focus);
                    float cheek=smoothstep(.16+.065*side,.94,u.interaction.y)*focus;
                    local.y+=muscle.z*(.003*anticipate+.001*cheek);
                    local.x+=side*muscle.y*cheek*.0012;
                    local.z+=muscle.x*smile*.0013;
                    localN.y-=.08*muscle.y*cheek;
                    // Close the lower lip slightly later than the jaw. Keep
                    // the dental arch rigid and move only the lip corners.
                    float release=smile*(1.-smile);
                    local.y+=muscle.x*.003*release;
                    localN.z+=.055*muscle.x*release;
                }
                local.xy+=float2(side*.006,.009)*expression*muscle.x;
                local.y+=.0028*expression*muscle.y+(.001*smile-.0022*focus)*muscle.z;
                local.z+=.0013*expression*muscle.y;
            }
            if(u.surface.z==88.) {
                // Each eye rotates about its own bind centre. The small
                // inward component converges during close fixation.
                float3 centre=float3(side*.03148,1.66419,.061);
                float3 delta=local-centre;
                float lever=.28*u.interaction.x;
                float3 handle=float3(19.71-.034*cos(lever)-.14*sin(lever),
                                     1.16-.034*sin(lever)+.14*cos(lever),4.25);
                float3 target=transpose(frame)*(handle-posed[0])+origin-centre;
                // Share attention between the work area and handle, with
                // comfortable angular limits even very near the target.
                float lateral=clamp(-target.x/max(.22,target.z),-.60,.60);
                float down=clamp(-target.y/max(.22,length(target.xz)),-.6,.75);
                float2x2 yaw=aegis::weighted_turn((.33*lateral+.017*side)*aim+.009*sin(seconds*2.3),1.);
                float2x2 pitch=aegis::weighted_turn(.30*down*aim+.006*sin(seconds*1.7),1.);
                if(u.refinement.y==10.) {
                    eyeRay=transpose(frame)*(u.eye.xyz-posed[0])+origin-centre;
                    eyeRay.yz=transpose(pitch)*eyeRay.yz;
                    eyeRay.xz=transpose(yaw)*eyeRay.xz;
                }
                delta.xz=yaw*delta.xz;
                delta.yz=pitch*delta.yz;
                localN.xz=yaw*localN.xz;
                localN.yz=pitch*localN.yz;
                local=centre+delta;
            }
        } else if(u.surface.z==47.) {
            float smile=focus*smoothstep(.12,.95,u.interaction.y);
            float2 cheek=float2(abs(local.x),local.y);
            float front=smoothstep(.043,.071,local.z);
            float corner=1.-smoothstep(.003,.024,length(cheek-float2(.021,1.599)));
            float cheekLift=1.-smoothstep(.006,.032,length(cheek-float2(.038,1.628)));
            float brow=1.-smoothstep(.004,.018,length(cheek-float2(.027,1.686)));
            local.y+=front*(smile*(.003*corner+.0015*cheekLift)-.0016*focus*brow);
            local.x+=sign(local.x)*.0014*corner*front*smile;
        }
        // Keep the lash line and adjacent lid vertices on the same blink.
        if(u.surface.z==47. || u.surface.z==44.) {
            float2 delta=(float2(abs(local.x),local.y)-float2(.0314,1.66418));
            float aperture=1.-smoothstep(.013,.020,abs(delta.x));
            float lid=aperture*(1.-smoothstep(.006,.016,abs(delta.y)))*smoothstep(.055,.070,local.z);
            float closing=lid*mix(.08+.10*focus,1.,saturate(u.posture.w));
            if(rig) {
                float2 lids=v[id].uv.zw;
                float follow=clamp(.20+.17*focus+.05*max(lids.x,lids.y),0.,.35);
                closing=lid*mix(follow,1.,saturate(u.posture.w));
            }
            local.y-=closing*(delta.y+.0022);
            local.z+=.0038*closing;
        }
        o.world=posed[0]+frame*(local-origin);
        if(u.refinement.y==10. && u.surface.z==44.) {
            // Only free lengths behind the skull move. Lash cards stay fixed.
            float loose=smoothstep(.078,.155,-local.z)*(1.-smoothstep(1.58,1.72,local.y));
            float wet=saturate(u.castClimate.z);
            float sway=sin(u.phase.x*13.+local.y*11.)*.012;
            o.world.xz+=loose*(u.castClimate.xy*(.046-.021*wet)+frame[0].xz*(sway*(1.-.55*wet)));
            o.world.y-=.008*wet*loose;
        }
        float4 point=float4(o.world,1);
        o.position=districtProject(u.vp,point,int(u.surface.z));
        o.light=u.light*point;
        o.clip=dot(u.clipPlane,point);
        o.normal=normalize(frame*localN);
        o.uv=v[id].uv.xy;
        o.color=u.surface.z==88. ? float4(rig ? v[id].p.xyz : local,1) : float4(1);
        if(rig && u.surface.z==47.) o.color.w=focus*(v[id].tint.z+v[id].tint.y*u.interaction.y);
        // The unused flat lighting lane carries the posed eye-space ray.
        o.backsplash=eyeRay;
        // Bind coordinates need perspective interpolation, unlike the eye ray.
        if(u.refinement.y==10. && (u.surface.z==47. || u.surface.z==89.))
            o.color.xyz=v[id].p.xyz;
        return o;
    }
    // Never index a skin, pose, expression or contact buffer with a derived ID.
    bool split=u.refinement.x>0. && id>=uint(u.refinement.x);
    float3 link=split ? v[id].p.xyz : float3(0.);
    uint index=split ? uint(link.x) : id;
    VertexOut a=originalVertex(index,v,u,poses,fit,legWeights,joints,greeting,phoneSkin,skin,palette,homeA,homeB,faceA,faceB,faceRest);
    if(!split) return a;
    VertexOut b=originalVertex(uint(link.y),v,u,poses,fit,legWeights,joints,greeting,phoneSkin,skin,palette,homeA,homeB,faceA,faceB,faceRest);
    float3 edge=b.world-a.world;
    float limit=u.refinement.y==2. || u.refinement.y==4. ? .004 : .0025;
    a.world=(a.world+b.world)*.5+aegis::edge_bulge(edge,a.normal,b.normal,link.z*limit);
    float3 normal=a.normal+b.normal;
    if(dot(normal,normal)>1e-8) a.normal=normalize(normal);
    a.color=(a.color+b.color)*.5;
    a.uv=(a.uv+b.uv)*.5;
    float4 point=float4(a.world,1);
    a.position=districtProject(u.vp,point,int(u.surface.z));
    a.clip=dot(u.clipPlane,point);
    a.light=u.light*point;
    return a;
}
inline void quarterPatchLight(thread VertexOut &o,constant Uniforms &u) {
    // The incident light at this fixed patch is uniform across the draw.
    if(u.teaStudy.x>.5) {
        float3 daylight=mix(float3(.77,.86,.96),float3(.61,.67,.72),u.weather.x)
                       *mix(float3(1.),float3(.32,.36,.49),u.sunlight.w);
        float3 patch=float3(21.71,1.42,5.4);
        float3 opening=float3(9.75,1.65,5.5)-patch;
        float block=aegis::sphere_shadow(opening,.88,float3(u.teaPeople.x,1.,u.teaPeople.y)-patch,.28);
        o.backsplash=aegis::patch_incident(opening,float3(-1,0,0),daylight*81.,1.,1.-block);
    }
}
// The caller uses this only for already uploaded rigid world lists, zero
// refinement and an explicit finish allowlist. Keep shading attributes and
// projection identical to the non-animated originalVertex path.
vertex VertexOut quarterRigidVertex(uint id [[vertex_id]],device const Vtx *v [[buffer(0)]],
                                   constant Uniforms &u [[buffer(1)]]) {
    Vtx a=v[id]; int finish=int(u.surface.z);
    VertexOut o;
    float3 p=(finish==91 || finish==95) ? districtLeafPosition(a.p.xyz,finish==95 ? 1.-a.uv.y : a.uv.y,u) : a.p.xyz;
    o.world=(u.model*float4(p,1)).xyz;
    float4 point=float4(o.world,1);
    o.position=horizonClip(districtProject(u.vp,point,finish),finish,a.uv.zw,u);
    o.clip=dot(u.clipPlane,point);
    o.light=u.light*point;
    o.normal=normalize((u.model*float4(a.n.xyz,0)).xyz);
    o.uv=a.uv.xy;
    o.color=float4(a.tint.xyz*u.color.xyz,1.);
    if(u.living.w>0. && (finish==28 || finish==32)) o.color.w=a.tint.w;
    if(finish==3) o.color.w=1.-a.uv.z;
    if(finish==2 || finish==4 || finish==7) o.color.w=a.tint.w;
    if(finish==34) o.color=a.tint;
    o.backsplash=0.;
    quarterPatchLight(o,u);
    return o;
}
inline VertexOut fittedVertex(uint id,device const Vtx *v,constant Uniforms &u,
                              device const SkeletalInfluence *skin,constant float4x4 *palette) {
    Vtx a=v[id];
    float3 p=a.p.xyz,n=a.n.xyz,hairAcross=0.;
    poseRig(a,p,n,hairAcross,id,u,skin,palette);
    return finishVertex(a,p,n,hairAcross,int(u.surface.z),0.,u);
}
vertex VertexOut quarterRigVertex(uint id [[vertex_id]],device const Vtx *v [[buffer(0)]],
    constant Uniforms &u [[buffer(1)]],device const SkeletalInfluence *skin [[buffer(8)]],
    constant float4x4 *palette [[buffer(9)]]) {
    VertexOut o=fittedVertex(id,v,u,skin,palette);
    quarterPatchLight(o,u); return o;
}
vertex float4 quarterRigShadow(uint id [[vertex_id]],device const Vtx *v [[buffer(0)]],
    constant Uniforms &u [[buffer(1)]],device const SkeletalInfluence *skin [[buffer(8)]],
    constant float4x4 *palette [[buffer(9)]]) {
    VertexOut o=fittedVertex(id,v,u,skin,palette);
    return o.light;
}
vertex float4 quarterRigContact(uint id [[vertex_id]],device const Vtx *v [[buffer(0)]],
    constant Uniforms &u [[buffer(1)]],device const SkeletalInfluence *skin [[buffer(8)]],
    constant float4x4 *palette [[buffer(9)]]) {
    VertexOut o=fittedVertex(id,v,u,skin,palette);
    return o.position;
}
vertex VertexOut quarterVertex(uint id [[vertex_id]],device const Vtx *v [[buffer(0)]],
                               constant Uniforms &u [[buffer(1)]],device const PackedPose *poses [[buffer(2)]],
                               constant FootFit &fit [[buffer(3)]],device const uchar *legWeights [[buffer(4)]],
                            constant PlayerJointUniform &joints [[buffer(5)]],
                            device const float4 *greeting [[buffer(6)]],
                            device const float4 *phoneSkin [[buffer(7)]],
                            device const SkeletalInfluence *skin [[buffer(8)]],
                            constant float4x4 *palette [[buffer(9)]],
                            device const PackedPose *homeA [[buffer(10)]],device const PackedPose *homeB [[buffer(11)]],
                            device const PackedPose *faceA [[buffer(12)]],device const PackedPose *faceB [[buffer(13)]],device const PackedPose *faceRest [[buffer(14)]]) {
    VertexOut o=placed(id,v,u,poses,fit,legWeights,joints,greeting,phoneSkin,skin,palette,homeA,homeB,faceA,faceB,faceRest);
    quarterPatchLight(o,u);
    return o;
}
vertex float4 quarterShadow(uint id [[vertex_id]],device const Vtx *v [[buffer(0)]],
                            constant Uniforms &u [[buffer(1)]],device const PackedPose *poses [[buffer(2)]],
                            constant FootFit &fit [[buffer(3)]],device const uchar *legWeights [[buffer(4)]],
                            constant PlayerJointUniform &joints [[buffer(5)]],
                            device const float4 *greeting [[buffer(6)]],
                            device const float4 *phoneSkin [[buffer(7)]],
                            device const SkeletalInfluence *skin [[buffer(8)]],
                            constant float4x4 *palette [[buffer(9)]],
                            device const PackedPose *homeA [[buffer(10)]],device const PackedPose *homeB [[buffer(11)]],
                            device const PackedPose *faceA [[buffer(12)]],device const PackedPose *faceB [[buffer(13)]],device const PackedPose *faceRest [[buffer(14)]]) {
    return placed(id,v,u,poses,fit,legWeights,joints,greeting,phoneSkin,skin,palette,homeA,homeB,faceA,faceB,faceRest).light;
}
vertex float4 quarterContactDepth(uint id [[vertex_id]], device const Vtx *v [[buffer(0)]],
                                  constant Uniforms &u [[buffer(1)]], device const PackedPose *poses [[buffer(2)]],
                                  constant FootFit &fit [[buffer(3)]],device const uchar *legWeights [[buffer(4)]],
                            constant PlayerJointUniform &joints [[buffer(5)]],
                            device const float4 *greeting [[buffer(6)]],
                            device const float4 *phoneSkin [[buffer(7)]],
                            device const SkeletalInfluence *skin [[buffer(8)]],
                            constant float4x4 *palette [[buffer(9)]],
                            device const PackedPose *homeA [[buffer(10)]],device const PackedPose *homeB [[buffer(11)]],
                            device const PackedPose *faceA [[buffer(12)]],device const PackedPose *faceB [[buffer(13)]],device const PackedPose *faceRest [[buffer(14)]]) {
    return placed(id,v,u,poses,fit,legWeights,joints,greeting,phoneSkin,skin,palette,homeA,homeB,faceA,faceB,faceRest).position;
}
// World meshes admitted by the renderer's rigid-depth allowlist have no
// animation, subdivision or vertex displacement. Keep the transform math
// identical to originalVertex while avoiding its character rig paths.
vertex float4 quarterRigidShadow(uint id [[vertex_id]], device const Vtx *v [[buffer(0)]],
                                  constant Uniforms &u [[buffer(1)]]) {
    Vtx a=v[id];
    float3 p=int(u.surface.z)==91 ? districtLeafPosition(a.p.xyz,a.uv.y,u) : a.p.xyz;
    float3 world=(u.model*float4(p,1)).xyz;
    return u.light*float4(world,1);
}
vertex float4 quarterRigidContactDepth(uint id [[vertex_id]], device const Vtx *v [[buffer(0)]],
                                        constant Uniforms &u [[buffer(1)]]) {
    Vtx a=v[id];
    float3 p=int(u.surface.z)==91 ? districtLeafPosition(a.p.xyz,a.uv.y,u) : a.p.xyz;
    float3 world=(u.model*float4(p,1)).xyz;
    return districtProject(u.vp,float4(world,1),int(u.surface.z));
}
// Static scan geometry shares one vertex/index pair for all placements of each rock.
vertex VertexOut quarterRockVertex(uint id [[vertex_id]], uint instance [[instance_id]],
        device const Vtx *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]],
        device const float4x4 *placements [[buffer(2)]]) {
    Vtx a=v[id];
    float4x4 model=placements[instance];
    float4 world=model*a.p;
    VertexOut o;
    o.backsplash=0;
    o.world=world.xyz; o.position=districtProject(u.vp,world); o.light=u.light*world;
    o.clip=dot(u.clipPlane,world); o.uv=a.uv.xy;
    o.normal=normalize((model*float4(a.n.xyz,0.)).xyz);
    o.color=float4(normalize((model*float4(a.tint.xyz,0.)).xyz),a.tint.w);
    return o;
}
vertex float4 quarterRockDepth(uint id [[vertex_id]], uint instance [[instance_id]],
        device const Vtx *v [[buffer(0)]], constant float4x4 &viewProjection [[buffer(1)]],
        device const float4x4 *placements [[buffer(2)]]) {
    return districtProject(viewProjection,placements[instance]*v[id].p);
}
vertex float4 quarterSky(uint id [[vertex_id]]) {return float4(id==1?3.:-1.,id==2?3.:-1.,.99999,1.);}
float3 weatherSky(float3 dir, float4 weather, float dusk, bool regionalLook=false) {
    if(regionalLook) {
        // Visible sky and the reflected atlas sample the same two layers.
        // A circular wind phase closes exactly at the 180 s shower seam.
        float h=saturate(dir.y), storm=saturate(weather.x);
        float phase=weather.w*(2.*M_PI_F/180.);
        float2 gust=float2(sin(phase),1.-cos(phase));
        float3 sun=normalize(mix(float3(-.54,.80,-.28),float3(-.77,.34,.31),dusk));
        float towards=clamp(dot(dir,sun),-1.,1.);
        float glow=aegis::aerosol_phase(towards,.66);
        float2 uv=dir.xz/(.135+h)*1.30+float2(2.,6.)+gust*(.24+.18*storm);
        float mass=cloud(uv);
        float2 wisps=uv*float2(5.8,7.2)+mass*2.12-gust*.28;
        float fibre=noise2(wisps)+.43*noise2(wisps*2.04)-.715;
        float shade=noise2(uv*1.18+sun.xz*.31);
        float density=mass+fibre*.087+storm*.265;
        float cover=smoothstep(.41,.61,density)*smoothstep(.0,.098,h+.082*storm);
        float silver=smoothstep(.43,.55,density)*(1.-smoothstep(.56,.69,density));
        float3 amber=mix(float3(1.,.91,.73),float3(1.,.49,.21),dusk);
        float3 clear=mix(float3(.48,.65,.79),float3(.059,.247,.53),sqrt(h));
        float3 evening=mix(float3(.275,.151,.101),float3(.021,.059,.135),sqrt(h));
        float3 air=mix(clear,evening,dusk);
        air+=amber*((.016+.008*dusk)*glow+.33*powr(saturate(towards),98.))*(1.-.79*storm);
        float light=saturate(.60+1.19*(mass-shade)+.41*fibre);
        float3 cloudBase=mix(float3(.30,.38,.48),float3(.92,.94,.91),light);
        cloudBase=mix(cloudBase,mix(float3(.085,.125,.17),float3(.48,.56,.61),light),storm);
        cloudBase*=mix(float3(1.),float3(.33,.259,.26),dusk);
        cloudBase+=amber*silver*(.11+.034*glow)*(1.-.74*storm);
        float3 vault=mix(air,cloudBase,cover);
        float3 veil=mix(float3(.45,.52,.58),float3(.142,.138,.167),dusk);
        return mix(vault,veil,storm*(.15+.49*(1.-smoothstep(0.,.25,h))));
    }
    float3 fair = atmosphere(dir);
    fair=mix(fair,float3(.22,.14,.11)+float3(-.155,-.048,.047)*smoothstep(0.,.7,max(0.,dir.y)),dusk);
    if(weather.x<=0.)return fair;
    float h=max(.0,dir.y);
    float cloudMass=cloud(dir.xz/(.22+h)*1.4+float2(weather.w*.012,weather.w*.003));
    float3 deck=mix(float3(.16,.20,.234),float3(.43,.48,.50),cloudMass);
    return mix(fair,deck*(1.-.64*dusk),weather.x*.90);
}
// Receiver reflections share one weather evaluation in solid-angle
// coordinates. Keep the visible sky analytic so cloud silhouettes stay crisp.
constant float skyLow = -.0625;
constant float skyTau = 6.28318530718;
kernel void quarterReflectedSky(texture2d<half,access::write> target [[texture(0)]],
                               constant float4 &parameters [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv=(float2(id)+.5)/float2(target.get_width(),target.get_height());
    float y=mix(skyLow,1.,uv.y);
    float angle=(uv.x-.5)*skyTau;
    float radius=sqrt(max(0.,1.-y*y));
    float3 dir=float3(cos(angle)*radius,y,sin(angle)*radius);
    // Cloud cover, dusk blend and weather seconds are supplied by the game.
    float4 weather=float4(parameters.x,0.,0.,parameters.z);
    target.write(half4(half3(weatherSky(dir,weather,parameters.y,parameters.w>.5)),1.),id);
}
float3 reflectedSky(texture2d<half> sky, float3 dir) {
    constexpr sampler lookup(coord::normalized,s_address::repeat,t_address::clamp_to_edge,filter::linear);
    float2 uv=float2(atan2(dir.z,dir.x)/skyTau+.5,(dir.y-skyLow)/(1.-skyLow));
    return float3(sky.sample(lookup,uv,level(0.)).rgb);
}
// The shared sky lookup is a mirror sample. Approximate its broad lobe
// with a continuous sky/ground integral on rough fabric, skin and hair.
// Preserve the mirror response at the cornea and on wet, smooth surfaces.
inline float3 castEnvironment(float3 mirror, float up, float roughness, float storm, float dusk) {
    float3 sky=mix(float3(.36,.51,.68),float3(.31,.37,.43),storm);
    float3 ground=mix(float3(.118,.120,.103),float3(.104,.12,.137),storm);
    sky=mix(sky,float3(.139,.102,.128),dusk);
    ground*=1.-.61*dusk;
    float3 broad=aegis::hemisphere_diffuse(clamp(up,-1.,1.),1.,sky,ground);
    float spread=smoothstep(.14,.59,roughness);
    return mix(mirror,broad,.97*spread);
}
// Four tyre heights define the same local road plane as the chassis.
// Coordinates are (across, forward) in metres. The wet jets and the lamps
// must follow this plane on the hill road as well as on the city tarmac.
inline float2 wheelFrame(float2 offset,float2 f) {
    return float2(dot(offset,float2(-f.y,f.x)),dot(offset,f));
}
inline float axleHeight(float2 local,float4 plane) {
    return plane.x + dot(local,plane.zy);
}
inline float hatchOcclusion(float2 local) {
    float2 q=abs(local);
    float2 d=max(q-float2(.60,1.50),0.);
    float soft=1.-smoothstep(.0,.78,length(d));
    float2 footprint=(q-float2(.793,1.26))/float2(.185,.34);
    float tyre=1.-smoothstep(.31,1.13,length(footprint));
    return max(.64*soft,.87*tyre);
}

// World-space distances to the same authored road centres as navigation.
// Each fragment uses only the nearest lane of each orientation. A dash
// cannot extend through a junction, an unmarked access road or a driveway.
inline float4 wetStreetFrame(float2 p) {
    constexpr float columns[]={MR_RING_ROADS};
    constexpr float rows[]={MR_CROSS_ROADS};
    float dx=abs(p.x), dz=500.;
    for(uint j=0;j<sizeof(columns)/sizeof(float);j++) dx=min(dx,abs(p.x-columns[j]));
    for(uint j=0;j<sizeof(rows)/sizeof(float);j++) dz=min(dz,abs(p.y-rows[j]));
    bool across=dz<dx;
    float fromJunction=across ? dx-(abs(p.x)<20. ? 8. : 4.) : dz-3.5;
    float radius=across ? 3.5 : (abs(p.x)<8. ? 7.9 : 4.);
    return float4(across?p.x:p.y,min(dx,dz),fromJunction,radius);
}
// Repairs follow a lane trench or an infrequent saw-cut patch. Use
// metre-space distances and taper the aggregate at oblique angles.
inline float2 streetRepairs(float2 along,float2 p,float edge,float span) {
    float fade=1.-smoothstep(.027,.23,span);
    float sand=noise2(p*15.8);
    float2 q=float2(along.x,along.y-edge*.51);
    float run=floor((q.x+5.7)/13.4);
    float2 key=float2(run,sign(p.x+p.y*.0001)*8.+floor(edge));
    float first=hash2(key);
    float2 local=float2(q.x+5.7-(run+.5)*13.4,q.y);
    local-=float2((first-.5)*5.,(hash2(key+13.7)-.5)*min(2.,edge*.31));
    local.y+=local.x*(first-.5)*.12;
    float2 box=abs(local)-float2(1.21+.9*first,.71+.38*first);
    float limit=max(box.x,box.y)+.018*(sand-.5);
    float active=smoothstep(.38,.81,hash2(key+2.9));
    float patch=active*(1.-smoothstep(-.024,.016+span,limit));
    float cut=active*(1.-smoothstep(.005,.022+.32*span,abs(limit)));
    float split=abs(q.y+.64+.13*noise2(float2(q.x*.72,edge))+.071*noise2(p*2.7)+.021*sand);
    float fissure=(1.-smoothstep(.004,.016+.21*span,split))
                  *smoothstep(.53,.78,noise2(p*.39))*(1.-patch);
    return float2(patch,fade*max(cut,fissure));
}

inline float weatheredDash(float4 lane, float pixel) {
    float u=abs(fract(lane.x/5.+.5)-.5)*5.;
    float aa=clamp(pixel*.5,.002,.16);
    float stripe=1.-smoothstep(.045-aa,.045+aa,lane.y);
    float cut=1.-smoothstep(1.06-aa,1.06+aa,u);
    return stripe*cut*smoothstep(.75,1.55,lane.z)*(1.-smoothstep(.18,.45,pixel));
}

inline float3 dippedLamp(float2 local,float height,float dusk,float rain) {
    float reach=local.y-1.92;
    if(reach<=0. || reach>=23. || height<=-.70 || height>1.26) return 0.;
    // Two soft overlapping beams. Lose light gradually where the road
    // falls away under the car instead of drawing a rectangular cutoff.
    float across=abs(local.x);
    float spread=.27+.11*reach;
    float beam=abs(across-.61)/spread;
    float cone=exp2(-.86*beam*beam)*(1.-smoothstep(1.48,2.40,beam));
    float cutoff=(1.-smoothstep(.48,.92,height+reach*.016))*smoothstep(-.70,-.05,height);
    float taper=smoothstep(0.,1.2,reach)*(1.-smoothstep(9.,23.,reach))/(1.+reach*reach*.016);
    return float3(1.12,.98,.75)*cone*cutoff*taper*max(dusk,.33*rain)*1.23;
}
inline float wakeFilm(float2 local,float wet,float dusk,float stop,float jitter) {
    float run=-local.y-1.89;
    float lobe=smoothstep(0.,.28,run)*(1.-smoothstep(.40,3.8,run));
    float band=abs(abs(local.x)-.67+jitter);
    return wet*lobe*(1.-smoothstep(.042,.25+.026*max(run,0.),band))*(.23*dusk+.42*stop);
}

struct RainVertex { float4 position [[position]]; float alpha; };
struct RainShelter { float4 bounds; float2 ceiling; };

vertex RainVertex quarterRain(uint id [[vertex_id]],uint drop [[instance_id]],
    constant Uniforms &u [[buffer(1)]],constant RainShelter *shelters [[buffer(3)]]) {
    constexpr float2 corners[6]={{-1,0},{1,0},{1,1},{-1,0},{1,1},{-1,1}};
    float k=float(drop);
    float2 seed=float2(hash2(float2(k,19)),hash2(float2(k,71)))*21.;
    // A repeating world-space rain field avoids drops sticking to the follow camera.
    float height=fract(hash2(float2(12,k))-u.weather.w*(.85+.23*hash2(float2(k,1))))*8.;
    float2 drift=float2(-.13,.045)*height;
    float2 xz=u.eye.xz+fract((seed+drift-u.eye.xz)/21.+.5)*21.-10.5;
    float2 c=corners[id%6];
    float3 p=float3(xz.x,height+u.bedrock.w,xz.y);
    float2 view=normalize(u.eye.xz-xz+float2(.0001,0));
    float radius=.005, streak=.165;
#if MR_LANDSCAPE
    if(u.living.w>0.) {
        float size=hash2(float2(k,56.));
        radius=mix(.0024,.0054,size)*(1.-.38*c.y);
        streak=mix(.081,.174,size);
    }
#endif
    p.xz+=float2(-view.y,view.x)*c.x*radius;
    p+=float3(-.026,.165,.008)*(streak/.165)*c.y;
    float distance=length(xz-u.eye.xz);
    float a=.32*smoothstep(1.15,2.65,distance)*(1.-smoothstep(6.,10.3,distance))*smoothstep(.34,.58,height);
#if MR_LANDSCAPE
    if(u.living.w>0.) {
        float3 eyeRay=p-u.eye.xyz;
        float cosine=dot(eyeRay,u.sunlight.xyz)/max(.01,length(eyeRay));
        float glint=aegis::aerosol_phase(cosine,.53);
        a*=min(1.27,.71+.11*glint)*(1.-.69*c.y)*(1.-.59*u.sunlight.w);
    }
#endif
    // Reuse a bounded subset of the rain pass for wet rear tyre spray.
    // The two jets follow the car and fall back under gravity.
    if(u.districtStudy.w>.04 && drop%10==0 && (u.wheelPlane.w>0. || abs(u.carLamps.x)<6.5)) {
        float speed=u.districtStudy.w;
        float age=fract(seed.x+u.weather.w*2.6);
        float t=age*.38;
        float2 f=u.districtStudy.yz, side=float2(-f.y,f.x);
        float lateral=(drop%20==0 ? 1. : -1.)*(.793+t*(.2+.08*seed.y));
        xz=u.carLamps.xy+side*lateral-f*(1.46+t*speed*(3.+seed.x*.19));
        float y=.08+(.9+seed.y*.066)*t-4.905*t*t;
        float ground=axleHeight(wheelFrame(xz-u.carLamps.xy,f),u.wheelPlane);
        p=float3(xz.x,y+ground,xz.y);
        p.xz+=side*c.x*.011;
        p.y+=c.y*.022;
        a=.28*speed*u.weather.z*(1.-age)*smoothstep(.045,.09,y);
    }
    for(int i=0;i<int(u.phase.w);i++){
        float4 b=shelters[i].bounds;
        float t=clamp((xz.x-b.x)/max(b.z-b.x,0.001),0.,1.);
        float roof=mix(shelters[i].ceiling.x,shelters[i].ceiling.y,t);
        if(all(xz>=b.xy)&&all(xz<=b.zw)&&p.y<roof)a=0.;
    }
    RainVertex o;o.position=districtProject(u.vp,float4(p,1));o.alpha=a;return o;
}
fragment half4 rainDrop(RainVertex in [[stage_in]]) {return half4(.59,.69,.73,in.alpha);}
// Project the cloud sheet from both the eye and the ground receiver.
float regionalCloud(float3 origin, float3 ray, float clock) {
    float2 hit=origin.xz+ray.xz*max(0.,2400.-origin.y)/max(.08,ray.y);
    float2 uv=hit*.00093+float2(.012,.004)*clock;
    return smoothstep(.38,.74,.68*noise2(uv)+.32*noise2(uv*2.1+19.));
}
float3 regionalSky(float3 origin, float3 ray, constant Uniforms &u) {
    if(u.living.w<=0.) return weatherSky(ray,u.weather,u.sunlight.w,u.quality.y>.5);
#if MR_LANDSCAPE
    // Share the cooked cloud field with ground shadows. Sample erosion
    // above and below the centre at displaced world-space ray intersections.
    float3 cloudDeck;
    if(u.quality.x>=2.) {
        cloudDeck=aegis_land::sky(origin,ray,u.sunlight.xyz,u.living.y,u.weather.x);
    } else {
        float h=saturate(ray.y);
        float facing=dot(ray,u.sunlight.xyz);
        float haze=aegis::aerosol_phase(facing,.68);
        float3 clear=mix(float3(.66,.72,.76),float3(.12,.24,.41),sqrt(h));
        float3 sun=mix(float3(1.,.89,.70),float3(1.,.58,.28),u.sunlight.w);
        clear+=sun*(.014+.013*u.weather.x)*haze;
        float2 mass=aegis_land::deck(origin,ray,u.living.y,u.weather.x);
        float2 centre=aegis_land::cloud_uv(origin,ray,u.living.y);
        float2 column=aegis_land::cloud_column(mass,centre,u.sunlight.xz,u.weather.x);
        float2 axis=u.sunlight.xz;
        float low=aegis_land::value((centre-.085*axis)*6.);
        float high=aegis_land::value((centre+.053*axis)*13.+17.);
        float erosion=aegis_land::detail(centre*22.+low);
        float density=saturate(mass.y+.39*(erosion-.5)+.16*(high-.5));
        mass.x=saturate(mass.x+2.1*(density-mass.y));
        float3 strata=float3(.15+.34*low,.45,.11+.25*high);
        float thick=mass.x*(.36+2.15*density+.69*u.weather.x);
        float3 weights=aegis::cloud_weights(strata*thick,h,u.sunlight.y);
        float body=smoothstep(.16,.85,density+.14*u.weather.x+.06*(low-.5));
        float3 diffuse=mix(float3(.66,.67,.69),float3(.12,.155,.218),body);
        float scatter=powr(saturate(facing),4.);
        float edge=4.*mass.x*(1.-mass.x);
        float3 direct=sun*(.21+.082*haze+.38*scatter*edge);
        float3 sky=clear*weights.x+diffuse*weights.y+direct*weights.z;
        // High veil remains visible through gaps in the rain bank.
        float3 veil=mix(float3(.76,.72,.65),float3(.26,.345,.469),.65*low+.35*erosion);
        sky=mix(sky,veil,.16+.54*weights.x);
        // Light passing under a thinning bank warms the rain line.
        float3 warm=float3(1.,.66,.34)*scatter*(.14+.46*edge)*(1.-.64*body);
        float3 rainLine=mix(float3(.51,.59,.66),float3(.25,.313,.395),mass.y);
        sky*=.74+.36*column.x;
        warm+=sun*column.y*(.12+.41*scatter);
        cloudDeck=mix(rainLine,sky,smoothstep(.0,.19,h)) + warm;
    }
    return mix(cloudDeck,weatherSky(ray,u.weather,u.sunlight.w),smoothstep(.42,.98,u.sunlight.w));
#endif
    float blend=max(u.weather.x,u.sunlight.w);
    if(blend>=1.) return weatherSky(ray,u.weather,u.sunlight.w);
    {
        float c=regionalCloud(origin,ray,u.living.y)*smoothstep(.01,.19,ray.y);
        float facing=powr(saturate(dot(ray,u.sunlight.xyz)),8.);
        float3 air=mix(float3(.17,.37,.66),float3(.64,.75,.82),powr(1.-saturate(ray.y),3.));
        float3 day=mix(air,float3(.83,.86,.89)+facing*.38,c)+facing*.18;
        if(blend<=0.) return day;
        return mix(day,weatherSky(ray,u.weather,u.sunlight.w),blend);
    }
}
fragment half4 quarterAir(float4 p [[position]],constant Uniforms &u [[buffer(1)]],
                          texture2d<half> horizon [[texture(0)]]) {
    float2 ndc=p.xy/u.phase.zw*2.-1.; ndc.y=-ndc.y;
    float4 far=u.inverseVP*float4(ndc,1,1);
    float3 ray=normalize(far.xyz/far.w-u.eye.xyz);
    float3 sky=regionalSky(u.eye.xyz,ray,u);
    if(u.districtStudy.x>0.) sky*=mix(float3(1),float3(.071,.14,.25),smoothstep(.64,1.,u.sunlight.w));
    if (u.bungalowLighting.x>=0. && ray.y<.49 && ray.y>-.18) {
        // Project the panorama at the far tree line so it has slight parallax
        // across the plot and remains aligned in the pool reflection pass.
        float2 origin=u.eye.xz-float2(50.,0.);
        float a=dot(ray.xz,ray.xz), b=dot(origin,ray.xz);
        float t=(-b+sqrt(max(0.,b*b+a*(120.*120.-dot(origin,origin)))))/max(.01,a);
        float3 hit=u.eye.xyz+t*ray;
        float longitude=fract(atan2(hit.z,hit.x-50.)/skyTau+.5);
        float altitude=atan2(hit.y-1.55,120.);
        float sourceRow=1024.-altitude*(2048./3.14159265)/.70;
        float row=(sourceRow-624.)/480.;
        if(row>0.) {
            float tileIndex=floor(longitude*4.);
            float2 uv=float2((2.+fract(longitude*4.)*1020.)/1024.,
                             (tileIndex*256.+8.+clamp(row,0.,1.)*239.+.5)/1024.);
            constexpr sampler landscape(coord::normalized,address::clamp_to_edge,filter::linear);
            float4 trees=float4(horizon.sample(landscape,uv,level(0.)));
            float3 vegetation=trees.rgb*mix(float3(1.07,1.05,.94),float3(.52,.58,.64),u.weather.x);
            vegetation*=mix(1.,.24,u.sunlight.w);
            sky=mix(sky,mix(vegetation,sky,.065+.12*u.weather.x),trees.a);
        }
    }
#if MR_LANDSCAPE
    if(u.living.w>0.) sky=aegis_land::daylight(sky,u.sunlight.w);
#endif
    return half4(half3(sky),1);
}
struct RouteFace { float4 extent, pigmentAndBay; };
float3 streetReflection(float3 world, float3 ray, float roughness, float3 sky,
                        constant RouteFace *faces, int count) {
    if(abs(ray.x)<.001) return sky;
    float3 result=sky;
    float nearest=60.;
    for(int k=0;k<count;++k) {
        RouteFace face=faces[k];
        float4 e=face.extent;
        float distance=(e.x-world.x)/ray.x;
        if(distance<=0. || distance>=nearest) continue;
        float2 hit=world.zy+distance*ray.zy;
        float border=min(min(hit.x-e.y,e.z-hit.x),min(hit.y,e.w-hit.y));
        if(border<=0.) continue;
        nearest=distance;
        float blur=max(.06,roughness*distance*.07);
        float3 bounce=face.pigmentAndBay.xyz*(e.x>0. ? .70:.36);
        float bay=face.pigmentAndBay.w;
        if(bay>0.) {
            float offset=abs(fract((hit.x-e.y)/bay)-.5)*bay;
            float floorHeight=fract(hit.y/2.96)*2.96;
            float aperture=min(.81-offset,min(floorHeight-.92,2.32-floorHeight));
            bounce=mix(bounce,float3(.10,.136,.144),smoothstep(-blur,blur,aperture));
        }
        result=mix(sky,bounce,smoothstep(0.,blur,border)*(1.-smoothstep(42.,60.,distance)));
    }
    return result;
}
float ambientVisibility(float4 pixel, float4 projection, texture2d<float, access::read> contact) {
    float near = projection.z, far = projection.w;
    float distance = (near * far) / (near + (1.0 - pixel.z) * (far - near));
    float tolerance = clamp(distance * .004 + 2.5 * fwidth(distance), .035, .18);
    if (distance >= 20.0) return 1.0;
    int2 size = int2(contact.get_width(), contact.get_height());
    float2 location = pixel.xy / projection.xy * float2(size) - 0.5;
    int2 first = int2(floor(location));
    float2 fraction = fract(location);
    float loss = 0.0;
    for (int y = 0; y < 2; ++y) for (int x = 0; x < 2; ++x) {
        int2 at = clamp(first + int2(x, y), int2(0), size - 1);
        float2 sample = contact.read(uint2(at)).rg;
        float depthWeight = sample.y > 0.0
            ? 1.0 - smoothstep(tolerance, 2.0 * tolerance, abs(sample.y - distance)) : 0.0;
        float2 bilinear = select(1.0 - fraction, fraction, bool2(x != 0, y != 0));
        loss += bilinear.x * bilinear.y * depthWeight * (1.0 - sample.x);
    }
    return 1.0 - loss;
}

// A two-metre gravel scan is projected in the world axes. Blend the sampled
// slopes in the geometric tangent plane so neutral texels preserve the hillside normal.
void regionalRock(thread float3 &base, thread float3 &n, thread float &rough,
                  float3 world, float2 coverage, float wetness,
                  texture2d<float> albedo, texture2d<float> normalMap) {
    constexpr sampler ground(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
    float3 p = world*.5, dx = dfdx(p), dy = dfdy(p);
    float revealed = coverage.x * (1. - coverage.y);
    if (revealed < .001) return;
    float3 weights = pow(abs(n),float3(4.));
    weights /= dot(weights,float3(1.));
    float3 slope = 0.;
    float4 pigment = 0.;
    float mixture = smoothstep(.25,.75,noise2(world.xz*.16));
    // U and B point toward increasing U and decreasing image row respectively.
    for (int axis=0;axis<3;axis++) {
        float w=weights[axis];
        float side=n[axis]<0. ? -1. : 1.;
        float3 u = axis==0 ? float3(0,0,-side) : axis==1 ? float3(1,0,0) : float3(side,0,0);
        float3 b = axis==1 ? float3(0,0,-1) : float3(0,1,0);
        if (w<.0005) continue;
        float2 uv=float2(dot(p,u),-dot(p,b));
        float2 gx=float2(dot(dx,u),-dot(dx,b)), gy=float2(dot(dy,u),-dot(dy,b));
        float4 color=albedo.sample(ground,uv,gradient2d(gx,gy));
        float3 relief=normalMap.sample(ground,uv,gradient2d(gx,gy)).rgb*2.-1.;
        if (axis==1) {
            // A second orientation breaks up rows of identical stones on the open track.
            const float2x2 turn=float2x2(float2(.8,-.6),float2(.6,.8));
            float2 shifted=turn*uv+float2(.37,.61);
            float4 other=albedo.sample(ground,shifted,gradient2d(turn*gx,turn*gy));
            float3 detail=normalMap.sample(ground,shifted,gradient2d(turn*gx,turn*gy)).rgb*2.-1.;
            detail.xy=turn*detail.xy;
            color=mix(color,other,mixture);
            relief=mix(relief,detail,mixture);
        }
        pigment+=w*color;
        slope+=w*(relief.x*u+relief.y*b)/max(.35,relief.z);
    }
    float variation=noise2(world.xz*.041+world.y*.012);
    float3 relative=pigment.rgb/float3(.269565,.230422,.180390);
    base*=mix(float3(1.),relative*(.74+.38*variation),revealed);
    base*=1.-.18*wetness*revealed;
    n=normalize(n+revealed*(.74-.15*wetness)*(slope-n*dot(n,slope)));
    rough=mix(rough,clamp(pigment.a-.17*wetness,.38,.97),revealed);
}

// On the pass face the rock strata follow a common strike. Project onto the
// sloping bedding plane so that details keep their scale as the hillside turns.
void exposedBedrock(thread float3 &base, thread float3 &n, thread float &rough,
                    float3 surfaceNormal, float3 world, float snow, float wetness, float4 field,
                    texture2d<float> colorMap, texture2d<float> normalMap) {
    if(field.z<=0.) return;
    constexpr sampler rock(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
    const float3 strike=float3(.22723,0.,-.97384);
    const float3 updip=float3(-.77907,.60,-.18178);
    float3 local=float3(world.x-field.x,world.y,world.z-field.y);
    float2 plane=float2(dot(local,strike),-dot(local,updip));
    float2 uv=plane*field.w;
    float2 dx=dfdx(uv), dy=dfdy(uv);
    float range=1.-smoothstep(field.z*.54,field.z,length(local.xz));
    float slope=smoothstep(.025,.16,1.-surfaceNormal.y);
    float possible=range*slope*(1.-snow);
    if(possible<.001) return;

    // Break the exposure into weathered faces and scree pockets. A common
    // strike keeps the stone coherent without painting regularly spaced bands.
    float breakup=noise2(plane*.075);
    float2 warped=plane+float2(5.*breakup,6.*noise2(plane*.041+17.));
    float face=noise2(warped*float2(.040,.095))*.72+noise2(warped*.18)*.28;
    float amount=possible*smoothstep(.26,.68,face+.17*slope);
    if(amount<.001) return;

    // Three neighboring projections of the same physical scan break the
    // repeated features on broad faces. All share derivatives and bedding direction.
    float2 cellCoord=uv*.42;
    float2 cell=floor(cellCoord), f=fract(cellCoord);
    bool lower=f.x+f.y<1.;
    float2 corner=lower ? float2(0.) : float2(1.);
    float3 w=lower ? float3(1.-f.x-f.y,f.x,f.y) : float3(f.x+f.y-1.,1.-f.y,1.-f.x);
    w*=w;
    w/=max(dot(w,float3(1.)),.0001);
    float4 pigment=0.;
    float3 relief=0.;
    for(int k=0;k<3;k++){
        float2 key=cell+(k==0 ? corner : k==1 ? float2(1,0) : float2(0,1));
        float2 offset=fract(sin(float2(dot(key,float2(41.13,17.71)),dot(key,float2(23.24,61.17))))*43758.54);
        float flip=offset.y<.5 ? -1. : 1.;
        float2 axis=float2(flip,1.), sampleUV=uv*axis+offset;
        pigment+=w[k]*colorMap.sample(rock,sampleUV,gradient2d(dx*axis,dy*axis));
        float3 bump=normalMap.sample(rock,sampleUV,gradient2d(dx*axis,dy*axis)).rgb*2.-1.;
        relief+=w[k]*bump*float3(axis,1.);
    }
    float3 t=normalize(strike-surfaceNormal*dot(strike,surfaceNormal));
    float3 b=cross(surfaceNormal,t);
    float3 stoneNormal=normalize(t*relief.x+b*relief.y+surfaceNormal*max(.05,relief.z));
    float luminance=dot(pigment.rgb,float3(.2126,.7152,.0722));
    float3 stone=mix(float3(luminance),pigment.rgb,.52)*(.81+.14*breakup)*(1.-.18*wetness);
    base=mix(base,stone,amount);
    n=normalize(mix(n,stoneNormal,amount));
    rough=mix(rough,clamp(pigment.a-.16*wetness,.32,1.),amount);
}

float teaRoomWeight(float3 point, float4 minimum, float4 maximum) {
    // Include the interior floor finish and ceiling soffit, stopping before
    // the outer faces of solid walls. Ease through the depth of the jamb.
    if (maximum.w <= 0. || any(point < minimum.xyz - float3(minimum.w,.055,.012))
        || any(point > maximum.xyz + float3(.012,.055,.012))) return 0.;
    return smoothstep(minimum.x-minimum.w,minimum.x+.28,point.x);
}

// Six cosine-weighted opening integrals. Squared normal components smoothly
// interpolate the ambient cube and sum to one for a unit direction.
float openingVisibility(float3 direction, float4 xy, float2 z) {
    float3 lobes = select(float3(xy.y, xy.w, z.y), float3(xy.x, xy.z, z.x), direction >= 0.);
    return dot(direction * direction, lobes);
}

// Intersect the sightline through a pane with its room in metres. +Z goes
// inward, +Y up and +X to the right as seen from the pavement.
float3 apartmentProbeDirection(float2 pane, float3 ray, float3 size) {
    float3 origin=float3(pane,0.);
    float3 boundary=float3(ray.x<0. ? -.5*size.x : .5*size.x,
                           ray.y<0. ? 0. : size.y,size.z);
    float3 travel=abs(boundary-origin)/max(abs(ray),float3(.00001));
    float t=min(travel.x,min(travel.y,travel.z));
    float3 hit=origin+ray*t;
    return hit-float3(0.,1.48,size.z*.49);
}

float3 apartmentLight(float2 pane, float4 room, float3 normal, float3 view,
                      float3 reflection, float dusk, float cloudCover,
                      texturecube_array<float> maps, float footprint) {
    constexpr sampler glass(coord::normalized,filter::linear,mip_filter::linear);
    float3 right=cross(float3(0,1,0),normal);
    float cosine=saturate(dot(view,normal));
    float3 ray=float3(dot(-view,right),-view.y,cosine);
    float3 direction=apartmentProbeDirection(pane,ray,room.xyz);
    uint style=uint(round(room.w));
    float swivel=(float((style>>1u)&7u)-3.5)*.075;
    float2 rotation=normalize(float2(1.,swivel));
    direction.xz=float2(dot(direction.xz,rotation),
                        direction.z*rotation.x-direction.x*rotation.y);
    uint roomIndex=style&1u;
    float3 interior=maps.sample(glass,direction,roomIndex).rgb;
    // Balance the photographed lamp light against the outdoor exposure. Only
    // the occupied evening rooms retain the full warmth of the source.
    bool lit=(style&0x8000u)!=0u;
    float3 adjusted=interior*(roomIndex==0 ? float3(.77,.94,1.40) : float3(.92,.98,1.10));
    float3 day=mix(float3(dot(adjusted,float3(.213,.715,.072))),adjusted,.62);
    float transmission=.31+.08*float((style>>4u)&3u)/3.;
    float3 evening=lit ? interior*float3(.70,.65,.58) : day*.07;
    interior=mix(day*transmission*(1.-.24*cloudCover),evening,dusk);

    // Some homes have a sheer curtain just inside the pane. Its hem and folds
    // move independently of the far wall as the player walks past.
    if(((style>>6u)&3u)!=0u) {
        float2 cloth=pane+ray.xy*.16/max(cosine,.015);
        float side=(style&0x100u)!=0u ? 1. : -1.;
        float edge=room.x*(float((style>>9u)&3u)*.09-.13)
                  + .045*sin(cloth.y*1.8+float(style&7u));
        float width=max(.012,footprint);
        float coverage=smoothstep(edge-width,edge+width,cloth.x*side);
        float pleat=cloth.x*43.+.62*sin(cloth.x*13.+cloth.y*.7)+.34*sin(cloth.y*2.1);
        float folds=.5+.5*cos(pleat);
        folds=mix(folds,.5,smoothstep(.025,.095,footprint));
        float3 fabric=mix(float3(.164,.153,.129),float3(.245,.228,.19),folds);
        fabric*=mix(1.-.18*cloudCover,lit ? .46 : .16,dusk);
        interior=mix(interior,fabric,.85*coverage);
    }
    if(normal.z>.5) {
        // Reflection of the balcony in front of this bay. Its top rail is
        // 1.182 m from the glass and its slab projects a further 0.16 m.
        // Limit the model to the nearby bays at a grazing view.
        float2 outward=float2(ray.x,ray.y)/max(cosine,.015);
        float2 rail=pane+outward*1.182;
        float reach=1.-smoothstep(room.x,room.x*1.5,abs(rail.x));
        float blur=clamp(footprint,.012,.13);
        float railMask=1.-smoothstep(.041,.041+blur,abs(rail.y-.98));
        float parapet=1.-smoothstep(.27,.27+blur,abs(rail.y-.37));
        float slab=smoothstep(room.y-.06,room.y+.05,pane.y+outward.y*1.342);
        float ambient=1.-.55*dusk;
        reflection=mix(reflection,float3(.20,.19,.17)*ambient,reach*max(parapet,slab));
        reflection=mix(reflection,float3(.085,.104,.099)*ambient,reach*railMask);
    }
    float fresnel=.075+.925*pow(1.-cosine,5.);
    return mix(interior,reflection,fresnel);
}

float3 quarterAerialPerspective(float3 rgb,float3 world,constant Uniforms &u) {
    const bool plain=isOrdinaryDistrict();
    // A tree, a streamed slope and the coarse ridge behind it share the same air.
    float highlands=smoothstep(760.,1500.,-u.eye.z);
    float extinction=mix(u.lowlandAir.w,mix(.00063,.00145,u.weather.x),highlands);
    if(u.quality.y>.5) {
        // Distant ridge rays spend less distance inside the low atmospheric
        // layer. Keep storm haze, but retain elevations in a clear-day view.
        float elevated=smoothstep(65.,420.,max(world.y,u.eye.y));
        extinction*=mix(1.,.32,elevated*(1.-.70*u.weather.x));
    }
    if(!plain && u.living.x>0.) {
        float density=aegis::layer_density(float2(u.eye.y,world.y),3.8);
        float bank=noise2((world.xz+u.eye.xz)*.016-u.living.y*float2(.028,.011));
        extinction+=density*(.00042+u.weather.y*(.002+.004*bank))*(1.-highlands);
    }
    if(!plain && u.regionalWindow.z>u.regionalWindow.x) {
        // The lowland profile describes street-level air. A long sight line
        // above the mist traverses much less of the dense boundary layer.
        float density=aegis::layer_density(float2(u.eye.y,world.y),62.);
        float clear=.00022+.00084*density;
        extinction=mix(clear,extinction,u.weather.y*.86);
    }
    if(!plain && u.living.w>0.) extinction*=mix(.58,1.,u.weather.x);
    float fog=1.-exp(-length(world-u.eye.xyz)*extinction);
    float3 air=u.lowlandAir.xyz;
    if(!plain && u.districtStudy.x>0.) air*=mix(float3(1),float3(.095,.16,.23),smoothstep(.64,1.,u.sunlight.w));
    air=mix(air,float3(.295,.34,.367)*(1.-.64*u.sunlight.w),highlands*u.weather.x*.90);
    if(!plain && u.living.w>0.) air*=mix(float3(.8,.95,1.12),float3(1),u.weather.x);
#if MR_LANDSCAPE
    if(!plain && u.living.w>0.) {
        float distanceMetres=length(world-u.eye.xyz);
        // Integrate the dense part of the lowland bank along the sight
        // line, including foreground mist seen against high ridges.
        float3 direction=(world-u.eye.xyz)/max(.01,distanceMetres);
        float2 drift=u.living.y*float2(.002,.0007);
        float2 sampleXZ=u.eye.xz+direction.xz*min(.5*distanceMetres,440.);
        float mist=aegis_land::value(sampleXZ*.003+drift);
        float layer=aegis::layer_density(float2(u.eye.y,world.y),104.);
        float tau=layer*distanceMetres*(.00042+.00083*u.weather.y)*smoothstep(.31,.81,mist);
        // Ragged mist at the foot of the range. Sample the same height band
        // along every viewing ray so a skyline cannot drag fog with the camera.
        float ridge=smoothstep(320.,1550.,distanceMetres);
        if(ridge>0.) {
            float2 probe=u.eye.xz+direction.xz*min(.68*distanceMetres,1850.);
            float altitude=u.eye.y+direction.y*min(.68*distanceMetres,1850.);
            float pocket=aegis_land::value(probe*.0021+drift);
            float veil=1.-smoothstep(24.,193.,abs(altitude-132.-126.*(pocket-.5)));
            tau+=ridge*(.093+.48*veil*pocket+.18*u.weather.y);
        }
        // Keep stratified mist below the higher passes. The previous
        // uniform veil hid cliffs and the valley even in dry weather.
        float transfer=mix(.54,.91,saturate(u.weather.y));
        fog=1.-exp(-transfer*(distanceMetres*extinction+tau));
        float forward=aegis::aerosol_phase(dot(direction,u.sunlight.xyz),.55);
        float3 scattered=float3(.49,.55,.61)+float3(.022,.017,.011)*forward;
        float3 shaft=aegis_land::aerial(scattered,float3(1.,.76,.45),dot(direction,u.sunlight.xyz),
                                          u.weather.y,layer);
        air=mix(air,shaft,.63*(1.-u.sunlight.w));
    }
#endif
    // A completely extinguished summit should converge on the same
    // directional light as the sky, including clear evenings.
    if(u.quality.y>.5 && u.living.w<=0. && fog>.76 && world.y>u.eye.y) {
        float3 ray=normalize(world-u.eye.xyz);
        float cover=mix(.82,1.,smoothstep(.15,.82,u.weather.x))*smoothstep(.76,.995,fog);
        cover*=smoothstep(.0,.038,ray.y)*smoothstep(210.,580.,length(world-u.eye.xyz));
        if(cover>.001) air=mix(air,weatherSky(ray,u.weather,u.sunlight.w,true),cover);
    }
    float3 result=mix(rgb,air,fog);
#if MR_LANDSCAPE
    if(!plain && u.living.w>0.) result=aegis_land::daylight(result,u.sunlight.w);
#endif
    return result;
}

// Three equally weighted linear-comparison taps per axis cover four texels,
// with weights [1-f, 1, 1, f] at fractional position f. Combine adjacent
// pairs using the sampler's bilinear interpolation. The four samples cover
// the original footprint, including clamp-to-edge at the map boundary.
float quarterShadowVisibility(depth2d<float> map, float2 uv, float reference, float2 slope=float2(0.)) {
    constexpr sampler comparison(coord::normalized,address::clamp_to_edge,filter::linear,compare_func::less_equal);
    float2 size=float2(map.get_width(),map.get_height());
    float2 texel=uv*size-.5, grid=floor(texel), f=texel-grid;
    float2 low=2.-f, high=1.+f;
    float2 a=(grid-.5+1./low)/size;
    float2 b=(grid+1.5+f/high)/size;
    return (low.x*low.y*map.sample_compare(comparison,a,reference+dot(a-uv,slope)) +
            high.x*low.y*map.sample_compare(comparison,float2(b.x,a.y),reference+dot(float2(b.x,a.y)-uv,slope)) +
            low.x*high.y*map.sample_compare(comparison,float2(a.x,b.y),reference+dot(float2(a.x,b.y)-uv,slope)) +
            high.x*high.y*map.sample_compare(comparison,b,reference+dot(b-uv,slope)))/9.;
}

// A compact live phone display. Glyphs are analytic so the display stays
// readable without a per-frame texture upload or a private font asset.
float phoneSegment(float2 p, float2 a, float2 b, float aa) {
    float2 delta=b-a;
    float t=clamp(dot(p-a,delta)/dot(delta,delta),0.,1.);
    return 1.-smoothstep(.045-aa,.045+aa,length(p-(a+t*delta)));
}
float phoneDigit(float2 p, int digit, float aa) {
    constexpr uint masks[10]={0x3fu,0x06u,0x5bu,0x4fu,0x66u,0x6du,0x7du,0x07u,0x7fu,0x6fu};
    uint mask=masks[clamp(digit,0,9)];
    float v=0.;
    if(mask&1u)  v=max(v,phoneSegment(p,float2(.16,.93),float2(.84,.93),aa));
    if(mask&2u)  v=max(v,phoneSegment(p,float2(.88,.89),float2(.88,.54),aa));
    if(mask&4u)  v=max(v,phoneSegment(p,float2(.88,.46),float2(.88,.11),aa));
    if(mask&8u)  v=max(v,phoneSegment(p,float2(.16,.07),float2(.84,.07),aa));
    if(mask&16u) v=max(v,phoneSegment(p,float2(.12,.46),float2(.12,.11),aa));
    if(mask&32u) v=max(v,phoneSegment(p,float2(.12,.89),float2(.12,.54),aa));
    if(mask&64u) v=max(v,phoneSegment(p,float2(.16,.50),float2(.84,.50),aa));
    return v;
}
float3 phoneDisplay(float2 uv, float minute, float condition) {
    float3 background=mix(float3(.018,.054,.065),float3(.035,.13,.15),uv.y);
    int value=int(clamp(floor(minute+.5),0.,1439.));
    int hour=value/60, minutes=value%60;
    int digits[4]={hour/10,hour%10,minutes/10,minutes%10};
    float ink=0.;
    float aa=max(.018,length(fwidth(uv))*5.);
    for(int i=0;i<4;i++) {
        float x=.05+float(i)*.20+(i>=2 ? .10 : 0.);
        float2 p=(uv-float2(x,.59))/float2(.15,.18);
        ink=max(ink,phoneDigit(p,digits[i],aa));
    }
    float2 colon=abs(uv-float2(.50,.68));
    float dots=max(1.-smoothstep(.011,.02,length(colon-float2(0,.045))),
                   1.-smoothstep(.011,.02,length(colon+float2(0,.045))));
    ink=max(ink,dots);
    float line=1.-smoothstep(.006,.012,abs(uv.y-.51));
    background+=line*float3(.07,.13,.13);
    float2 c=uv-float2(.5,.30);
    float cloud=max(1.-smoothstep(.068,.082,length(c-float2(-.045,0))),
                    1.-smoothstep(.083,.098,length(c-float2(.025,.015))));
    float sun=1.-smoothstep(.052,.065,length(c-float2(-.035,.02)));
    float drops=0.;
    for(int i=0;i<3;i++) {
        float2 center=float2(-.085+float(i)*.085,-.11);
        drops=max(drops,phoneSegment(c,center+float2(.012,.018),center-float2(.012,.018),.008));
    }
    float cloudy=step(.5,condition);
    float rainy=step(1.5,condition);
    float heavy=step(2.5,condition);
    float3 skyIcon=mix(sun*float3(.65,.48,.15),cloud*float3(.42,.53,.53),cloudy);
    background+=skyIcon+drops*float3(.22,.53,.66)*rainy*(1.+heavy*.35);
    float charge=step(.83,uv.x)*step(.93,uv.y)*step(uv.x,.94)*step(uv.y,.96);
    background+=charge*float3(.55,.70,.63);
    return background+ink*float3(.78,.87,.78);
}

// Local wardrobe atlas layout. The head is one skin tile. The body atlas also
// contains the eyes, teeth and clothing, which retain their own finish.
bool wardrobeSkin(int kind, float2 uv) {
    return kind==47 || (kind==46 &&
        ((uv.x<.75 && uv.y<.375) || (uv.x<.375 && uv.y>=.75)));
}

// The legacy atlas stores an inverted specular level in G with a different
// bias for the face and body. Recover the scalar before the BRDF uses it.
float wardrobeSkinF0(float packed, bool face) {
    float bias=(face ? .57 : .65)+32./255.;
    float specularLevel=saturate((bias-packed)/.32)*.745413;
    constexpr float skinIOR=1.45;
    constexpr float reflection=(skinIOR-1.)/(skinIOR+1.);
    return 2.*specularLevel*reflection*reflection;
}

// A resist-printed cotton repeat anchored to the unposed garment. Offset
// alternate rows and fade the fine brass-colored overprint with distance.
static float3 teaDirection(float3 d) {
    return d*rsqrt(max(dot(d,d),1.e-10));
}

float3 teaCotton(float3 bind, float slot) {
    float2 cloth=float2(bind.x+.71*bind.z,bind.y);
    float2 uv=cloth/float2(.058,.069);
    float aa=clamp(max(fwidth(uv.x),fwidth(uv.y)),.012,.45);
    uv.x+=.5*fmod(floor(uv.y),2.);
    float2 p=fract(uv)-.5;
    float2 leaf=float2(abs(p.x),p.y);
    float2 side=(leaf-float2(.096,-.04));
    float2 petal=float2(side.x+side.y*.68,side.y-side.x*.68);
    float blossom=min(length(petal*float2(1.,.45)),length((p-float2(0,.124))*float2(1.,.55)));
    float ink=1.-smoothstep(.058-.5*aa,.058+.5*aa,blossom);
    float stem=1.-smoothstep(.011,.011+aa,max(abs(p.x),abs(p.y+.11)-.14));
    float seed=1.-smoothstep(.035,.035+aa,length(p+float2(0,.245)));
    float fade=1.-smoothstep(.12,.42,aa);
    float3 indigo=float3(.021,.131,.156);
    float3 dye=mix(indigo,float3(.61,.32,.116),fade*(.84*max(ink,stem)));
    dye=mix(dye,float3(.91,.73,.38),seed*fade);
    float hem=.816+.152*smoothstep(.132,.175,abs(bind.x))+.016*pow(abs(bind.x)/.23,2.);
    float trim=slot==1. ? 1. : 1.-smoothstep(.022,.030,abs(bind.y-hem));
    float y=bind.y-hem;
    float piping=1.-smoothstep(.0015,.0015+max(fwidth(y),.0001),min(abs(y-.005),abs(y-.018)));
    return mix(dye,mix(float3(.25,.048,.022),float3(.84,.54,.18),piping),trim);
}

// Removing all discard sites lets opaque tiles resolve visibility before lighting.
constant int fixedFinish [[function_constant(4)]];
#if !MR_LANDSCAPE
// Integrate a cosine-weighted sky over four 90-degree sectors at each
// height. All directions read the same metre grid and field boundaries.
// Each output layer packs +x, +z, -x and -z into RGBA.
kernel void bakeCitySky(device const uchar *height [[buffer(0)]],
                        texture2d<float,access::write> field [[texture(0)]],
                        uint2 tid [[thread_position_in_grid]]) {
    if(any(tid>=512u)) return;
    float4 opening[4];
    constexpr float2 cone[4]={float2(.83147,-.55557),float2(.98079,-.19509),
                               float2(.98079,.19509),float2(.83147,.55557)};
    constexpr float reach[10]={1.,2.,3.,4.,6.,9.,13.,18.,25.,34.};
    for(int sector=0;sector<4;++sector) {
        float4 sum=0.;
        for(int ray=0;ray<4;++ray) {
            float2 dir=cone[ray];
            if((sector&1)!=0) dir=float2(-dir.y,dir.x);
            if(sector>=2) dir=-dir;
            float4 slope=0.;
            for(int step=0;step<10;++step) {
                float d=reach[step];
                int2 p=int2(tid)+int2(round(dir*d));
                if(any(p<0)||any(p>=512)) break;
                float top=float(height[p.y*512+p.x])*.125;
                slope=max(slope,(top-float4(.12,4.,8.,12.))/d);
            }
            sum+=1./(1.+slope*slope);
        }
        opening[sector]=.25*sum;
    }
    for(int i=0;i<4;++i) {
        field.write(float4(opening[0][i],opening[1][i],opening[2][i],opening[3][i]),tid+uint2(0,i*512));
    }
}

inline float citySkyVisibility(texture2d<float> field,float3 p,float3 n) {
    constexpr sampler sky(coord::normalized,address::clamp_to_edge,filter::linear);
    float2 xy=(p.xz+.82*n.xz)/512.+.5;
    float h=clamp(p.y*.25,0.,3.);
    float y=floor(h);
    float4 a=field.sample(sky,float2(xy.x,(xy.y+y)*.25),level(0));
    float4 b=field.sample(sky,float2(xy.x,(xy.y+min(3.,y+1.))*.25),level(0));
    float4 weight=max(float4(n.x,n.z,-n.x,-n.z),0.)+max(n.y,.024)*.43;
    float visibility=dot(mix(a,b,h-y),weight)/dot(weight,float4(1.));
    float edge=max(smoothstep(215.,250.,max(abs(p.x),abs(p.z))),smoothstep(11.,18.,p.y));
    return mix(visibility,1.,edge);
}
#endif

constant bool surfaceCutouts [[function_constant(0)]];
constant bool maskedHorizon [[function_constant(6)]];
constant bool outsideTeaRoom [[function_constant(7)]];
constant bool surfaceStudy [[function_constant(3)]];
constant bool fiberLighting [[function_constant(2)]];
constant bool marketLighting [[function_constant(1)]];
// One UV footprint for all three square garment maps. Evaluate before any
// tangent-frame rejection. Four symmetric taps preserve up to 4:1 anisotropy
// without implicit mip selection or a discontinuity when the major axis flips.
struct FabricFootprint { float2 axis; float mip; };
inline FabricFootprint fabricFootprint(float2 dx,float2 dy,float edge) {
    float xx=dx.x*dx.x+dy.x*dy.x, yy=dx.y*dx.y+dy.y*dy.y;
    float xy=dx.x*dx.y+dy.x*dy.y;
    float disc=length(float2(xx-yy,2.*xy));
    float major=.5*(xx+yy+disc);
    float minor=max(.5*(xx+yy-disc),major/16.);
    float width=max(minor,1./(edge*edge));
    float2 v=xx>=yy ? float2(major-yy,xy) : float2(xy,major-xx);
    float2 axis=v*sqrt(max(0.,major-width)/max(dot(v,v),1.e-22));
    return FabricFootprint{axis,.5*log2(width*edge*edge)};
}
inline float4 fabricSample(texture2d<float> map,float2 uv,FabricFootprint f) {
    constexpr sampler s(coord::normalized,address::repeat,filter::linear,mip_filter::linear);
    float2 d=f.axis*.125;
    float4 inner=map.sample(s,uv-d,level(f.mip))+map.sample(s,uv+d,level(f.mip));
    float4 outer=map.sample(s,uv-3.*d,level(f.mip))+map.sample(s,uv+3.*d,level(f.mip));
    return (inner+outer)*.25;
}

fragment half4 quarterSurface(VertexOut i [[stage_in]],constant Uniforms &u [[buffer(1)]],
                             texture2d<float> albedo [[texture(0)]], depth2d<float> shadow [[texture(1)]],
                             texture2d<float> roughMap [[texture(2)]], texture2d<float> complexion [[texture(3)]],
                             texture2d<float> road [[texture(4)]],
                             texture2d<float, access::read> contact [[texture(5)]],
                             texture2d<float> lime [[texture(6)]],
                             texture2d<float> asphaltNormal [[texture(7)]],
                             texture2d<float> terrainNormal [[texture(8)]],
                             texture2d<float> rockNormal [[texture(9)]],
                             texture2d<float> cliffColor [[texture(10)]],
                             texture2d<float> cliffNormal [[texture(11)]],
                             texture3d<float> openingXY [[texture(12)]],
                             texture3d<float> openingZ [[texture(13)]],
                             texturecube_array<float> apartmentRooms [[texture(14)]],
                             texture2d<half> skyLight [[texture(15)]],
                             texture2d<float> castNormal [[texture(16)]],
                             texture2d<float> castRoughness [[texture(17)]],
                             texture2d<float> skinDetail [[texture(18)]],
                             texture2d<float> bedroomDetail [[texture(19)]],
                             texture2d<float> paving [[texture(20)]],
                             texture2d<float> mineralMap [[texture(21)]],
                             texture2d<float> roofField [[texture(22)]],
#if MR_LANDSCAPE
                             texture2d<float> arcadeFlagstone [[texture(23)]],
                             texture2d<float> arcadeJoints [[texture(24)]],
                             texture2d<float> arcadePaint [[texture(25)]],
                             texture2d<float> arcadeChips [[texture(26)]],
#endif
                             constant RouteFace *faces [[buffer(2)]]) {
    constexpr sampler tile(coord::normalized,address::repeat,filter::linear,mip_filter::linear);
    const bool plain=isOrdinaryDistrict();
    float3 normal=i.normal;
    if(u.surface.z==94. && dot(normal,normal)<1e-8) normal=float3(0,1,0);
    float3 n=normalize(normal),v=normalize(u.eye.xyz-i.world);
    float3 geometricNormal=n;
    // Obtain footprint before cutouts and surface-dependent control flow.
    float3 pixelX=dfdx(i.world), pixelY=dfdy(i.world);
    // Project the local receiver plane into shadow coordinates before
    // cutouts. A single reference depth stripes flat ground at low sun.
    float3 lp=i.light.xyz/i.light.w*float3(.5,-.5,1.);
    float3 lx=dfdx(lp), ly=dfdy(lp);
    float detLight=lx.x*ly.y-lx.y*ly.x;
    float2 slopeLight=float2(0.);
    if(u.quality.y>.5 && abs(detLight)>1.e-12 && abs(geometricNormal.y)>.95) {
        slopeLight=float2(lx.z*ly.y-ly.z*lx.y,ly.z*lx.x-lx.z*ly.x)/detLight;
        slopeLight=clamp(slopeLight,-4.,4.);
    }
#if MR_LANDSCAPE
    float2 texX=dfdx(i.uv), texY=dfdy(i.uv);
    // The atlas lower corner is (-3000,-3000) metres, using one 4 m roof texel.
    constexpr float4 roofUV=float4(.5,.75,1./6000.,1./4000.);
    constexpr float2 roofY=float2(-8.,255.);
    bool arcadeMaps=arcadeFlagstone.get_width()==1024 && arcadeJoints.get_width()==512
                 && arcadePaint.get_width()==1024 && arcadeChips.get_width()==512;
    bool hasRoofs=roofField.get_width()==1500 && roofField.get_height()==1000;
#endif
    const bool outdoor=is_function_constant_defined(outsideTeaRoom) ? outsideTeaRoom : false;
    float teaWeight = outdoor ? 0. : teaRoomWeight(i.world,u.teaMinimum,u.teaMaximum);
    float studyRoom = !plain && u.teaStudy.x > .5 ? teaWeight : 0.;
    float3 sun=u.sunlight.xyz, h=normalize(sun+v);
    float3 base=i.color.xyz;
    int kind=is_function_constant_defined(fixedFinish) ? fixedFinish : int(u.surface.z);
    bool serviceFloor=kind==11 && geometricNormal.y>.9 && teaWeight>0.
                   && (studyRoom>0. || u.quality.w>.5);
    if(u.refinement.y==10. && kind==47) base=1.;
    bool portrait=u.refinement.y==13. && kind==40;
    bool tiedHair=u.refinement.y==13. && kind==38;
    if(portrait || tiedHair) base=u.color.rgb;
    if(u.refinement.y==13. && kind==0 && u.refinement.z==8.) {
        // Lean the hairs along the arch, keeping the pattern anchored
        // to each fitted ribbon. Filter fine fibres before they alias.
        float along=saturate(i.uv.x), across=i.uv.y-.5;
        float tail=smoothstep(.52,1.,along);
        float wave=28.*along-across*(.42+2.2*along)+.29*sin(19.*along);
        float feather=1.-smoothstep(.14,.53,fwidth(wave));
        float fibers=sin(6.283185*wave+sin(wave*1.26))*feather;
        float edge=smoothstep(.05,.51,abs(across)*(1.+.62*tail)+.076*fibers);
        float end=max(1.-smoothstep(.0,.17,along),smoothstep(.67,1.,along));
        float3 skin=u.refinement.w==2. ? float3(.147,.057,.033) : float3(.229,.108,.066);
        float coverage=saturate((1.-.93*edge)*(1.-.95*end)+.12*fibers*(1.-end));
        base=mix(skin,base*.34,coverage)*(1.+.24*fibers*coverage);
    }
    // The solid pipeline is reserved for masonry, glazed tile, shop floors
    // and paving. Keep opaque shaders independent of rig and water work.
    if(surfaceCutouts && kind==75) {
        // A thin, irregular damp patch darkens the floor and catches a soft
        // grazing reflection. The shape is fixed in the patch's local UVs.
        float2 p=i.uv;
        float edge=length(p)+.075*(noise2(p*5.+4.)-.5)+.035*sin(p.x*12.+p.y*7.);
        float coverage=1.-smoothstep(.70,1.0,edge);
        float grazing=pow(1.-saturate(dot(n,v)),3.);
        float3 reflection=mix(base,float3(.48,.49,.46),.32*grazing);
        return half4(half3(reflection),half(u.surface.w*coverage));
    }
    if(kind==43) return half4(half3(phoneDisplay(i.uv,u.phonePose.z,u.phonePose.w)),1.);
    if(surfaceCutouts && (kind==49)) {
        // Quiet, original landscape program on the living-room display.
        float2 p=(i.world.xy-float2(46.98,.83))/float2(1.84,1.);
        float ridge=.38+.08*sin(p.x*8.)+.036*cos(p.x*21.);
        float cloudBank=smoothstep(.52,.70,cloud(float2(p.x*4.+u.phase.x*.025,p.y*8.)));
        float3 sky=mix(float3(.27,.50,.72),float3(.74,.83,.88),.55*cloudBank);
        float3 hills=mix(float3(.055,.14,.12),float3(.23,.39,.30),smoothstep(.1,.43,p.y));
        return half4(half3(mix(hills,sky,smoothstep(ridge-.006,ridge+.006,p.y))),1.);
    }
    if(surfaceCutouts && (kind==50)) {
        bool bowl=abs(geometricNormal.y)>.7;
        float band=bowl ? distance(i.world.xz,float2(57.18,6.30))*88. : i.world.y*33.;
        float phase=band+u.phase.x*(bowl ? -23. : 43.);
        float glint=.5+.5*sin(phase);
        float density=(!bowl && i.world.x>58.) ? .12+.75*glint*glint : .38+.62*glint;
        return half4(half3(base*(.72+.28*glint)),half(u.surface.w*density));
    }
    bool inBedroom = !plain && u.bungalowLighting.x>=0. && i.world.x>=41.19 && i.world.x<=48.71
                  && i.world.z>=.095 && i.world.z<=7.81 && i.world.y<=3.01;
    if(surfaceCutouts && kind==95) {
        // Keep a soft crown even when the outer sprays reach the last mip.
        float4 leaf=albedo.sample(tile,i.uv);
        float2 edge=i.uv*2.-1.;
        if(leaf.a<.44+.40*smoothstep(.75,1.39,dot(edge,edge))) discard_fragment();
        float sky=.61+.24*n.y;
        float forward=powr(saturate(dot(-sun,v)),4.);
        float direct=.76*saturate(dot(n,sun))+.49*saturate(dot(-n,sun))*(.41+forward);
        float3 light=sky*float3(.88,.98,1.12)+direct*float3(1.21,1.,.64)*(1.-.86*u.weather.x);
        light*=mix(1.,.17,u.sunlight.w)*mix(1.,.76,u.weather.z);
        return half4(half3(quarterAerialPerspective(leaf.rgb*base*light,i.world,u)),1.);
    }
    if(surfaceCutouts && (kind==58 || kind==62 || kind==82)) {
        float4 leaf=albedo.sample(tile,i.uv);
        if(surfaceCutouts && leaf.a<.43) discard_fragment();
        // Leaf sprays sit outside the bedroom. An overcast sky illuminates
        // both sides of a thin leaf while the underside stays slightly cooler.
        float exposure=mix(1.,.36,u.sunlight.w)*mix(1.,.80,u.weather.x);
        return half4(half3(quarterAerialPerspective(leaf.rgb*base*exposure,i.world,u)),1.);
    }
    bool region=!plain && u.regionalWindow.z>u.regionalWindow.x;
    bool enhanced=!plain && u.living.w>0.;
    bool market=!plain && u.living.w>2. && abs(i.world.x-1184.)<58. && abs(i.world.z-288.)<21.;
    bool showcase=marketLighting && market && u.shopFloors.z>0.;
    bool silk=i.world.x<1172.5;
    float3 room=i.world-float3(silk?1167.:1178.,silk?u.shopFloors.x:u.shopFloors.y,279.);
    bool inShop=showcase && abs(room.x)<4.81 && room.z<0. && room.z> -7.72 && room.y<3.06;
    if(surfaceCutouts && inShop && (kind==28 || kind==32)) discard_fragment();
    float standing=0.;
#if MR_DISTRICT_DETAIL
    float yardFilm=0.;
#endif
    float whitewater=0., hullShadow=0.;
#if MR_LANDSCAPE
    bool farCrown=region && kind==28 && i.uv.x>500.;
    if(surfaceCutouts && farCrown) {
        float2 root=round(i.uv-float2(4000.,0.));
        if(all(root>=u.regionalWindow.xy) && all(root<u.regionalWindow.zw)) discard_fragment();
        // Stable thinning of distant decorative crowns only, never resident trees.
        if(u.quality.x>=2. && fract(dot(root,float2(.1327,.3743)))<.25*smoothstep(1200.,1900.,distance(root,u.eye.xz)))
            discard_fragment();
        // Far crowns carry a shading weight, independent of material opacity.
        float crown=saturate(i.color.w);
        float canopy=aegis_land::terrain_signal(i.world.xz*.74+i.world.y*.52,
                                               length(abs(pixelX)+abs(pixelY)));
        base*=mix(.52,1.26,crown)*(.58+.84*canopy);
        base=aegis_land::leaf_cluster(base,n,sun,i.world,length(abs(pixelX)+abs(pixelY)),u.weather.z);
        kind=5;
    }
#endif
    // No fragment discard on already clipped standard terrain. This allows
    // hidden surface removal without changing the soil or water shading.
    const bool clipped=is_function_constant_defined(maskedHorizon) ? maskedHorizon : false;
    if(surfaceCutouts && !clipped && kind==28
#if MR_LANDSCAPE
        && i.uv.x<1.5
#endif
    ) {
        if(region) {
            if(all(i.world.xz>=u.regionalWindow.xy) && all(i.world.xz<u.regionalWindow.zw)) discard_fragment();
        } else if(u.terrainWindow.z>u.terrainWindow.x) {
            // The standard terrain and the resident grid share a ten-metre rim.
            if(all(i.world.xz>=u.terrainWindow.xy) && all(i.world.xz<u.terrainWindow.zw)) discard_fragment();
        } else if(distance(i.world.xz,u.eye.xz)<385.) discard_fragment();
    }
    if(kind==28 && u.quality.y>.5) {
        // Broad rock bands and vegetation on the horizon. The underlying
        // terrain geometry, collision, and streamed edge remain unchanged.
        float2 strata=i.world.xz*.022+float2(.018,-.013)*i.world.y;
        float mineral=noise2(strata);
        float exposure=smoothstep(.20,.66,1.-geometricNormal.y);
        float3 soil=mix(float3(.11,.19,.085),float3(.285,.24,.16),mineral);
        float3 rock=mix(float3(.16,.145,.13),float3(.40,.35,.30),mineral);
        // The standard horizon shares its rim with the resident terrain.
        float fade=u.terrainWindow.z>u.terrainWindow.x ?
            smoothstep(460.,1050.,length(i.world.xz-u.eye.xz)) : 1.;
        base=mix(base,mix(soil,rock,exposure),.42*fade);
    }
    bool optical=kind==83 && u.refinement.y==12.;
    if(kind==83 && !optical) base=albedo.sample(tile,i.uv).rgb*base;
    // Distant water shares the terrain draw for sector masking. Shade
    // it through the near water path after clipping the resident window.
    if((region || u.terrainWindow.z>u.terrainWindow.x) && kind==28 && i.uv.x<0.) kind=30;
    float rough=u.surface.x, metal=u.surface.y, alpha=u.surface.w;
    if(optical) {
        // The eye chart is centred on the measured pupil. Keep the iris
        // map clamped at the limbal ring and shade the sclera under the lid.
        if(i.color.w<.5) {
            float r=length(i.uv);
            float rim=max(.035,min(.20,fwidth(r)*.85));
            float3 pigment=albedo.sample(tile,clamp(.5+.5*i.uv,.002,.998)).rgb;
            // Keep the limbal shadow attached to the moving iris. Fade it
            // when the dark rim would be narrower than a screen pixel.
            float limbus=(1.-smoothstep(.025,.14,abs(r-.87)))*(1.-smoothstep(.06,.19,rim));
            pigment*=1.-.32*limbus;
            // The corners and the shadow of the upper lid stay attached
            // to the aperture during a glance, independent of iris UVs.
            float corner=smoothstep(.36,.86,abs(i.color.y));
            float inner=1.-smoothstep(-.83,-.48,i.color.y);
            float3 white=mix(float3(.46,.415,.37),float3(.34,.264,.228),corner);
            white*=1.-inner*float3(.02,.19,.16);
            // Follow the actual lid margins without moving the iris UV.
            float blink=saturate(u.skeletal.w);
            float lower=blink*u.refinement.z;
            float upper=lower+1.-blink;
            // The fitted lid triangles can cross the curved cornea between
            // vertices. Never shade the globe outside the current aperture.
            if(blink>0. && (i.color.x<=lower || i.color.x>=upper || blink>=1.))
                discard_fragment();
            float occlusion=(.66+.34*smoothstep(.0,.20,i.color.x-lower))
                           *(.35+.65*smoothstep(.02,.61,upper-i.color.x));
            base=mix(pigment,white,smoothstep(.97-rim,.97+rim,r))*occlusion;
            rough=.19;
        } else if(i.color.w<1.5) {
            float accent=i.uv.y>.0 ? .18 : .49;
            float3 lidTone=u.refinement.w==2. ? float3(.119,.046,.032) : float3(.229,.094,.062);
            base=lidTone*mix(accent,1.,smoothstep(.0,.42,i.uv.x));
            rough=.54;
        } else if(i.color.w<2.5) {
            base=float3(.046,.022,.014);
            rough=.52;
        } else if(i.color.w>3.5) {
            // Fade unresolved fibres into the eyelid. The thicker continuous
            // margin above remains independent of the projected lash width.
            float width=1./max(.25,length(float2(dfdx(i.color.y),dfdy(i.color.y))));
            // A fractional-pixel tip should not read as a black dot in the sky light.
            float coverage=smoothstep(.12,1.08,width)*mix(.86,.28,saturate(i.color.z));
            float3 lid=u.refinement.w==2. ? float3(.093,.036,.025) : float3(.188,.079,.054);
            base=mix(lid,float3(.018,.009,.006),coverage);
            rough=.65;
        } else {
            base=u.refinement.w==2. ? float3(.174,.061,.045) : float3(.29,.116,.078);
            rough=.23;
        }
    }
    bool layeredCast=kind==94 && i.color.w>=0.;
    if(surfaceCutouts && (kind==94)) {
        float cloth=layeredCast ? saturate(i.color.w) : smoothstep(.63,.8,i.uv.x);
        float wet=cloth*saturate(u.weather.z);
        rough=clamp(i.uv.x-.14*wet,.13,.95);
        base*=1.-.18*wet;
    }
    float dielectricF0=layeredCast ? mix(.04,.028,saturate(i.uv.y)) : .04;
    float eyeOpening=0.;
    float2 eyeOffset=0.;
    bool skinMaterial=kind==40 || wardrobeSkin(kind,i.uv) || (kind>=70 && kind<=73);
    // Explicit material slots distinguish the new fitted textile, leather
    // and skin without changing legacy cast or authored interior studies.
    bool fittedSurface=u.skeletal.x>1.5 && u.quality.y>.5;
    bool fittedTextile=fittedSurface && kind==45 && u.textile.x>0.;
    bool fittedLeather=fittedSurface && kind==45 && u.refinement.z==5.;
    bool fittedSkin=fittedSurface && kind==40;
    if(surfaceCutouts && (kind>=70 && kind<=74)) {
        // Packed source color and bump maps, sampled on stable UVs.
        constexpr sampler skinMap(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear,max_anisotropy(4));
        float4 mapped=albedo.sample(skinMap,i.uv);
        base=mapped.rgb*u.color.rgb;
        rough=kind==74 ? .39 : clamp(.59+(mapped.a-.5)*.10,.48,.70);
        dielectricF0=kind==74 ? .04 : .028;
        float detailFade=1.-smoothstep(.35,1.15,max(length(dfdx(i.uv*1300.)),length(dfdy(i.uv*1300.))));
        float pores=noise2(i.uv*1300.)-.5;
        if(kind!=74) {
            base*=1.+.045*pores*detailFade;
            rough=clamp(rough+.035*pores*detailFade,.48,.72);
        }
        float3 dx=dfdx(i.world), dy=dfdy(i.world);
        float3 a=cross(dy,n), b=cross(n,dx);
        float determinant=dot(dx,a);
        if(abs(determinant)>1.e-9) {
            float3 slope=(a*dfdx(mapped.a)+b*dfdy(mapped.a))/determinant;
            float lengthSlope=length(slope);
            if(lengthSlope>1.e-6) n=normalize(n-min(.10,lengthSlope*.0012)*slope/lengthSlope);
        }
    } else if(surfaceCutouts && ((kind>=64 && kind<=68) || (kind>=84 && kind<=86))) {
        // Garment colorways share the authored cut and vary in surface response.
        float lightness=dot(i.color.xyz,float3(.2126,.7152,.0722));
        base=u.color.rgb*(.58+.42*lightness);
        float2 uv=i.uv;
        float rib=sin(uv.x*410.);
        float twill=sin((uv.x+uv.y*.65)*310.);
        float fade=1.-smoothstep(.2,.8,max(fwidth(uv.x*410.),fwidth(uv.y*410.)));
        if(kind==64) { rough=.9; base*=.98+.025*noise2(uv*180.)*fade; }
        if(kind==65) { rough=.77; base*=1.+.10*rib*fade; }
        if(kind==66) { rough=.83; base*=1.+.08*rib*twill*fade; }
        if(kind==67) { rough=.28; base*=1.+.05*twill*fade; }
        if(kind==68) { rough=.87; base*=1.+.10*twill*fade; }
        if(kind==84) { rough=.91; base*=.96+.07*noise2(uv*90.)+.035*rib*fade; }
        if(kind==85) { rough=.74; base*=.99+.025*sin(uv.y*300.)*fade; }
        if(kind==86) {
            float2 check=smoothstep(float2(.38),float2(.62),fract(uv*18.));
            float pattern=(check.x+check.y)*.5;
            base*=mix(.72,1.10,pattern);
            rough=.88;
        }
        float damp=saturate(u.castClimate.z);
        base*=mix(1.,.60,damp);
        rough=mix(rough,.36,damp);
    } else if(surfaceCutouts && (kind==33)) {
        constexpr sampler rock(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear,max_anisotropy(4));
        float4 scan=albedo.sample(rock,i.uv);
        base=u.color.rgb*scan.rgb*(1.-.20*u.weather.z);
        rough=clamp(rough*scan.a-.16*u.weather.z,.25,1.);
        float3 detail=rockNormal.sample(rock,i.uv).xyz*2.-1.;
        float3 t=normalize(i.color.xyz-n*dot(i.color.xyz,n));
        float3 b=cross(n,t)*i.color.w;
        n=normalize(t*detail.x+b*detail.y+n*detail.z);
    } else if(surfaceCutouts && (kind==80)) {
        constexpr sampler turf(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
        float2 uv=i.world.xz/2.51;
        float4 grass=albedo.sample(turf,uv);
        float4 relief=castNormal.sample(turf,uv);
        float variation=noise2(i.world.xz*.27)+.33*noise2(i.world.xz*.68);
        base*=grass.rgb*(.80+.27*variation)*mix(.83,1.,grass.a);
        float wet=saturate(u.weather.z);
        rough=mix(clamp(relief.a,.6,1.),.54,wet);
        float3 tuft=relief.rgb*2.-1.;
        n=normalize(n+float3(tuft.x,0.,-tuft.y)*.48);
        base*=1.-.18*wet;
    } else if(surfaceCutouts && (kind==81)) {
        // Sandblasted limestone has inset, staggered slab joints and a low sheen in rain.
        float2 coord=i.world.xz;
        float row=floor(coord.y/.73);
        float2 tilePos=float2(coord.x/1.09+.5*fmod(row,2.),coord.y/.73);
        float2 edge=(.5-abs(fract(tilePos)-.5))*float2(1.09,.73);
        float aa=clamp(length(fwidth(coord))*.45,.001,.035);
        float joint=1.-smoothstep(.003-aa,.009+aa,min(edge.x,edge.y));
        float grit=lime.sample(tile,coord*.93).r;
        float stain=noise2(coord*.82);
        base*=mix(.90,1.06,hash2(floor(tilePos)))*(.77+.29*grit+.13*stain);
        base=mix(base,base*.28,joint);
        rough=mix(.84,.47,u.weather.z);
    } else if(surfaceCutouts && (kind==32)) {
        // Weathered grass and reed beds between Varsha and Sagar.
        if(u.quality.y>.5 && i.world.x>284. && i.world.x<2050. && i.world.z> -190. && i.world.z<433.) {
            float2 p=i.world.xz;
            float area=smoothstep(284.,380.,p.x)*(1.-smoothstep(1900.,2050.,p.x))
                      *smoothstep(-190.,-80.,p.y)*(1.-smoothstep(350.,433.,p.y));
            float footprint=length(abs(pixelX.xz)+abs(pixelY.xz));
            float wet=area*(1.-saturate(i.uv.x))*smoothstep(.55,.93,n.y);
            float growth=noise2(p*.7+noise2(p*.14));
            float reed=noise2(float2(p.x*.94+p.y*.36,p.y*.94-p.x*.36)*float2(8.,18.));
            float blades=(reed-.5)*(1.-smoothstep(.025,.13,footprint));
            float grass=(growth-.5)*(1.-smoothstep(.27,1.5,footprint));
            base*=1.+wet*(grass*float3(.79,.48,.24)+blades*.81);
            n=normalize(n+wet*float3(blades*.36,0.,grass*.23));
        }
        // The existing game turf is a 2.51 m sample. Preserve regional
        // biomes, soil, snow and stone. Reuse its microrelief and colour
        // variation at walking distance without a second texture upload.
        if(u.quality.w>.5 && castRoughness.get_width()==1024 && castNormal.get_width()==1024) {
            float2 p=i.world.xz;
            float footprint=length(abs(pixelX.xz)+abs(pixelY.xz));
            float nearField=(1.-smoothstep(.04,.37,footprint))*smoothstep(.68,.94,n.y)
                             *(1.-saturate(max(i.uv.x,i.uv.y)));
            if(nearField>.001) {
                constexpr sampler turf(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
                float2 st=p/2.51;
                float4 fibers=castRoughness.sample(turf,st,gradient2d(pixelX.xz/2.51,pixelY.xz/2.51));
                float4 relief=castNormal.sample(turf,st,gradient2d(pixelX.xz/2.51,pixelY.xz/2.51));
                float3 relative=clamp(fibers.rgb/float3(.158,.119,.049),.42,1.85);
                float tide=noise2(p*.12+float2(.27,4.37));
                float damp=u.weather.z*(.48+.52*tide);
                float detail=nearField*(.65+.3*tide);
                base*=mix(float3(1.),relative*(.67+.40*fibers.a)*(.88-.34*damp),detail);
                rough=mix(rough,mix(relief.a,.57,damp),detail);
                n=normalize(n+float3(relief.x-.5,0.,.5-relief.y)*detail*1.14);
            }
        }
        regionalRock(base,n,rough,i.world,i.uv,u.weather.z,albedo,terrainNormal);
        exposedBedrock(base,n,rough,geometricNormal,i.world,i.uv.y,u.weather.z,u.bedrock,cliffColor,cliffNormal);
    } else if(surfaceCutouts && (kind==29)) {
        // Four-metre pour bays with worn joints and coarse exposed aggregate.
        float2 bay=i.world.xz/float2(4.,6.);
        float2 edges=(.5-abs(fract(bay)-.5))*float2(4.,6.);
        float2 footprint=abs(pixelX.xz)+abs(pixelY.xz);
        float aa=max(.001,length(footprint)*.55);
        float across=quayStripCoverage(edges.x,.012,max(.008,footprint.x));
        float along=quayStripCoverage(edges.y,.012,max(.008,footprint.y));
        float joint=across+along-across*along;
        float grit=lime.sample(tile,i.world.xz*.4).r;
        if(u.quality.w>.5) {
            // Rotate the existing aggregate map off the slab axes and use
            // explicit footprint derivatives for long views along the pier.
            float2x2 axes=float2x2(float2(.276,.117),float2(-.117,.276));
            float2 uv=axes*(i.world.xz-float2(2170.,410.));
            constexpr sampler grain(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
            float3 stone=asphaltNormal.sample(grain,uv,gradient2d(axes*pixelX.xz,axes*pixelY.xz)).rgb*2.-1.;
            float2 slope=transpose(axes)*stone.xy;
            n=normalize(n+float3(slope.x,0.,slope.y)*(.91-.45*u.weather.z));
            float mottle=noise2(uv*2.3)+.57*noise2(uv*9.);
            grit=.22+.33*mottle+.19*stone.x;
        }
        float stain=noise2(i.world.xz*.29);
        float panel=.90+.15*hash2(floor(bay));
        float tyrePair=abs(abs(i.world.x-2175.+.26*sin(i.world.z*.096))-.83);
        float tracks=(1.-smoothstep(.08,.30,tyrePair))*(.3+.7*stain);
        base*=panel*(.61+.50*grit+.24*stain)*(1.-.32*joint)*(1.-.3*tracks);
        base*=1.-.26*u.weather.z;
        rough=mix(.86,.36+.18*stain,u.weather.z);
        // Worn cargo lane across the berth. Keep aggregate and worn paint
        // fixed to the pour bays and filter out detail smaller than a pixel.
        float resolved=1.-smoothstep(.025,.17,aa);
        if(resolved>0.) {
            float2 q=i.world.xz-float2(2144.,383.);
            // Unresolved sand converges to its mean instead of black.
            float sand=.5;
            if(aa<.046) sand=mix(noise2(q*13.6),.5,smoothstep(.009,.046,aa));
            float salt=noise2(q*1.63+stain*2.);
            float spall=smoothstep(.53,.77,.46*stain+.54*salt+.14*(sand-.5));
            float edge=1.-smoothstep(.018,.18+aa,min(edges.x,edges.y));
            base*=1.+resolved*(.23*(sand-.5)+.24*(salt-.5)-.29*spall-.16*edge);
            // Shallow water lingers in the broken edges of the pour bays.
            // Use the same aggregate and footprint for colour and roughness.
            float damp=resolved*saturate(u.weather.z)*edge*smoothstep(.22,.66,salt+.18*spall);
            base*=1.-.18*damp;
            rough=mix(rough,.23+.08*sand,damp);
            // A pale tide mark borders drying joints, disappearing when wet.
            float mineral=edge*(1.-edge)*resolved*spall*(1.-saturate(u.weather.z));
            base+=float3(.052,.049,.041)*mineral;
            float stripe=abs(abs(q.y)-1.75);
            float ink=quayStripCoverage(stripe,.052,max(.018,footprint.y));
            float endFade=1.-smoothstep(11.,11.1+aa,abs(q.x-8.));
            float paint=resolved*endFade*ink*smoothstep(.22,.63,.6*salt+.4*sand);
            base=mix(base,float3(.59,.36,.085)*(1.-.33*u.weather.z),paint*.86);
            rough=mix(rough,.64-.28*u.weather.z,paint);
        }
    } else if(surfaceCutouts && (kind==30)) {
        // Short harbour chop over slower swells. Attenuate the short wavelengths
        // at distance and reflect the same dusk/cloud sky seen above the quay.
        float2 p=i.world.xz;
        float t=u.weather.w;
        float visible=1.-smoothstep(.14,1.2,length(abs(pixelX.xz)+abs(pixelY.xz)));
        float s=sin(dot(p,float2(.44,.79))+t*.82);
        float chop=cos(dot(p,float2(2.1,-1.35))+t*1.55+1.2*s)*visible;
        if(region) {
            float band=noise2(p*.17+t*.07);
            float gust=noise2(p*.43-t*.11);
            s=sin(dot(p,float2(.44,.79))+t*.82+band*6.)*.54
                +sin(dot(p,float2(-.72,.33))-t*.61+gust*4.)*.35;
            chop=visible*(gust-.5)*2.4;
            base=mix(float3(.033,.135,.149),float3(.058,.216,.218),noise2(p*.005))
                *mix(.69,1.19,band);
        }
        float nearby=1.-smoothstep(24.,180.,distance(i.world.xz,u.eye.xz));
        n=normalize(float3((.045*s+.03*chop)*nearby,1.,(.079*s-.027*chop)*nearby));
        if(enhanced) {
            float river=1.-smoothstep(100.,490.,p.y);
            // Advect the two fields independently. A spatially varying
            // velocity times session time compresses ripples without bound.
            float2 flow=p-float2(.09,.19)*u.living.y;
            float2 current=p-float2(.09,1.7)*u.living.y;
            float pixel=length(abs(pixelX.xz)+abs(pixelY.xz));
            float2 swell=flow;
#if MR_LANDSCAPE
            // Bend the wave fronts over long fetches. Shoreline depth
            // and foam still use the original world coordinates.
            swell+=float2(aegis_land::value(flow*.074),aegis_land::value(flow*.086+41.))*5.;
#endif
            float2 slope=aegis::wave_gradient(swell,float2(.55,.82),-u.living.y*.96,.086,pixel)
                +aegis::wave_gradient(swell,float2(-1.9,1.04),-u.living.y*1.73,.035,pixel)
                +aegis::wave_gradient(swell,float2(4.9,2.84),-u.living.y*2.9,.012,pixel);
#if MR_LANDSCAPE
            float shoal=1.-smoothstep(.17,3.,max(0.,i.uv.y));
            float streak=aegis_land::terrain_signal(flow*float2(.093,.21)+swell.y*.048,pixel*.3);
            float2 wavelets=aegis_land::wind_chop(flow,u.living.y,pixel);
            slope=slope*(.18+.41*streak)+wavelets*(.64+streak+.35*u.weather.y);
            // Replace the uniform near-field sine with wavelets on this path.
            n=float3(0.,1.,0.);
            float3 deep=mix(float3(.009,.062,.082),float3(.028,.137,.146),streak);
            base=mix(deep,float3(.046,.176,.166),.51*river+.37*shoal);
            // Two shorter crossing wave trains break up the regular swell.
            // Filter the capillary component out when unresolved.
            if(u.quality.x<2. && pixel<.33) {
                float gust=aegis_land::value(flow*.43-u.living.y*.082);
                float wind=.44+.68*gust+.38*u.weather.y;
                slope+=wind*(aegis::wave_gradient(flow,float2(-8.,6.),gust*3.-u.living.y*9.9,.004,pixel)
                       +aegis::wave_gradient(flow,float2(13.,17.),gust*5.-u.living.y*14.5,.0016,pixel));
            }
#endif
#if MR_LANDSCAPE
            float foam=aegis_land::terrain_signal(flow*.49,pixel*.49)
                      +.5*aegis_land::terrain_signal(flow*1.45,pixel*1.45);
#else
            float foam=noise2(flow*.49)+.5*noise2(flow*1.45);
#endif
            if(river>0.) {
#if MR_LANDSCAPE
                float wake=aegis_land::terrain_signal(current*.49,pixel*.49)
                          +.5*aegis_land::terrain_signal(current*1.45,pixel*1.45);
#else
                float wake=noise2(current*.49)+.5*noise2(current*1.45);
#endif
                foam=mix(foam,wake,river);
                slope+=river*aegis::wave_gradient(current,float2(.51,2.34),wake,.019,pixel);
            }
            float cascade=smoothstep(-2286.,-2279.,p.y)*(1.-smoothstep(-2240.,-2220.,p.y));
#if MR_DISTRICT_DETAIL
            float froth=aegis_land::terrain_signal(flow*2.65+streak,pixel*2.65);
            float3 surf=aegis_land::surf_detail(p,i.uv.y,river,cascade,u.living.y,pixel,foam,froth);
            slope+=surf.xy;
            whitewater=surf.z;
#else
            float shallows=1.-smoothstep(.12,2.8,max(0.,i.uv.y));
            whitewater=saturate(shallows*.72+cascade)*smoothstep(.34,1.26,foam);
#if MR_LANDSCAPE
            float breaker=shoal*smoothstep(.46,.82,streak+.19*length(slope));
            float froth=aegis_land::terrain_signal(flow*2.65+streak,pixel*2.65);
            float fringe=smoothstep(.54,1.1,foam+.4*(froth-.5));
            whitewater=saturate(whitewater+.78*breaker*fringe);
#endif
#endif
            n=normalize(n+float3(-slope.x,0.,-slope.y+cascade*.29));
#if MR_LANDSCAPE
            // The enhanced terrain mesh carries water depth in metres.
            // Suspended sediment favours green light in the river mouth.
            float3 loss=mix(float3(.82,.38,.29),float3(.97,.59,.71),river);
            float3 transmission=aegis::water_transmission(i.uv.y,abs(v.y),loss);
            float3 bed=float3(.13,.235,.19)*(.74+.32*foam);
            base=mix(base*float3(.53,.79,.92),bed,transmission);
#else
            base*=mix(float3(.53,.79,.92),float3(.87,1.36,1.16),shallows);
#endif
        }
        if(u.quality.y>.5 && !region && !enhanced) {
            // Integer cycles keep the wind and swell continuous when the
            // weather clock wraps. Filter each band at its own wavelength.
            float phase=t*(6.2831853/180.);
            float pixel=length(abs(pixelX.xz)+abs(pixelY.xz));
            float2 fetch=p+float2(cos(phase),sin(phase))*3.;
            // Local wind patches rotate each wave train differently.
            // Integrate unresolved slopes into roughness at the horizon.
            float gust=noise2(fetch*.18);
            float turn=6.*noise2(fetch*.061);
            float2 bent=p+float2(turn,gust*2.5);
            float2 slope=aegis::wave_gradient(bent,float2(.62,.43),-25.*phase,.052,pixel)
                +aegis::wave_gradient(bent,float2(-1.31,1.73),turn-41.*phase,.021,pixel)
                +aegis::wave_gradient(p,float2(3.9,2.7),gust*6.-64.*phase,.010,pixel)
                +aegis::wave_gradient(p,float2(-6.1,8.7),turn+gust*7.-97.*phase,.004,pixel)
                +aegis::wave_gradient(p,float2(16.,11.),turn*2.-131.*phase,.0015,pixel);
            slope*=mix(.46,1.08,gust)+.34*u.weather.y;
            float resolved=1.-smoothstep(.035,.58,pixel);
            n=normalize(float3(-slope.x,1.,-slope.y));
            float3 through=aegis::water_transmission(max(0.,i.uv.y),abs(v.y),float3(.82,.41,.38));
            float channel=noise2(p*.018);
            float3 deep=mix(float3(.009,.048,.065),float3(.024,.113,.11),channel);
            base=mix(deep,float3(.148,.176,.129),through)*(.81+.33*gust);
            float surf=(1.-smoothstep(.06,1.1,i.uv.y))*smoothstep(-.04,.13,i.uv.y);
            float froth=noise2(bent*.71+float2(sin(phase*17.),cos(phase*13.))*.31);
            whitewater=surf*smoothstep(.42,.76,froth+.12*gust)*resolved;
            dielectricF0=.021;
        }
        if (u.launch.x>0. && distance(p,u.launch.xy)<64.) {
            float2 f=float2(cos(u.launch.z),sin(u.launch.z));
            float2 offset=p-u.launch.xy;
            float fore=dot(offset,f);
            float side=abs(dot(offset,float2(-f.y,f.x)));
            float width=2.64-.68*(1.-smoothstep(-11.5,-9.,fore))-2.52*smoothstep(5.,11.45,fore);
            float end=max(-11.5-fore,fore-11.45);
            float gap=max(end,side-width);
            float foam=noise2(p*1.77+float2(sin(t*.62831853),cos(t*.62831853))*.78);
            hullShadow=(1.-smoothstep(-.05,2.2,gap))*(.68+.26*foam);
            if(u.launch.w>0.) {
                float3 trail=sternWash(p,u.washNear,u.washFar);
                float age=trail.y;
                float wash=(1.-smoothstep(.45,1.65+.29*age,trail.x))*(1.-smoothstep(5.,11.,age));
                float ridge=abs(trail.x-(1.36+.84*age));
                float rim=(1.-smoothstep(.08,.75+.14*age,ridge))*(1.-smoothstep(3.,10.,age));
                float spread=abs(side-(11.45-fore)*.33);
                float bow=(1.-smoothstep(.08,.95,spread))*smoothstep(-12.,4.,fore)*(1.-smoothstep(10.,11.7,fore));
                float wake=max(max(.61*rim,wash)*trail.z,bow*u.launch.w)*.25*smoothstep(0.,.7,u.launch.w);
                whitewater=max(whitewater,wake*(.33+.66*foam));
                n=normalize(n+float3(f.x,0.,f.y)*(.16*wake*sin(4.*trail.x+foam*3.)));
            }
        }
        rough=.21+.09*u.weather.x+.17*smoothstep(.06,.86,length(abs(pixelX.xz)+abs(pixelY.xz)));
    } else if(kind==1) {
        if(!plain && u.bungalowLighting.x>=0. && i.world.x>=41.19 && i.world.x<=58.81 && abs(i.world.z)<=7.81) {
            // Smooth painted interior plaster. Wall-scale variation is subtle,
            // and the roller grain falls away before it can alias.
            float grainScale=1.-smoothstep(.20,.75,length(fwidth(i.uv*153.)));
            base*=.975+.025*noise2(i.uv*6.)+.026*(noise2(i.uv*153.)-.5)*grainScale;
            if(inBedroom) base*=.85+.30*bedroomDetail.sample(tile,i.uv*1.72).a;
            rough=.81;
        } else {
            float3 grain=albedo.sample(tile,i.uv).rgb;
            float weather=noise2(i.world.xz*.54+i.world.y*.03);
            base*=mix(.88,1.12,lime.sample(tile,i.uv*.5).r)*grain*2.0*(.82+.25*weather);
            float lower=1.-smoothstep(.10,1.12,i.world.y+.40*noise2(i.world.xz));
            base*=1.-.17*lower;rough=roughMap.sample(tile,i.uv).g;
            if(plain && u.quality.x<2. && abs(geometricNormal.y)<.4) {
                // Weathering follows the vertical wall at metre scale. Filter
                // narrow runoff before it aliases; retain the original paint
                // pigment and damp only the exposed streak band.
                float2 metres=i.uv*2.;
                float footprint=length(fwidth(metres*float2(3.7,.65)));
                float streak=smoothstep(.62,.88,noise2(metres*float2(3.7,.65)));
                float deposit=streak*(1.-smoothstep(.42,1.3,footprint))*(.38+.62*weather);
                float rain=saturate(u.weather.z);
                base*=mix(float3(1.),float3(.76,.79,.76),deposit*(.43+.24*rain));
                rough=mix(rough,max(.44,rough*.76),deposit*rain*.55);
            }
        }
    } else if(kind>=25 && kind<=27) {
        float2 mapped=i.uv*(kind==25 ? .5 : .25);
        float relief=albedo.sample(tile,mapped).r;
        float weather=noise2(i.world.xz*.32+i.world.y*.09);
        base *= (.50+.80*relief) * (.94+.10*weather);
        rough=clamp(.95-.22*relief,.65,.98);
        if(plain && u.quality.x<2. && abs(geometricNormal.y)<.4) {
            // Existing relief stays in its metric UV; vary exposed masonry's
            // large-scale pigment and wetness without extra texture sampling.
            float2 metres=i.uv*2.;
            float footprint=length(fwidth(metres*float2(2.9,.59)));
            float streak=smoothstep(.61,.87,noise2(metres*float2(2.9,.59)));
            float deposit=streak*(1.-smoothstep(.52,1.4,footprint))*(.37+.63*weather);
            float damp=deposit*saturate(u.weather.z);
            base*=1.-deposit*.12-damp*.09;
            rough=mix(rough,.55,damp*.45);
        }
        // Use the metric height gradient from the filtered map. A recessed mortar joint
        // changes directional response at walking distance and flattens in distant mips.
        float depth = kind==27 ? .012 : kind==26 ? .006 : .002;
        float3 tx=dfdx(i.world), ty=dfdy(i.world), rx=cross(ty,n), ry=cross(n,tx);
        float det=dot(tx,rx);
        float3 slope=sign(det)*(dfdx(relief)*rx+dfdy(relief)*ry)*depth/max(abs(det),1e-7);
        n=normalize(n-slope/max(1.,length(slope)*1.5));
    } else if(kind==2 && n.y>.5) {
        // The four-metre scan follows world coordinates across sector boundaries.
        // Mix two orientations slowly so the same crack does not repeat down a lane.
        constexpr sampler ground(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
        constexpr float c=.819152, s=.573576;
        float2 uv=i.world.xz*.25;
        float2 rotated=float2(c*uv.x+s*uv.y,-s*uv.x+c*uv.y)+float2(.31,.73);
        float weight=smoothstep(.27,.73,noise2(i.world.xz*.23));
        float4 surface=mix(albedo.sample(ground,uv),albedo.sample(ground,rotated),weight);
        // Preserve the street kit's local pavement tint relative to the scan's mean linear luminance.
        base*=surface.rgb/.227;
        rough=surface.a;
        float3 first=asphaltNormal.sample(ground,uv).rgb*2.-1.;
        float3 second=asphaltNormal.sample(ground,rotated).rgb*2.-1.;
        // Row zero is at v=0 in Metal; the OpenGL scan's +Y points toward decreasing v.
        second.xy=float2(c*second.x+s*second.y,-s*second.x+c*second.y);
        float3 bump=mix(first,second,weight);
        float3 tangent=normalize(float3(n.y,-n.x,0.));
        n=normalize(tangent*bump.x+cross(n,tangent)*bump.y+n*bump.z);
    } else if(kind==7 && i.color.w>1.5 && u.quality.w>.5) {
        // Cylindrical coordinates in turns and metres. Evaluate bark on a
        // circle to keep both lips of the UV seam continuous in close-up.
        float angle=i.uv.x*6.2831853;
        float2 ring=float2(cos(angle),sin(angle));
        float2 foot=fwidth(i.uv);
        float coarse=noise2(ring*4.9+float2(i.uv.y*.66,0.));
        float fine=noise2(ring*21.+float2(coarse*2.1,i.uv.y*3.3));
        float relief=(fine-.5)*(1.-smoothstep(.015,.065,foot.x));
        float fissure=1.-smoothstep(.21,.46,coarse+relief*.45);
        base*=float3(.89,.95,.91)*(.73+.55*coarse+.66*relief-.27*fissure)*(1.-.3*u.weather.z);
        rough=mix(.89,.61,u.weather.z);
        n=normalize(n+float3(n.z,0.,-n.x)*relief*.5);
    } else if(surfaceCutouts && (kind==7 && i.color.w<.5)) {
        // UVs are local to the box and use half-metre scaling. Grain and seams
        // therefore move with the crate as it translates and tumbles.
        float2 local=i.uv*2.;
        float2 footprint=max(fwidth(local),float2(.00001));
        float board=(local.y+.3)/.2;
        float edge=abs(fract(board+.5)-.5)*.2;
        float boardFade=1.-smoothstep(.04,.2,footprint.y);
        float seam=(1.-smoothstep(.001,.001+footprint.y,edge))*boardFade;
        float boardTone=mix(.99,.91+.16*hash2(float2(floor(board),0.)),boardFade);
        float boardVariation=noise2(local*float2(2.5,19.)+float2(3.,floor(board)*7.));
        float variationFootprint=max(footprint.x*2.5,footprint.y*19.);
        float variationFade=1.-smoothstep(.1,.8,variationFootprint);
        float variation=mix(1.,.92+.16*boardVariation,variationFade*boardFade);
        float grain=noise2(local*float2(13.,165.)+float2(0.,floor(board)*7.));
        float fade=1.-smoothstep(.004,.025,max(footprint.x,footprint.y));
        base*=boardTone*variation*(1.+(grain-.5)*.34*fade)*(1.-.30*seam);
        rough=mix(.82,.94,seam);
    } else if(surfaceCutouts && (kind==7 && inBedroom)) {
        float2 grainUV = i.uv*float2(3.2,1.55);
        float fibers=bedroomDetail.sample(tile,grainUV).r;
        base*=.65+.70*fibers;
        rough=.42+.24*fibers;
    } else if(kind==3 || kind==7 || kind==8) {
        float fleck=noise2(i.uv*(kind==7?float2(4,42):float2(94)));
        float patch=cloud(i.uv*.65);
        float fade=1.-smoothstep(.018,.08,length(fwidth(i.uv)));
        base*=.82+.27*patch+.22*(fleck-.5)*fade;
    } else if(surfaceCutouts && (kind==54)) {
        // A honed mineral slab with large directional veins and fine grains.
        float2 p=i.uv*float2(3.4,6.2);
        float swirled=p.x+p.y*.8+cloud(p*.8)*2.5;
        float seam=abs(fract(swirled)-.5);
        float aa=max(.008,fwidth(swirled));
        float vein=(1.-smoothstep(.026,.026+aa,seam))*smoothstep(.2,.65,cloud(p*.64+7.));
        float detail=1.-smoothstep(.25,1.,length(fwidth(i.uv*170.)));
        base*=.96+.08*cloud(p)-.115*vein+.032*(noise2(i.uv*170.)-.5)*detail;
        rough=.44+.15*cloud(p*.55);
    } else if(surfaceCutouts && (kind==61)) {
        base=albedo.sample(tile,i.uv).rgb;
        rough=.87;
    } else if(surfaceCutouts && ((kind>=55 && kind<=56) || kind==59 || kind==60 || kind==51)) {
        if(inBedroom) {
            float2 textileUV=kind==55 ? i.world.xz*2.7 : i.uv*4.1;
            float4 weaveMap=bedroomDetail.sample(tile,textileUV);
            float relief=kind==55 ? weaveMap.b : weaveMap.g;
            if(kind==60) base=albedo.sample(tile,textileUV*1.16).rgb*1.28;
            base*=1.+(relief-.5)*(kind==55 ? 1.25 : .46);
        }
        // Thread-scale variation, gradually removed as the weave becomes subpixel.
        float2 weave=i.uv*540.;
        float visibility=1.-smoothstep(.20,.65,max(fwidth(weave.x),fwidth(weave.y)));
        float yarn=cos(weave.x*6.283)*cos(weave.y*6.283);
        base*=.94+.09*noise2(i.uv*58.)+.07*yarn*visibility;
        rough=.86;
    } else if(surfaceCutouts && (kind==48)) {
        // Original procedural oak boards: staggered long joints, subtle grain
        // and per-board tonal variation; derivatives suppress distant shimmer.
        float2 p=i.world.xz;
        float row=floor(p.x/.19);
        float along=p.y/1.8+hash2(float2(row,7.));
        float2 board=float2(p.x/.19,along);
        float2 edge=.5-abs(fract(board)-.5);
        float2 aa=max(fwidth(board),float2(.0001));
        float2 coverage=smoothstep(float2(.006)-aa*.5,float2(.006)+aa*.5,edge);
        float seam=1.-min(coverage.x,coverage.y);
        float tone=.90+.18*hash2(float2(row,floor(along)));
        float grain=noise2(float2(p.x*42.,p.y*2.4)+float2(row*3.,0.));
        float detail=1.-smoothstep(.03,.25,max(fwidth(p.x*42.),fwidth(p.y*2.4)));
        base*=tone*(1.+(grain-.5)*.22*detail)*(1.-.23*seam);
        if(inBedroom) base*=.66+.68*bedroomDetail.sample(tile,
              float2(p.x*1.4+tone,p.y*.76)).r;
        rough=mix(.65,.82,seam);
    } else if(kind==11 && !serviceFloor) {
        // Square oxide-cement tiles, narrow flush joints and restrained mottling at walking scale.
        float2 tileUV=i.world.xz/.305;
        float2 edge=.5-abs(fract(tileUV)-.5);
#if MR_LANDSCAPE
        float2 aa=max((abs(pixelX.xz)+abs(pixelY.xz))/.305,.0001);
#else
        float2 aa=max(fwidth(tileUV),.0001);
#endif
        float2 coverage=smoothstep(.004-aa*.5,.004+aa*.5,edge);
        float joint=1.-min(coverage.x,coverage.y);
        float pigment=.85+.17*noise2(floor(tileUV))+.07*noise2(tileUV*3.);
        base=mix(base*pigment,float3(.171,.156,.141),joint);
        rough=mix(.54,.89,joint);
    } else if(surfaceCutouts && (kind==42)) {
        // Glazed courses laid in running bond, with a darker glazed cap.
        float2 cell=i.uv/float2(.36,.18);
        cell.x+=.5*fmod(floor(cell.y),2.);
        float2 groutDistance=(.5-abs(fract(cell)-.5))*float2(.36,.18);
        float2 footprint=max(fwidth(i.uv),float2(.0001));
        float2 ceramic=smoothstep(.0018-footprint*.5,.0018+footprint*.5,groutDistance);
        float face=ceramic.x*ceramic.y;
        float pigment=.86+.20*hash2(floor(cell));
        float band=smoothstep(1.035-footprint.y,1.035+footprint.y,i.uv.y);
        base=mix(float3(.38,.36,.29),base*pigment*mix(1.,.56,band),face);
        rough=mix(.86,.32+.09*noise2(i.uv*8.),face);
    } else if(kind==9) {
        rough=.36+.10*noise2(i.uv*3.);
    } else if(surfaceCutouts && (kind==87)) {
        // The same two-metre CC0 set wraps the slab, including the return edges.
        bool top=abs(n.y)>.7, front=abs(n.x)>.7;
        float3 axis=front ? float3(0,0,1) : float3(1,0,0);
        float3 up=top ? float3(0,0,-1) : float3(0,1,0);
        float2 uv=.5*float2(dot(i.world,axis),-dot(i.world,up));
        float4 stone=albedo.sample(tile,uv);
        float4 detail=castNormal.sample(tile,uv);
        base*=stone.rgb*mix(.74,1.,stone.a);
        rough=clamp(detail.a*.72,.18,.68);
        n=aegis::planar_normal(n,axis,up,detail.xyz*2.-1.);
    } else if(surfaceCutouts && (kind==41)) {
        // Poly Haven terrazzo, two metres per repeat. Packed alpha retains AO
        // and roughness while normal RGB stays in linear texture space.
        float2 uv=i.world.xz*.5;
        float4 colorAO=albedo.sample(tile,uv);
        float4 normalRoughness=castNormal.sample(tile,uv);
        base*=colorAO.rgb*mix(.85,1.,colorAO.a);
        rough=clamp(normalRoughness.a,.08,.98);
        float3 detail=normalRoughness.xyz*2.-1.;
        // OpenGL +Y points toward decreasing image rows, hence world -Z.
        n=normalize(float3(detail.x, max(.1,detail.z), -detail.y));
    } else if(surfaceCutouts && (kind==35)) {
        float2 uv=i.uv*2.;
        float footprint=max(length(fwidth(uv)),.001);
        float warp=sin(uv.x*510.), weft=sin(uv.y*930.+.21*warp);
        float threads=mix(warp*.12+weft*.16,0.,smoothstep(.002,.014,footprint));
        float reed=noise2(uv*float2(10.,85.));
        base*=.84+threads+.25*reed;
        rough=.84;
    } else if(surfaceCutouts && (kind==90 && (u.refinement.y==9. || u.refinement.y==10.))) {
        base=albedo.sample(tile,i.uv).rgb*.53;
        rough=.34;
    } else if(surfaceCutouts && (kind==88 && (u.refinement.y==9. || u.refinement.y==10.))) {
        float2 iris=(i.color.xy-float2(sign(i.color.x)*.03148,1.66419))/.00585;
        float2 eyeUV=i.uv;
        if(u.refinement.y==10.) {
            // The atlas has separate sclera and iris islands. Limit parallax
            // to the iris, with a smooth return to the limbus.
            float3 localView=i.backsplash*rsqrt(max(1.e-8,dot(i.backsplash,i.backsplash)));
            float2 offset=aegis::covered_plane_shift(localView,1.376,.0022);
            offset*=1.-smoothstep(.65,1.,length(iris));
            float2 dx=dfdx(i.color.xy), dy=dfdy(i.color.xy);
            float det=dx.x*dy.y-dy.x*dx.y;
            float2 du=dfdx(i.uv), dv=dfdy(i.uv);
            if(abs(det)>1.e-12) {
                float2 shift=((offset.x*dy.y-offset.y*dy.x)*du+(offset.y*dx.x-offset.x*dx.y)*dv)/det;
                eyeUV+=clamp(shift,-.018,.018);
                iris+=offset/.00585;
            }
        }
        float width=max(fwidth(iris.x),fwidth(iris.y));
        float pupil=mix(.32,.46,saturate(.6*u.weather.x+u.sunlight.w));
        float3 weights=aegis::iris_weights(length(iris),pupil,width);
        float3 pigment=albedo.sample(tile,eyeUV).rgb;
        float rim=smoothstep(.001,.005,abs(i.color.y-1.66419));
        float3 irisTint=mix(float3(1.),float3(1.25,.77,.49),weights.z);
        base=mix(pigment*irisTint*.58,float3(.003),weights.x)*(1.-.34*weights.y)*(1.-.36*rim);
        rough=.23;
        if(u.refinement.y==10.) {
            float lower=abs(i.color.y-1.6607);
            float film=(1.-smoothstep(.00025,.0012,lower))*smoothstep(.065,.074,i.color.z);
            rough=mix(.19,.12,film);
            base*=1.-.24*smoothstep(1.664,1.669,i.color.y);
            base+=float3(.025,.021,.018)*film;
            base*=1.+.28*(1.-weights.x);
        }
        dielectricF0=.025;
        eyeOffset=iris;
        eyeOpening=.43*smoothstep(.06,.074,i.color.z)*(1.-saturate(u.posture.w));
    } else if(surfaceCutouts && (kind==88)) {
        // Both eyes look down toward the lever before contact. Work in
        // signed head space so horizontal motion stays conjugate.
        float focus=smoothstep(.02,.6,u.interaction.x);
        float2 gaze=float2(-.0005,-.0017)*focus;
        float2 iris=(i.color.xy-float2(sign(i.color.x)*.0314,1.66418)-gaze)/.006;
        float width=max(fwidth(iris.x),fwidth(iris.y));
        float3 weights=aegis::iris_weights(length(iris),.39,width);
        float fibers=noise2(iris*17.);
        base=float3(.48,.40,.34)*(1.-dot(weights,float3(1)))+.005*weights.x
             +float3(.021,.009,.004)*weights.y+float3(.14,.056,.018)*(.65+.6*fibers)*weights.z;
        eyeOffset=iris;
        eyeOpening=.24*smoothstep(.052,.067,i.color.z)*(1.-saturate(u.posture.w));
        base*=.74;
        rough=.32;
    } else if(surfaceCutouts && (kind==89)) {
        base=float3(.026,.013,.008);
        if(u.refinement.y==10.) {
            float pitch=i.color.x*670.+i.color.z*190.;
            float layer=sin(pitch)*(1.-smoothstep(.6,3.,fwidth(pitch)));
            base*=1.28+.33*layer;
            // Taper ribbon contrast into the skin below the scalp edge.
            if(all(abs(i.uv-.5)<.00001)) base=mix(base,float3(.18,.087,.05),.52);
        }
        rough=.72;
    } else if(surfaceCutouts && (kind==44)) {
        float4 strand=albedo.sample(tile,i.uv);
        if(surfaceCutouts && strand.a<.45) discard_fragment();
        base*=strand.rgb;
        rough=.65;
        if(u.refinement.y==10.) {
            float wet=saturate(u.castClimate.z);
            base*=mix(1.,.65,wet);
            rough=mix(.54,.32,wet);
        }
    } else if(surfaceCutouts && (kind==40 || kind==45 || kind==46 || kind==47)) {
        constexpr sampler materialSampler(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
        // Lift only local luminance detail lost to filtering. One coarser mip
        // supplies the neighbourhood and the footprint fades the gain at distance.
        float3 pigment;
        float4 grain=0.;
        // The new regional garments store normalized cylindrical UVs. Repeat
        // a physically scaled neutral fabric/shoe surface rather than
        // stretching the tile over the actor. The older wardrobe/skin
        // atlases keep their authored UV semantics.
        bool regionalCloth=kind==45 && u.skeletal.x>1.5;
        float2 mapUV=regionalCloth ? i.uv*float2(12.,16.) : i.uv;
        float2 ux=dfdx(mapUV), uy=dfdy(mapUV);
        FabricFootprint clothFilter={float2(0.),0.};
        if(fittedTextile) clothFilter=fabricFootprint(ux,uy,float(albedo.get_width()));
        if(skinMaterial) {
            float3 fine = albedo.sample(materialSampler,i.uv).rgb;
            float3 broad = albedo.sample(materialSampler,i.uv,bias(2.)).rgb;
            constexpr float3 luminance=float3(.2126,.7152,.0722);
            float contrast=dot(fine-broad,luminance)/max(.04,dot(broad,luminance));
            float footprint=max(length(dfdx(i.uv)),length(dfdy(i.uv)))*albedo.get_width();
            pigment=fine*(1.+clamp(contrast*.65,-.12,.12)*(1.-smoothstep(2.,6.,footprint)));
            // A neutral, high-pass skin tile supplies close-up relief without
            // importing the detail donor’s complexion. Mips average to zero.
            if(skinDetail.get_width()>1) {
                float2 grainUV=i.uv*(kind==47 ? 10. : 38.);
                grain=skinDetail.sample(materialSampler,grainUV)*2.-(256./255.);
                pigment*=1.+.13*grain.r;
            }
            // Reduce the red cast without changing the sampled luminance.
            pigment=mix(float3(dot(pigment,luminance)),pigment,.85);
            float2 uvX=dfdx(i.uv), uvY=dfdy(i.uv);
            if(u.refinement.y==10. || (portrait && max(length(dfdx(i.world)),length(dfdy(i.world))) < .002)) {
                // Soften pigment locally. Reduce high-contrast bleeding
                // at brows, lip boundaries and atlas cutouts.
                float2 stepUV=float2(1.5/1024.,0);
                float3 mean=0.;
                for(int j=0;j<4;j++) {
                    float2 offset=(j<2 ? stepUV : stepUV.yx)*(j%2==0 ? 1. : -1.);
                    float3 tap=albedo.sample(materialSampler,i.uv+offset,gradient2d(uvX,uvY)).rgb;
                    float gate=1.-smoothstep(.035,.135,length(tap-fine));
                    mean+=mix(fine,tap,gate)*.25;
                }
                pigment+=aegis::diffuse_spread(fine,mean,float3(.48,.26,.12))-fine;
                pigment=max(pigment,0.);
            }
        } else {
            pigment=fittedTextile ? fabricSample(albedo,mapUV,clothFilter).rgb
                   : regionalCloth ? albedo.sample(materialSampler,mapUV).rgb : albedo.sample(tile,i.uv).rgb;
        }
        base*=pigment;
        float2 foldSlope=0.;
        if(fittedTextile) {
            // Follow the garment's cylindrical UVs. Broad changes in tension
            // survive the distance at which individual threads disappear.
            float2 panel=i.uv*float2(7.,5.);
            float2 span=fwidth(panel);
            float gather=noise2(panel+float2(0.,.35*sin(panel.x*1.7)));
            float phase=6.283185*(panel.y+.42*gather+.18*sin(panel.x));
            float visible=1.-smoothstep(.08,.38,max(span.x,span.y));
            // The rear UV cut duplicates the same edge at U=0 and U=1.
            float seam=smoothstep(0.,.045,min(i.uv.x,1.-i.uv.x));
            float tension=visible*seam*smoothstep(.22,.71,gather);
            float ridge=cos(phase);
            // A smaller diagonal crease gathers against each broad fold.
            // Keep it on the cloth chart and fade before it aliases.
            float tuck=2.*phase-3.*panel.x;
            float fineFold=tension*(1.-smoothstep(.45,2.2,fwidth(tuck)));
            float pinch=fineFold*smoothstep(.08,.94,sin(phase));
            // Catch light on the raised side of a stitched fold. Reuse its
            // filtered phase so a distant shirt keeps its original dye.
            base*=1.+.067*pinch*max(0.,cos(tuck));
            foldSlope=tension*float2(.065*cos(panel.x)*ridge,.18*ridge)
                     +pinch*float2(-.047,.092)*cos(tuck);
            base*=1.-.092*pinch*(.5+.5*sin(tuck));
            base*=1.-.14*tension*max(0.,sin(phase));
            // Larger dye variation remains visible after yarn-scale normals
            // have correctly mip-filtered out, like woven, dyed garment cloth.
            float dye=noise2(i.uv*float2(11.,23.));
            base*=mix(1.,mix(.91,1.07,dye),seam);
            if(u.refinement.z==3.) {
                // Distance along the turned cloth. Fold and two rows of
                // thread follow the bound neckline through all animations.
                float d=.040-i.color.w;
                float aa=max(.00022,min(.006,fwidth(d)));
                float edge=1.-smoothstep(.008-aa,.008+aa,d);
                float rows=min(abs(d-.0021),abs(d-.0064));
                float threadMask=(1.-smoothstep(.00018,.00052+aa,rows))*(1.-smoothstep(.0004,.002,aa));
                float stitch=.75+.25*sin(6.283185*i.uv.x*180.);
                base=mix(base,base*.58+float3(.003,.005,.006),edge)
                    +threadMask*stitch*float3(.34,.22,.095);
                // The turned lower edge shares the shirt chart. Darken the
                // inside of the return and let the change in dye follow the
                // fabric instead of shading an unbroken bright rim.
                float facing=1.-smoothstep(.508,.553,i.uv.y);
                float joined=smoothstep(.06,.11,min(i.uv.x,1.-i.uv.x));
                float tensionLine=visible*joined*sin(i.uv.x*87.+gather*4.);
                base*=1.-facing*(.15+.043*tensionLine);
                foldSlope.y+=.075*facing*tensionLine;
            }
        } else if(fittedLeather) {
            base*=mix(.90,1.06,noise2(i.uv*float2(8.,12.)));
        }
        float packedRoughness=fittedTextile ? fabricSample(castRoughness,mapUV,clothFilter).g
                              : regionalCloth ? castRoughness.sample(materialSampler,mapUV).g
                                             : castRoughness.sample(tile,i.uv).g;
        rough=clamp(packedRoughness,.32,.9);
        if(kind==40) {
            // Bundled body/head maps carry true roughness, not the wardrobe
            // atlas's legacy gloss convention.
            dielectricF0=.0337;
            rough=clamp(packedRoughness,.40,.80);
        } else if(skinMaterial) {
            dielectricF0=wardrobeSkinF0(packedRoughness,kind==47);
            rough=clamp(.504587+.07*grain.a,.36,.68);
            if((u.refinement.y==9. || u.refinement.y==10.)) {
                float gloss=saturate(packedRoughness);
                rough=clamp(.58-.23*gloss+.055*grain.a,.32,.62);
                dielectricF0=.031;
            }
        }
        if(portrait) {
            // Both standard reductions keep their original openings and UVs.
            // Follow the measured mouth seam on each head in bind space.
            bool high=u.refinement.w==2.;
            float3 bind=i.color.xyz;
            float front=smoothstep(.104,.131,bind.z);
            float x=bind.x-(high ? .005 : .001);
            float side=abs(x);
            float across=side/(high ? .027 : .024);
            float y=bind.y-(high ? 1.6026-.051*x+.0006*across*across : 1.4896+.111*x+.0011*across*across);
            float cupid=.00165*exp2(-powr(abs((side-.006)/.005),2.));
            float width=mix(.0068,.0022,smoothstep(.29,1.,across));
            float height=width+(y>0. ? cupid-.001 : 0.);
            float aa=max(.00038,min(.002,fwidth(y)));
            float lip=(1.-smoothstep(height-aa-.001,height+aa+.001,abs(y)))
                     *(1.-smoothstep(.78,1.04,across))*front;
            float part=(1.-smoothstep(.0003,.0012+aa,abs(y)))*(1.-smoothstep(.66,1.08,across))*front;
            float under=1.-smoothstep(-.001,.001,y);
            float2 socket=(float2(abs(bind.x),bind.y)-(high ? float2(.035,1.662) : float2(.032,1.551)))/float2(.020,.0115);
            float cavity=exp2(-1.46*dot(socket,socket))*front;
            float ridges=sin(x*3190.+2.*sin(x*972.)+y*200.);
            float detail=1.-smoothstep(.00038,.0013,aa);
            base*=mix(float3(1.),float3(1.09,.56,.58)*(1.+.10*under+.041*ridges*detail),lip);
            base*=(1.-.48*part)*(1.-.23*cavity);
            // A little blood colour in the malar region and occlusion
            // just under the surviving alar rim. Keep both on the head's
            // own measured landmarks through turns and conversations.
            float2 malar=(float2(abs(bind.x),bind.y)-float2(.043,high?1.638:1.523))/float2(.022,.016);
            float flush=front*exp2(-1.8*dot(malar,malar));
            base*=1.+flush*float3(.088,-.038,-.052);
            float2 wing=(float2(side,bind.y)-float2(high?.014:.010,high?1.630:1.515))
                        /float2(high?.0065:.0047,high?.0028:.0026);
            float underWing=exp2(-1.7*dot(wing,wing))*front*(1.-smoothstep(-.35,.18,n.y));
            base*=1.-.72*underWing;
            // Skin under the orbital rim receives less sky than the cheek.
            // Keep the highlight along the lower lid on the moving head.
            float rimY=socket.y+.67-.29*socket.x*socket.x;
            float lid=front*exp2(-9.*rimY*rimY-1.8*socket.x*socket.x);
            float brow=front*exp2(-2.7*(socket.y-.61)*(socket.y-.61)-.88*socket.x*socket.x);
            base*=1.-.16*brow+.064*lid;
            float2 nose=float2(x/.013,(bind.y-(high?1.647:1.534))/.024);
            float bridge=front*exp2(-dot(nose,nose));
            rough=clamp(rough+.035*brow-.093*lid-.066*bridge,.36,.82);
            // Bind-space philtrum and paired ridges join the existing
            // cupid's bow. Keep the groove clear of the lip and nostrils.
            float above=y-height;
            float philtrum=front*smoothstep(.0,.002,above)*(1.-smoothstep(.006,.012,above));
            float groove=1.-smoothstep(.0006,.0036,side);
            float column=1.-smoothstep(.0004,.0024,abs(side-(.0048-.14*above)));
            base*=1.+philtrum*(.067*column-.12*groove);
            // Broad, low-contrast mottling remains attached through a smile.
            // Filter finer variation in metres, independent of atlas seams.
            float2 patch=bind.xy+float2(.31,-.23)*bind.z;
            float footprint=max(length(dfdx(patch)),length(dfdy(patch)));
            float visibleSkin=front*(1.-lip)*(1.-cavity)*(1.-smoothstep(.00085,.003,footprint));
            float tone=visibleSkin>0. ? (noise2(patch*176.)-.5)*visibleSkin : 0.;
            float grainFade=1.-smoothstep(.00023,.00084,footprint);
            float pore=grainFade*visibleSkin>0. ? (noise2(patch*791.)-.5)*grainFade*visibleSkin : 0.;
            base*=1.+tone*float3(.055,.089,.096)+.061*pore;
            rough=clamp(rough+.055*tone+.10*pore-.025*philtrum*column,.36,.82);
            rough=mix(rough,.49-.10*under+.018*ridges*detail,lip);
            // Follow the eye socket and the resting corner of the mouth.
            // A broad roll catches light above the crease. Fine bands
            // disappear together when a pixel spans more than 2 mm.
            float nearFace=front*(1.-smoothstep(.00075,.0022,footprint));
            float line=socket.y-.89+.36*socket.x*socket.x;
            float eyeBand=nearFace*exp2(-2.6*socket.x*socket.x);
            float crease=eyeBand*exp2(-54.*line*line);
            float roll=eyeBand*exp2(-22.*(line-.19)*(line-.19));
            float2 corner=float2((across-.98)*7.,y/.0024);
            float dimple=nearFace*exp2(-dot(corner,corner));
            float chin=nearFace*exp2(-1.7*across*across-12.*powr(abs(y+.010)*65.,2.));
            // A shallow fold fans from the side of the nose toward the
            // mouth. Its course is in head space, before the smile offset.
            float travel=saturate((.025-y)/.027);
            float foldX=(high?.018:.014)+travel*(.022-.006*travel);
            float shadeLine=(side-foldX)/.0032;
            float foldWeight=nearFace*travel*(1.-travel)*4.;
            float hollow=exp2(-shadeLine*shadeLine)*foldWeight;
            float cheekRoll=exp2(-.64*(shadeLine-1.55)*(shadeLine-1.55))*foldWeight;
            base*=1.-.28*crease+.10*roll-.27*dimple-.16*chin-.12*hollow+.047*cheekRoll;
            // Irradiance and oil vary across the T-zone and cheeks.
            // Broad cheekbone and tear trough follow the orbital rim in
            // bind space. Fade them before the lower lid becomes subpixel.
            float trough=socket.y+1.16-.22*socket.x*socket.x;
            float malarWeight=visibleSkin*exp2(-1.6*(socket.x-.28)*(socket.x-.28));
            float valley=malarWeight*exp2(-10.*trough*trough);
            float pad=malarWeight*exp2(-2.8*(trough+.56)*(trough+.56));
            base*=1.-valley*float3(.079,.094,.085)+pad*float3(.059,.034,.024);
            rough+=.024*valley-.018*pad;
            float oil=max(bridge,eyeBand*.35);
            rough=clamp(rough+nearFace*(.038*flush-.07*oil)+.052*crease,.34,.82);
            float rootDensity=1.-saturate(i.color.w);
            base=mix(base,float3(.014,.008,.006),smoothstep(.04,.80,rootDensity));
            rough=mix(rough,.68,rootDensity);
        }
        if(kind==45) {
            float wet=saturate(u.castClimate.z);
            base*=1.-wet*(fittedTextile ? u.textile.w : .43);
            rough=fittedLeather ? mix(clamp(rough,.36,.66),.28,wet)
                                : mix(max(.60,rough),.41,wet);
            if(u.refinement.y==8. && u.refinement.w==1.) {
                float2 threads=i.uv*float2(780,590);
                float2 visible=1.-smoothstep(float2(.18),float2(.5),fwidth(threads));
                float weave=dot(sin(threads*6.2831853),visible)*.014;
                base*=1.+weave;
                rough=clamp(rough+.08*weave,.32,.92);
            }
        }
        float3 dx=dfdx(i.world), dy=dfdy(i.world);
        float det=ux.x*uy.y-ux.y*uy.x;
        if(abs(det)>1.e-10) {
            float3 projected=(dx*uy.y-dy*ux.y)*sign(det);
            projected-=n*dot(n,projected);
            float length2=dot(projected,projected);
            if(length2>1.e-16) {
                float3 t=projected*rsqrt(length2);
                float3 b=cross(n,t);
                float3 bitangent=(dy*ux.x-dx*uy.x)*sign(det);
                if(dot(b,bitangent)<0.) b=-b;
                // A UV seam can reject only part of a fragment quad. Use the
                // gradients evaluated before the tangent validity branches.
                float3 detail=(fittedTextile ? fabricSample(castNormal,mapUV,clothFilter).xyz
                              : regionalCloth ? castNormal.sample(materialSampler,mapUV,gradient2d(ux,uy)).xyz
                                             : castNormal.sample(tile,i.uv,gradient2d(ux,uy)).xyz)*2.-1.;
                if((u.refinement.y==9. || u.refinement.y==10.)) {
                    float2 texel=float2(1./1024.,0);
                    float2 slope=float2(castRoughness.sample(tile,i.uv+texel).r-castRoughness.sample(tile,i.uv-texel).r,
                                        castRoughness.sample(tile,i.uv+texel.yx).r-castRoughness.sample(tile,i.uv-texel.yx).r);
                    detail.xy-=clamp(slope,-.25,.25)*(.44+.3*saturate(i.color.w));
                }
                detail.xy+=grain.gb*.17;
                float strength=portrait ? .88 : skinMaterial ? 1.5 : .60;
                if(fittedTextile) {
                    // Filter the UV-bound yarn normal before it falls below
                    // two pixels. Keep the broad dye and garment folds.
                    float footprint=max(max(length(dx),length(dy))/u.textile.x,64.*max(length(ux),length(uy)));
                    strength=u.textile.y*(1.-smoothstep(.25,.5,footprint));
                }
                float2 relief=strength*detail.xy+foldSlope;
                n=normalize(n*max(.35,detail.z)+t*relief.x+b*relief.y);
            }
        }
    } else if(surfaceCutouts && (kind==39)) {
        float wet=saturate(u.castClimate.z);
        float2 threads=i.uv*float2(380.,460.);
        float2 visible=1.-smoothstep(float2(.15),float2(.5),fwidth(threads));
        float weave=.035*sin(threads.x*6.283185)*sin(threads.y*6.283185)*visible.x*visible.y;
        float roughCloth=noise2(i.uv*512.)*.045*min(visible.x,visible.y);
        base*=mix(1.,.57,wet)*(.95+roughCloth+weave);
        rough=mix(max(.6,rough),.41,wet);
    } else if(surfaceCutouts && (kind==13)) {
        if(u.refinement.y>0.) {
            float3 bind=i.color.xyz;
            base=u.color.rgb;
            if(u.refinement.y==2. && u.refinement.z<2.) {
                base=teaCotton(bind,u.refinement.z);
                float folds=sin(bind.y*126.+8.*sin(19.*bind.x)+16.*bind.z);
                float gathered=smoothstep(.75,.95,bind.y)*(1.-smoothstep(1.06,1.30,bind.y));
                base*=1.+.14*gathered*folds;
                n=normalize(n+float3(0,.16*gathered*folds,0));
            }
        }
        base*=albedo.sample(tile,i.uv*14.).rgb;
        if(!plain && u.teaStudy.x>.5) {
            float absorbed=saturate(u.castClimate.z);
            // Fabric weave fades when the projected thread pitch is subpixel.
            float threads=i.uv.y*216.;
            float fiber=sin(threads*6.283185)*(1.-smoothstep(.12,.48,fwidth(threads)));
            base*=mix(1.,.65,absorbed)*(.97+.052*fiber);
            n=normalize(n+float3(0,.034*fiber,0));
            rough=mix(rough,.49,absorbed);
        }
    } else if(surfaceCutouts && (kind==23 || kind==24)) {
        float3 bind=i.color.xyz;
        base=u.color.rgb*albedo.sample(tile,i.uv).rgb;
        constexpr sampler skinSampler(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);
        float2 faceUV=(bind.xy-float2(-.089,1.423))/float2(.178,.186);
        float4 pigment=complexion.sample(skinSampler,faceUV);
        if(kind==23) {
            float mask=smoothstep(1.422,1.449,bind.y)*smoothstep(-.044,-.004,bind.z);
            base*=mix(float3(1.),2.*pigment.rgb,mask);
            if(!plain && u.teaStudy.x>.5) {
                float hands=saturate(i.color.w);
                skinMaterial=true;
                float fingertips=hands*(1.-smoothstep(.70,.78,bind.y));
                base*=mix(float3(1),float3(1.15,.85,.77),fingertips);
                rough=mix(rough,.49,hands);
                // Warm knuckles and narrow creases, held in rest coordinates.
                float crease=abs(bind.y-.789+.012*sin(48.*bind.z));
                float lines=1.-smoothstep(.0004,.0018+fwidth(bind.y),crease);
                base*=1.-hands*.25*lines;
                float3 rest=bind*380.;
                float pores=noise2(rest.xy+rest.z*.47)-.5;
                float visible=1.-smoothstep(.6,1.6,length(fwidth(rest)));
                base*=1.+.12*pores*visible;
                rough=clamp(rough+.11*pores*visible,.28,.9);
            }
            rough=mix(rough,pigment.a,mask);
        } else {
            // An upper/lower lid mask follows the original eye surfaces in head space.
            // The iris and white share one aperture at every pose and viewing direction.
            float side=abs(bind.x);
            float uEye=clamp((side-.031)/.0145,-1.,1.);
            float halfArc=sqrt(max(0.,1.-uEye*uEye));
            float axis=1.5419+.0017*uEye;
            float top=axis+.0055*halfArc, bottom=axis-.0038*halfArc;
            float blink=u.posture.w;
            top=mix(top,bottom+.0002,blink);
            float aa=max(.00045,fwidth(bind.y)*.6);
            float lid=max(smoothstep(top-aa,top+aa,bind.y),1.-smoothstep(bottom-aa,bottom+aa,bind.y));
            float lash=1.-smoothstep(.0003,.0016+aa,abs(bind.y-top));
            if(u.refinement.y==1.) {
                // Measured left and right iris centers on the two bind shells.
                float2 iris=(bind.xy-float2(bind.x<0. ? -.02897 : .0308,1.54258))/.0058;
                float radius=length(iris);
                float width=max(fwidth(iris.x),fwidth(iris.y));
                float3 weights=aegis::iris_weights(radius,.39,width);
                float2 radial=iris/max(radius,.05);
                float spokes=noise2(radial*24.+radius*2.);
                float3 brown=mix(float3(.054,.018,.007),float3(.20,.075,.018),spokes);
                float3 sclera=float3(.55,.48,.41)*(1.-.3*abs(uEye));
                base=sclera*(1.-dot(weights,float3(1)))+.004*weights.x
                    +float3(.017,.009,.005)*weights.y+brown*weights.z;
                eyeOffset=iris;
                eyeOpening=(1.-lid)*smoothstep(.002,.016,bind.z);
            }
            base=mix(base,float3(.285,.146,.086)*2.*pigment.rgb,lid);
            base*=1.-.43*lash;
            rough=mix(.25,.59,lid);
            if(!plain && u.teaStudy.x>.5) {
                float tear=(1.-lid)*(1.-smoothstep(.0003,.0012+aa,abs(bind.y-bottom)));
                rough=mix(.12,.59,lid)*(1.-.26*tear);
                base*=1.-.2*lash;
            }
        }
    } else if(surfaceCutouts && (kind==0 || kind==36 || kind==37)) {
        base*=albedo.sample(tile,i.uv).rgb;
    }
    // Detail is restricted to the service room. Widths are in metres.
    // Compute the projected footprint before material/room divergence.
    float3 surfaceWidth=fwidth(i.world);
    float transferred = 0.;
    if(studyRoom>0. || serviceFloor) {
        if(serviceFloor) {
            float2 p=i.world.xz;
            float3 relief=aegis::tile_relief(p,.305,surfaceWidth.xz,.0018,.006);
            float2 cell=floor(p/.305);
            float fleck=noise2(p*14.);
            float2 pattern=abs(fract(p/.305)-.5);
            float rosette=pattern.x+pattern.y;
            float aa=min(.11,max(surfaceWidth.x,surfaceWidth.z)/.305);
            float accent=(1.-smoothstep(.023-aa,.037+aa,abs(rosette-.34)))*
                         (1.-smoothstep(.04,.11,aa))*
                         step(.5,fmod(cell.x+cell.y,2.))*(1.-smoothstep(.4,.85,abs(p.y-1.55)));
            float border=1.-smoothstep(.015,.034,abs(min(abs(p.y-1.45),abs(p.y-9.55))-.07));
            float3 clay=mix(float3(.39,.235,.14),float3(.23,.105,.061),.19+.7*hash2(cell));
            clay=mix(clay,float3(.125,.214,.19),max(.45*accent,border));
            base=mix(float3(.104,.092,.078),clay*(.82+.29*fleck),relief.x);
            n=normalize(n+float3(relief.y,0,relief.z));
            rough=mix(.86,.34+.21*fleck,relief.x);
            bool tracked=all(p>=u.teaTrackBounds.xy) && all(p<=u.teaTrackBounds.zw);
            uint count=tracked ? min(uint(u.teaStudy.w),8u) : 0u;
            for(uint j=0;j<count;++j) {
                float4 imprint=j<4 ? u.teaTracksA[j] : u.teaTracksB[j-4];
                float2 offset=p-imprint.xy;
                // The longest sole radius is .060 + 1.08 * .073 metres.
                // Outside this disk neither rotated lobe can contribute.
                if(dot(offset,offset)>.15*.15) continue;
                float2 axis=float2(sin(imprint.z),-cos(imprint.z));
                float2 sole=float2(dot(offset,float2(-axis.y,axis.x)),dot(offset,axis));
                float front=length((sole-float2(0,.060))/float2(.046,.073));
                float heel=length((sole+float2(0,.048))/float2(.035,.042));
                transferred=max(transferred,imprint.w*(1.-smoothstep(.72,1.08,min(front,heel))));
            }
            base*=1.-.41*transferred;
            rough=mix(rough,.145,transferred);
        } else if(kind==0 && metal>.8 && base.r>base.b*2. && i.world.y>1.08 &&
                  i.world.y<1.45 && distance(i.world.xz,float2(19.99,4.25))<.235) {
            // The spun copper body has fine horizontal tool marks and uneven tarnish.
            float h=i.world.y;
            float2 uv=float2(i.uv.x*44.,h*26.);
            float oxide=smoothstep(.45,.95,.65*noise2(uv)+.35*noise2(uv*3.7));
            float brush=sin(h*1350.)*(1.-smoothstep(.001,.004,surfaceWidth.y));
            base*=1.-.29*oxide+.024*brush;
            rough=clamp(.23+.20*oxide+.034*brush,.19,.49);
            n=normalize(n+float3(0,.012*brush,0));
        } else if(kind==9) {
            float2 uv=float2(abs(n.x)>.7 ? i.world.z : i.world.x,i.world.y-.09);
            float3 relief=aegis::tile_relief(uv,float2(.30,.24),abs(n.x)>.7 ? surfaceWidth.zy : surfaceWidth.xy,.002,.005);
            float mottling=noise2(uv*12.);
            base*=mix(.58,.85+.19*hash2(floor(uv/float2(.30,.24)))+.11*mottling,relief.x);
            n=normalize(n+(abs(n.x)>.7 ? float3(0,relief.z,relief.y) : float3(relief.y,relief.z,0)));
            rough=mix(.79,.18+.14*mottling,relief.x);
        } else if(kind==1) {
            float2 wall=float2(abs(n.x)>.7 ? i.world.z : i.world.x,i.world.y);
            float patina=noise2(wall*3.)*.68+noise2(wall*18.)*.32;
            base*=.76+.34*patina;
            base*=1.-.19*(1.-smoothstep(1.05,1.42,wall.y+.12*patina));
        }
    }
    bool district=!plain && u.districtStudy.x>0.;
    bool carriageway=kind==2 || kind==8;
    float2 roadPoint=i.world.xz;
    float span=max(surfaceWidth.x,surfaceWidth.z);
    float verge=abs(roadPoint.x);
    float gutter=smoothstep(6.3,7.4,verge);
    float2 impact=0.;
    float wheelPath=0.;
    bool coastGround=u.quality.w>.5 && geometricNormal.y>.65;
    bool regionalDeck=coastGround && kind==2 && i.color.w>2.;
    if(regionalDeck) {
        // Worn tyre paths follow the measured deck, never a world axis.
        float across=abs(i.color.w-8.);
        float coarse=noise2(roadPoint*.19);
        float patch=noise2(roadPoint*.79+.6*coarse);
        float distanceToTyre=abs(abs(across-2.45+.17*(coarse-.5))-.79);
        float fade=1.-smoothstep(.08,.68,span);
        wheelPath=(1.-smoothstep(.07,.39,distanceToTyre))*fade*(.48+.52*patch);
        float margin=smoothstep(4.81,5.47,across+.12*(patch-.5));
        float mending=smoothstep(.66,.77,patch)*fade;
        base*=.99+.18*(coarse-.5)-.29*wheelPath-.22*mending;
        base=mix(base,base*float3(1.36,1.15,.85),margin);
        rough=clamp(rough-.15*wheelPath+.065*margin,.26,.98);
    }
    if(coastGround && kind==2 && max(abs(i.world.x),abs(i.world.z))<250.) {
        float4 lane=wetStreetFrame(roadPoint);
        if(lane.y<lane.w+.06) {
            float2 along=lane.xy;
            float fade=1.-smoothstep(.025,.22,span);
            float2 wear=streetRepairs(along,roadPoint,lane.w,span);
            float patch=noise2(roadPoint*float2(.24,.52));
            float grit=noise2(roadPoint*11.9);
            float rut=abs(abs(lane.y-lane.w*.48)-.79);
            float polish=(1.-smoothstep(.06,.34,rut))*smoothstep(.1,2.,lane.z);
            float gutterWet=smoothstep(lane.w-1.04,lane.w-.18,lane.y)*smoothstep(0.,1.2,lane.z);
            base*=mix(.79,1.08,patch)*(1.-.29*wear.x-.38*wear.y-.17*polish-.33*gutterWet);
            rough=clamp(rough-.17*polish+.06*wear.x-.20*gutterWet*u.weather.z,.19,.97);
            // The main avenue already has an authored raised paint mesh.
            if(abs(roadPoint.x)>8. && lane.w<5.) {
                float paint=weatheredDash(lane,span)*(.78-.58*smoothstep(.51,.87,grit)*fade);
                base=mix(base,float3(.66,.56,.34),paint);
            }
        }
    }
    if(coastGround && kind==3 && i.color.w<.5) {
        float2 p=roadPoint;
        float2 st=float2(p.x+.35*floor(p.y/.76),p.y);
        float3 slab=aegis::tile_relief(st,float2(.70,.76),surfaceWidth.xz,.006,.012);
        float change=hash2(floor(st/float2(.70,.76)));
        float patch=noise2(p*.63+7.);
        float film=u.weather.z*smoothstep(.09,.88,patch+.31*(1.-slab.x));
        float tone=mix(.81,1.07,change)*(.70+.28*patch);
        float close=1.-smoothstep(.06,.36,span);
        base*=mix(.73,tone*mix(.39,1.,slab.x),close)*(1.-.44*film);
        rough=mix(.86,.32,film);
        n=normalize(n+float3(slab.y,0.,slab.z)*close);
    }
    if(district && carriageway) {
        // The aggregate scan supplies colour, roughness and normals. Keep
        // repairs, wheel wear and paint loss locked to the same world space.
        float grain=noise2(roadPoint*12.3);
        float repair=noise2(roadPoint*float2(.49,.23));
        float fissure=abs(verge-2.45-.46*noise2(roadPoint.yy*.47)
                          -.105*noise2(roadPoint*4.1)-.032*grain);
        float edge=min(fissure,abs(repair-.51)*5.);
        float line=1.-smoothstep(.003,.012+span*.22,edge);
        float resolved=1.-smoothstep(.025,.14,span);
        float lane=abs(abs(verge-3.65)-.79);
        float polish=1.-smoothstep(.09,.42,lane+.09*grain);
        float joint=resolved*line*smoothstep(.28,.62,noise2(roadPoint*.76));
        float patch=smoothstep(.51,.57,repair);
        base*=mix(.97,.71,patch)*(1.-.18*polish)*(1.-.65*joint);
        rough=clamp(rough+.09*patch-.12*polish,.23,.96);
        if(kind==8) {
            float loss=smoothstep(.53,.87,grain+.13*polish+.22*joint)*resolved;
            base=mix(base,float3(.074,.081,.083),loss*.71);
        }
    }
    if(district && kind==3 && verge>7.53 && verge<9.47 && i.world.y<.39 && geometricNormal.y>.45) {
        float2 path=float2(verge-7.76,roadPoint.y);
        float3 slab=aegis::tile_relief(path,float2(.74,.84),surfaceWidth.xz,.009,.017);
        float tint=hash2(floor(path/float2(.74,.84)));
        float damp=u.weather.z*(.55+.45*noise2(path*1.7));
        base*=mix(.35,.69+.31*tint,slab.x)*(1.-.43*damp);
        rough=mix(.85,.31,damp);
        n=normalize(n+float3(sign(roadPoint.x)*slab.y,0,slab.z));
    }
    if(district && (kind==1 || (kind>=25 && kind<=27)) && abs(geometricNormal.y)<.2) {
        float2 wall=float2(abs(geometricNormal.x)>.7 ? i.world.z : i.world.x,i.world.y);
        float streak=noise2(wall*float2(4.3,.43));
        float tide=1.-smoothstep(.28,1.36,wall.y-.35*streak);
        float rain=saturate(.54*u.weather.z+.28*tide);
        base*=mix(float3(1.),float3(.51,.54,.42),tide*(.41+.52*streak));
        base*=1.-rain*(.13+.37*smoothstep(.52,.84,streak));
        rough=mix(rough,.45,rain);
    }
    if(!plain && u.living.w>1. && kind==25 && abs(i.world.x-1183.5)<45. && abs(i.world.z-275.)<4.2) {
        float2 stucco=float2(i.world.x+i.world.z,i.world.y);
        float streak=noise2(stucco*float2(3.7,.37));
        float aggregate=noise2(stucco*34.)-.5;
        base*=.69+.39*streak+.28*aggregate*(1.-smoothstep(.01,.07,length(fwidth(stucco))));
        rough=mix(.86,.53,streak*u.weather.z);
    }
    if(kind==91) {
        float rib=abs(i.uv.x-.5);
        float vein=1.-smoothstep(.01,.045+fwidth(rib),rib);
        base*=mix(.78,1.14,i.uv.y)+.17*vein;
#if MR_LANDSCAPE
        if(region) {
            float3 span=abs(pixelX)+abs(pixelY);
            float2 leafUV=i.world.xz+float2(-.61,.84)*i.world.y;
            float patch=aegis_land::terrain_signal(leafUV*1.64,length(span)*2.3);
            float blades=aegis_land::terrain_signal(leafUV*float2(8.,16.),length(span)*21.);
            float gaps=aegis_land::terrain_signal(leafUV*4.65+patch,length(span)*5.6);
            float flecks=smoothstep(.36,.78,gaps+.44*(blades-.5));
            base*=mix(float3(.38,.48,.22),float3(1.84,1.58,.79),patch)*(.44+1.08*flecks);
            base=aegis_land::leaf_cluster(base,n,sun,i.world,length(span),u.weather.z);
            float weight=1.-smoothstep(.054,.34,length(span));
            n=normalize(n+.68*weight*float3(gaps-.5,blades-.5,patch-.5));
        }
#endif
        rough=mix(.64,.31,u.weather.z);
    }
    if(surfaceCutouts && u.quality.w>.5 && u.terrainWindow.z>u.terrainWindow.x
        && (kind==32 || kind==28)) {
        districtSoil(base,rough,i.world.xz,geometricNormal.y,length(abs(pixelX.xz)+abs(pixelY.xz)),u.weather.z);
    }
    if(surfaceCutouts && region && (kind==32 || kind==28)) {
        float2 p=i.world.xz;
#if MR_LANDSCAPE
        float3 regionalBase=base;
#endif
        float2 q=p+float2(13.*sin(p.y*.021),6.*sin(p.x*.023));
        float footprint=length(abs(pixelX.xz)+abs(pixelY.xz));
        float furrow=noise2(q*.19);
        float tide=(1.-smoothstep(-4.,-.6,i.world.y))*smoothstep(40.,350.,p.y);
#if MR_DISTRICT_DETAIL
        if(!enhanced) {
#elif MR_LANDSCAPE
        float fade=u.quality.x>=2. ? smoothstep(1.5,3.,footprint) : 0.;
        if(!enhanced || fade>0.) {
#else
        {
#endif
            float2 field=q/float2(65.,43.);
            float2 edge=(.5-abs(fract(field)-.5))*float2(65.,43.);
            float border=1.-smoothstep(.3,1.5+footprint,min(edge.x,edge.y));
            float crop=hash2(floor(field));
            float rows=sin(q.x*4.+q.y*.93)*(1.-smoothstep(.35,1.45,footprint));
            float farm=smoothstep(-2020.,-1810.,p.y)*(1.-smoothstep(-880.,-630.,p.y))
                *smoothstep(-1420.,-1130.,p.x)*(1.-smoothstep(980.,1300.,p.x))
                *smoothstep(.88,.995,n.y)*(1.-smoothstep(4.,20.,footprint));
            float3 plants=mix(float3(.076,.154,.037),float3(.46,.395,.114),crop);
            base=mix(base,plants*(1.+rows*.11-border*.29),farm*.79);
            float2 rockUV=float2(p.x*.036+p.y*.022,i.world.y*.043-p.x*.014);
            float2 dRock=abs(float2(pixelX.x*.036+pixelX.z*.022,pixelX.y*.043-pixelX.x*.014))
                         +abs(float2(pixelY.x*.036+pixelY.z*.022,pixelY.y*.043-pixelY.x*.014));
            float strata=mix(noise2(rockUV),.5,smoothstep(.45,1.5,length(dRock)));
            base*=.82+.24*noise2(p*.077)+.12*strata;
            float alpine=smoothstep(490.,800.,i.world.y);
            float drift=noise2(p*.018+i.world.y*float2(.008,-.012))+.35*strata;
            float ledge=smoothstep(.23,.72,n.y+drift*.34);
            float3 cliff=mix(float3(.069,.065,.058),float3(.26,.24,.22),strata);
            base=mix(base,mix(cliff,float3(.85,.91,.98),ledge),alpine);
            base*=1.+farm*.26*(furrow-.5);
            if(enhanced) {
                float2 mineral=rockUV*float2(3.,5.);
                float fleck=noise2(mineral)+.38*noise2(mineral*3.1);
                float granite=smoothstep(.14,.69,1.-n.y)*(1.-smoothstep(.37,.81,n.y)*alpine);
                float fissure=1.-smoothstep(.0,.13+length(dRock*float2(3.,5.)),abs(fleck-.54));
                base=mix(base,float3(.225,.189,.156)*(.62+.64*fleck-.3*fissure),granite*.78);
                float vegetation=smoothstep(.76,.99,n.y)*(1.-alpine)*(1.-tide);
                base*=mix(float3(1),mix(float3(.45,.69,.33),float3(1.1,1.13,.81),
                    smoothstep(.19,.84,noise2(p*.028))),vegetation);
            }
        }
        if(enhanced) {
#if MR_DISTRICT_DETAIL
            // Inside the paved core both the near and distant passes use
            // the same stone substrate. Do not evaluate field, beach and
            // cliff noise under it. Feather the edge under the pavement.
            float shoulder=max(abs(p.x-1184.)-46.,abs(p.y-291.)-10.);
            float soil=smoothstep(-.5,1.,shoulder);
            if(soil<1.) {
                base=float3(.22,.206,.178)*(.61+.68*furrow);
                rough=.78;
            }
            if(soil>0.) {
                float4 zone=aegis_land::field(p);
                // Suppress flooded strips where the settlement field marks
                // occupied land. One roof texel covers a four-metre square.
                if(hasRoofs && zone.y>.09) {
                    constexpr sampler fields(coord::normalized,address::clamp_to_zero,filter::linear);
                    float roof=roofField.sample(fields,p*roofUV.zw+roofUV.xy,level(0)).a;
                    zone.y*=1.-smoothstep(.0,.045,roof);
                }
                // Same water profile and 3.4 m terrace rise as RegionalAtlas.
                // Anchor contour selection to the shared terrain normals. The
                // close rock normal map is detail, not a new cliff exposure.
                float level=-4.+max(0.,-p.y-260.)*.012+12.*saturate((-p.y-2240.)/40.);
                auto land=aegis_land::contour_ground(float4(regionalBase,rough),i.world,geometricNormal,
                    abs(pixelX)+abs(pixelY),zone,level,u.weather.z,u.quality.x>=2.,3.4);
                base=mix(base,land.surface.rgb,soil);
                // Break broad exposed strata with the aggregate from the
                // plaster's mineral substrate. Project along two oblique
                // axes so gullies retain detail on near-vertical faces.
                if(arcadeMaps && geometricNormal.y<.88) {
                    constexpr sampler grit(coord::normalized,address::repeat,filter::linear,mip_filter::linear);
                    float3 U=float3(.008,.001,.004), V=float3(-.003,.01,.003);
                    float2 uv=float2(dot(i.world,U),dot(i.world,V));
                    float2 dx=float2(dot(pixelX,U),dot(pixelX,V));
                    float2 dy=float2(dot(pixelY,U),dot(pixelY,V));
                    float tone=arcadePaint.sample(grit,uv,gradient2d(dx,dy)).g;
                    base*=mix(1.,clamp(.36+tone*1.18,.47,1.21),soil*(1.-smoothstep(.53,.88,geometricNormal.y)));
                }
                rough=mix(rough,land.surface.a,soil);
                n=normalize(mix(n,land.normal+(n-geometricNormal)*.53,soil));
            }
#elif MR_LANDSCAPE
            if(fade<1.) {
                float4 zone=aegis_land::field(p);
                // Same water profile as RegionalAtlas.waterLevel, in metres.
                float level=-4.+max(0.,-p.y-260.)*.012+12.*saturate((-p.y-2240.)/40.);
                float4 land=aegis_land::terrain_surface(float4(regionalBase,rough),i.world,n,
                                                       abs(pixelX)+abs(pixelY),zone,level,u.weather.z);
                base=mix(land.rgb,base,fade);
                rough=mix(land.a,rough,fade);
            }
#endif
            // World-space precast aprons at the depot, station and coastal blocks.
            float2 port=abs(p-float2(1905.,377.))-float2(194.,43.);
            float2 rail=abs(p-float2(720.,-1250.))-float2(45.,24.);
            float2 city=abs(p-float2(1213.,231.))-float2(232.,57.);
            float edgeDist=min(max(port.x,port.y),min(max(rail.x,rail.y),max(city.x,city.y)));
            float apron=1.-smoothstep(-.45,.45+footprint,edgeDist+.45*furrow);
            if(apron>0.) {
#if MR_DISTRICT_DETAIL
                // Vary the construction, aggregate and traffic at the three
                // approaches. Metres in the map keep all reflection passes aligned.
                bool quay=max(port.x,port.y)<1.;
                bool station=max(rail.x,rail.y)<1.;
                float2 local=quay ? p-float2(1905.,377.) :
                             station ? p-float2(720.,-1250.) : p-float2(1213.,231.);
                float2 metres=station ? local.yx : local;
                float2 pitch=quay ? float2(5.5,7.) : station ? float2(.59,1.18) : float2(4.1,6.4);
                float2 slabUV=metres/pitch;
                if(station) slabUV.y+=.5*step(.5,fract(.5*slabUV.x));
                float2 edges=(.5-abs(fract(slabUV)-.5))*pitch;
                float line=(1.-smoothstep(.004,.014+footprint*.44,min(edges.x,edges.y)))*
                           (1.-smoothstep(.018,.18,footprint));
                float2 rut=abs(fract((metres+.13*furrow)/float2(9.,7.))-.5);
                float tracks=1.-smoothstep(.09,.3+footprint,abs(rut.y*7.-.92));
                float3 stone=station ? float3(.259,.217,.164) : quay ? float3(.191,.179,.162) :
                                                                        float3(.12,.119,.115);
                float4 patch=aegis_land::patched_surface(float4(stone,.78),metres,footprint,u.weather.z,tracks);
                float grime=.75+.32*furrow+.18*hash2(floor(slabUV));
                float3 slab=patch.rgb*(grime-.32*line-(station?.035:.19)*tracks);
                if(arcadeMaps && footprint<.48) {
                    auto pores=aegis_land::sample_relief(arcadeFlagstone,arcadeJoints,p*.123,
                                                          pixelX.xz*.123,pixelY.xz*.123);
                    float strength=1.-smoothstep(.18,.48,footprint);
                    slab*=mix(1.,clamp(.58+dot(pores.pigment,float3(.75,1.24,.34)),.54,1.5),strength);
                    n=aegis_land::relief_normal(n,float3(1,0,0),float3(0,0,1),pores.slope,
                                                 strength*apron*(station?.71:.31));
                }
                if(quay) {
                    // Faded paint around the cargo unloading area.
                    float paint=1.-smoothstep(.043,.076+footprint,abs(abs(local.y)-9.4));
                    float shortMark=1.-smoothstep(.04,.07+footprint,abs(fract(local.x/3.2)-.5)*3.2);
                    paint=max(paint,shortMark*(1.-smoothstep(1.1,1.3,abs(abs(local.y)-10.5))));
                    slab=mix(slab,float3(.59,.34,.062),paint*grime*(1.-smoothstep(.09,.43,footprint))*.77);
                }
                yardFilm=apron*saturate((.76-patch.a)*1.45)*u.weather.z;
                rough=mix(rough,patch.a,apron);
#else
                float2 tile=p/float2(3.,4.);
                float2 seam=(.5-abs(fract(tile)-.5))*float2(3.,4.);
                float joint=1.-smoothstep(.009,.021+footprint,min(seam.x,seam.y));
                float detail=1.-smoothstep(.08,.85,footprint);
                float wear=detail*(hash2(floor(tile))*.16-.38*joint+.28*(noise2(p*6.)-.5));
                float wet=u.weather.z*smoothstep(.19,.8,furrow);
                float3 slab=float3(.28,.264,.23)*(.69+.35*furrow+wear)*(1.-.52*wet);
#if MR_LANDSCAPE
                // Patch repairs, wheel scuffing, lateral seams and grass in the joints.
                float age=aegis_land::terrain_signal(p*.127,footprint*.127);
                float grit=aegis_land::terrain_signal(p*2.49,footprint*2.49);
                float grime=smoothstep(.33,.79,.67*age+.33*grit);
                float seal=1.-smoothstep(.025,.17+.35*footprint,min(seam.x,seam.y));
                float3 patina=mix(float3(.132,.099,.075),float3(.066,.102,.042),seal);
                slab=mix(slab,patina,(.55+.27*seal*detail)*grime);
                slab*=.84+.28*grit;
                wet=saturate(wet*(.48+age));
#endif
                rough=mix(rough,.78-.56*wet,apron);
#endif
                base=mix(base,slab,apron);
            }
        }
#if MR_LANDSCAPE
        // Keep the material in map space, including mirror and seam passes.
        // The short band at the kerb and the slot drain remain independent.
        float flags=0.;
        float2 flagSlope=0.;
        float stoneRough=rough;
        if(arcadeMaps && showcase && p.y>278.78 && p.y<290.08) {
            float2 origin=p-float2(1140.,279.);
            float across=abs(p.x-1183.5);
            flags=(1.-smoothstep(43.3,44.1,across))*smoothstep(278.78,279.06,p.y)
                 *(1.-smoothstep(289.76,290.08,p.y));
            if(flags>0.) {
                float2 repeatMetres=float2(3.72,3.0);
                float2 uv=origin/repeatMetres;
                auto slate=aegis_land::sample_relief(arcadeFlagstone,arcadeJoints,uv,
                                      pixelX.xz/repeatMetres,pixelY.xz/repeatMetres);
                // A narrow row of header stones edges the planter strip.
                float header=1.-smoothstep(.11,.15+min(.15,footprint),abs(p.y-288.55));
                float traffic=smoothstep(.4,1.9,p.y-279.)*(1.-smoothstep(283.2,285.,p.y));
                float ochre=noise2(p*.48);
                float3 basalt=slate.pigment*mix(float3(.74,.82,.87),float3(1.23,1.12,.95),ochre);
                basalt*=(.68+.54*furrow+.18*traffic)*(.52+.48*slate.cavity);
                basalt=mix(basalt,basalt*float3(1.38,1.16,.81),header);
                base=mix(base,basalt,flags);
                stoneRough=clamp(slate.roughness-.19*traffic,.42,.95);
                flagSlope=slate.slope*(.82*(1.-smoothstep(.045,.28,footprint)));
            }
        }
#endif
        if(!plain && u.living.w>1. && abs(p.x-1183.5)<48. && abs(p.y-280.)<14.) {
            // Contact falloff around the eight masonry plinths and planted seats.
            float local=p.x-clamp(round((p.x-1145.)/11.),0.,7.)*11.-1145.;
            float2 wall=max(abs(float2(local,p.y-275.))-float2(4.95,4.),0.);
            float2 seat=max(abs(float2(local,p.y-287.))-float2(2.1,.86),0.);
            float gap=min(length(wall),length(seat));
            float contact=1.-smoothstep(0.,.95,gap);
            float awning=1.-smoothstep(.5,2.8,length(wall));
            float drain=abs(p.y-285.);
            float grate=(1.-smoothstep(.082,.13+footprint,drain))
                *(1.-smoothstep(.05,.25,footprint))*(1.-smoothstep(42.,46.,abs(p.x-1183.5)));
            base*=1.-.53*contact-.16*awning;
            base=mix(base,float3(.047,.042,.033)*(.8+.56*sin(p.x*57.)),grate);
            rough=mix(rough,.39,grate);
        }
        if(market) {
            // Use the same 1k linear roughness and tangent normals as the road kit.
            constexpr sampler stone(coord::normalized,address::repeat,filter::linear,mip_filter::linear,max_anisotropy(4));
            float2 st=p*.26;
            float4 grain=paving.sample(stone,st);
            float3 relief=asphaltNormal.sample(stone,st).xyz*2.-1.;
            float shoulder=abs(p.y-297.);
            float ends=abs(p.x-1184.);
            float lane=1.-smoothstep(.0,.12+footprint,max(shoulder-6.94,ends-54.));
            float margin=1.-smoothstep(52.,58.,ends);
            float sidewalk=margin*smoothstep(270.,277.,p.y)*(1.-smoothstep(305.,309.,p.y));
            float aa=.022+min(footprint,.4);
            float track=abs(abs(shoulder-3.4)-.79);
            float wear=1.-smoothstep(.05,.45+aa,track);
            float stripe=1.-smoothstep(.063,.063+aa,abs(shoulder-6.36));
            stripe+= (1.-smoothstep(.054,.054+aa,shoulder))*step(.48,fract(p.x/5.));
            stripe*=smoothstep(0.,.55,grain.a)*(1.-smoothstep(.08,.35,footprint));
            float3 tar=grain.rgb*(.49+.16*furrow-.13*wear);
#if MR_DISTRICT_DETAIL
            if(lane>0.) {
                tar=aegis_land::patched_surface(float4(tar,.78),p,footprint,u.weather.z,wear).rgb;
                float marking=aegis_land::terrain_signal(p*6.3,footprint*6.3);
                stripe*=smoothstep(.12,.56,marking);
                // Double edge line and a short zebra crossing at the western approach.
                float crossing=1.-smoothstep(1.65,1.83+aa,abs(p.x-1156.));
                float bars=aegis_land::stripe_coverage((p.y-297.)/1.08,.48,footprint/1.08);
                stripe=max(stripe,bars*crossing*(1.-smoothstep(5.72,6.,shoulder))*(.41+.57*marking));
            }
#endif
            tar=mix(tar,float3(.8,.68,.38),stripe*.85);
            float kerb=1.-smoothstep(.13,.13+aa,abs(shoulder-6.86));
            float paint=step(.5,fract(p.x*.62));
            tar=mix(tar,mix(float3(.033),float3(.67,.51,.21),paint),kerb);
            float3 walk=base*clamp(.49+grain.rgb*2.3,.5,1.57);
#if MR_LANDSCAPE
            // Avoid printing the old asphalt repeat onto the stone courses.
            walk=mix(walk,base,flags);
#endif
            base=mix(base,mix(walk,tar,lane),sidewalk);
            if(showcase) {
                // Soil displaced from the planting strip, caught against the
                // outer edge of the drainage channel and washed down the slope.
                float bay=clamp(round((p.x-1145.)/11.),0.,7.);
                float along=p.x-(1145.+11.*bay);
                float runout=smoothstep(284.82,285.24,p.y)*(1.-smoothstep(286.1,287.35,p.y));
                float bed=1.-smoothstep(1.4,2.42,abs(along+.19*furrow));
                float sediment=runout*bed*smoothstep(.18,.69,grain.r+furrow*.47);
                float4 silt=aegis::deposit_layer(float4(base,rough),float4(.119,.083,.046,.96),
                                                  sediment,sediment*u.weather.z,.36);
                base=silt.rgb;
                rough=silt.a;
            }
            float gutter=abs(p.y-285.);
            float drain=1.-smoothstep(.09,.76,gutter);
            float canopy=1.-smoothstep(279.9,281.7,p.y);
            // Local low spots collect water before the surrounding aggregate.
            float depression=.31+.51*noise2(p*.77)+.24*furrow-.09*lane*wear;
            depression+=.19*noise2(p*2.3)+.12*noise2(p*.19);
            float2 film=aegis::rain_fill(.79*u.weather.z*sidewalk,depression,max(drain,canopy),.055+footprint*.3);
            if(surfaceStudy && showcase)
                film=aegis::drained_film(.79*u.weather.z*sidewalk,depression,canopy,drain,.055+footprint*.3,0.);
            standing=film.y;
            base*=1.-.37*film.x;
            rough=mix(rough,clamp(grain.a,.32,.94),sidewalk*(showcase ? .81 : 1.));
#if MR_LANDSCAPE
            rough=mix(rough,mix(stoneRough,.28,film.x),flags);
            if(showcase && flags<1.) {
#else
            if(showcase) {
#endif
                // Chipped edges collect mineral dust on the walkway. Band
                // limit fine cracks so they disappear before subpixel crawl.
                float2 slab=fract(p/float2(3.,4.))*float2(3.,4.);
                float2 nearest=min(slab,float2(3.,4.)-slab);
                float edge=min(nearest.x,nearest.y);
                float chip=1.-smoothstep(.006,.018+aa,edge-.045*(grain.b-.37));
                // A short angular split starts at a real slab joint. Vary
                // orientation and length per slab instead of tracing isolines.
                float seed=hash2(floor(p/float2(3.,4.)));
                float2 corner=select(slab,float2(3.,4.)-slab,fract(seed*float2(23.,47.))>.5);
                float crosscut=corner.y-(.19+seed*.78+corner.x*(.26+.57*seed));
                float strike=abs(crosscut+.055*abs(fract(corner.x*3.6)-.5)+.066*(grain.r-.5));
                float cracks=(1.-smoothstep(.002,.004+footprint,strike))
                    *(1.-smoothstep(.09,.44,corner.x))*smoothstep(.45,.87,seed);
                float mask=sidewalk*(1.-lane)*(1.-smoothstep(.014,.061,footprint));
#if MR_LANDSCAPE
                mask*=1.-flags;
#endif
                float4 deposit=aegis::deposit_layer(float4(base,rough),float4(.045,.033,.024,.86),
                    mask*(.32*chip+.36*cracks),0.,.24);
                base=deposit.rgb;
                rough=deposit.a;
            }
            rough=mix(rough,.09,standing);
            if(showcase) {
#if MR_LANDSCAPE
            // Retained water stays reflective after a shower. Ring impulses
            // stop with the rain. Two offset lattices break up the repeat.
            if(u.weather.y>0. && standing>0. && footprint<.055) {
                float2 drops=0.;
                for(int k=0;k<2;++k) {
                    float2 cell=p*1.8+float2(.43,.51)*float(k);
                    float seed=hash2(floor(cell)+float(k)*13.);
                    float age=fract(u.weather.w*(1.65+.82*seed)+seed);
                    float2 jitter=float2(seed,hash2(floor(cell)+23.))-.5;
                    float2 offset=(fract(cell)-.5)/1.8-jitter*.084;
                    drops+=aegis::drop_slope(offset,age,footprint);
                }
                drops*=standing*u.weather.y*(1.-canopy);
                n=normalize(n-float3(drops.x,0,drops.y));
            }
#else
            // Drops expand over puddles. Use local cells so far-field
            // coordinates cannot move the phase when the camera turns.
            float2 drop=p*2.8;
            float age=fract(u.living.y*1.45+hash2(floor(drop)));
            float2 delta=fract(drop)-.5;
            float radius=length(delta);
            float ring=1.-smoothstep(.01,.048,abs(radius-age*.43));
            float visibility=1.-smoothstep(.008,.085,footprint);
            n=normalize(n+float3(delta.x,0,delta.y)*ring*(1.-age)*standing*visibility*.32);
#endif
        }
        float2 ripple=aegis::wave_gradient(p,float2(7.,-16.),u.living.y*5.,.0006,footprint);
            float2 bump=relief.xy*float2(.48,-.48);
#if MR_LANDSCAPE
            bump=mix(bump,flagSlope,flags);
#endif
            float2 xy=mix(bump,ripple,standing)*sidewalk;
            n=normalize(n+float3(xy.x,0,xy.y));
        }
#if MR_LANDSCAPE
#if MR_DENSE_COAST
        // Painted on the exact terrain triangles used by wheels and feet.
        // One approach from the arterial, three through streets, a back lane
        // and a continuous sheltered pavement beside the palms.
        if (p.x>1058. && p.x<1310. && p.y>96. && p.y<395.) {
            float aa=clamp(footprint,.023,.6);
            float3 dx=abs(p.x-float3(1106.,1193.,1293.));
            float cross=max(min(dx.y,dx.z),max(297.-p.y,p.y-369.));
            float north=min(cross,max(dx.x,p.y-369.));
            float south=max(abs(p.y-369.),abs(p.x-1199.5)-93.5);
            float passage=max(abs(p.y-297.),max(abs(p.x-1199.5)-93.5,55.-abs(p.x-1184.)));
            float road=min(north,min(south,passage));
            float fringe=min(road-6.25,max(abs(p.y-317.)-13.2,abs(p.x-1185.)-121.));
            // Recessed arcades run to the shop plinth. The western
            // forecourt is deeper than the road's ordinary sidewalk.
            float backs=max(abs(p.y-369.)-9.4,abs(p.x-1174.)-113.);
            float court=max(abs(p.y-385.)-10.3,abs(p.x-1124.)-63.);
            fringe=min(fringe,min(backs,court));
            float cover=1.-smoothstep(-aa,.3+aa,fringe);
            float stripe=1.-smoothstep(.054,.054+aa,road);
            stripe*=step(.52,fract((north<south && north<passage?p.y:p.x)*.214))*smoothstep(4.,8.,max(north,min(south,passage)));
            float kerb=1.-smoothstep(.09,.12+aa,abs(road-3.84));
            float4 grain=paving.sample(tile,p*.29,gradient2d(pixelX.xz*.29,pixelY.xz*.29));
            float wear=1.-smoothstep(.06,.44+aa,abs(abs(road-1.93)-.74));
            float4 tar=aegis_land::patched_surface(float4(grain.rgb*(.5-.14*wear),.78),p,footprint,u.weather.z,wear);
            float3 ochre=mix(float3(.033),float3(.66,.45,.14),step(.48,fract((p.x+p.y)*.56)));
            float paint=smoothstep(.13,.62,grain.a)*(1.-smoothstep(.11,.72,aa));
            tar.rgb=mix(tar.rgb,ochre,kerb*paint);
            tar.rgb=mix(tar.rgb,float3(.74,.63,.4),stripe*paint);
            float2 slab=abs(fract(p*float2(.81,1.47))-.5);
            float joint=smoothstep(.46-aa,.5+aa,max(slab.x,slab.y))*(1.-smoothstep(.04,.28,aa));
            float paved=1.-smoothstep(4.-aa,4.15+aa,road);
            if(cover>0.) {
                float2 span=float2(4.56,3.2);
                aegis_land::ReliefSurface slate={float3(.27,.24,.21)*(.72+grain.r),float2(0.),.9,.8};
                if(arcadeMaps) {
                    slate=aegis_land::sample_relief(arcadeFlagstone,arcadeJoints,p/span,
                                                     pixelX.xz/span,pixelY.xz/span);
                }
                float stains=aegis_land::terrain_signal(p*.42,footprint*.42);
                float wearEdge=1.-smoothstep(.02,.25+aa,abs(road-4.37));
                float slats=aegis_land::stripe_coverage((north<south?p.y:p.x)*6.2,.55,footprint*6.2);
                float3 walk=slate.pigment*mix(float3(.82,.94,.96),float3(1.48,1.25,1.05),stains);
                walk*=.59+.39*slate.cavity+.36*grain.r-.19*joint;
                walk=mix(walk,float3(.048+.061*slats),wearEdge);
                float damp=u.weather.z*smoothstep(.04,.56,stains+.28*wearEdge);
                float mineral=clamp(slate.roughness-.5*damp,.14,.96);
                base=mix(base,mix(walk*(1.-.43*damp),tar.rgb,paved),cover);
                rough=mix(rough,mix(mineral,tar.a,paved),cover);
                float2 bump=slate.slope*(1.-smoothstep(.045,.31,footprint))*(1.-paved)*cover*(.86-.53*damp);
                n=normalize(n+float3(bump.x,0.,bump.y));
            }
        }
#endif
        // Both service road ends have a turning circle with flush painted rings.
        float2 bulb=float2(abs(p.x-1184.)-54.,p.y-297.);
        float radial=length(bulb);
        if(radial<11.5) {
            float width=clamp(footprint*.58,.023,.61);
            float mouth=smoothstep(-7.5,-5.7,bulb.x);
            float blend=mouth*(1.-smoothstep(9.9-width,9.9+width,radial));
            float fringe=1.-smoothstep(10.1-width,11.45,radial);
            float4 grit=paving.sample(tile,p*.26,gradient2d(pixelX.xz*.26,pixelY.xz*.26));
            float track=1.-smoothstep(.0,.67+width,abs(radial-6.3));
            float3 asphalt=grit.rgb*(.53+.12*furrow-.13*track)*(1.-.42*u.weather.z);
            float marking=1.-smoothstep(.085,.105+width,min(abs(radial-3.3),abs(radial-9.36)));
            float zipper=aegis_land::stripe_coverage(radial*.71,.36,footprint*.71);
            float island=1.-smoothstep(2.93-width,2.93+width,radial);
            float3 yellow=float3(.83,.51,.089)*(.66+.38*grit.r);
            asphalt=mix(asphalt,yellow,saturate(marking*.81+island*zipper*.7));
            base=mix(base,float3(.21,.197,.174)*(.6+grit.r),mouth*fringe);
            base=mix(base,asphalt,blend);
            rough=mix(rough,.73-.47*u.weather.z,blend);
        }
#endif
        base*=1.-.34*tide;
        rough=mix(rough,.35,tide);
    }
    if(showcase && (kind==11 || kind==25 || kind==26 || kind==1 || kind==32)) {
        // A one-metre periodic lime/oxide sample. Orient the packed slopes
        // in the major surface plane and reduce bump on polished flooring.
        float3 axis=abs(geometricNormal);
        bool horizontal=axis.y>.7;
        float3 along=axis.x>.7?float3(0,0,1):float3(1,0,0);
        float3 across=horizontal?float3(0,0,1):float3(0,1,0);
        float2 uv=float2(dot(i.world,along),dot(i.world,across));
#if MR_LANDSCAPE
        float2 planeX=float2(dot(pixelX,along),dot(pixelX,across));
        float2 planeY=float2(dot(pixelY,along),dot(pixelY,across));
        float4 finish=mineralMap.sample(tile,uv,gradient2d(planeX,planeY));
#else
        float4 finish=mineralMap.sample(tile,uv);
#endif
        float relief=(kind==11?.23:.72)*(1.-standing);
        n=normalize(n+((finish.x-.502)*along+(finish.y-.502)*across)*relief);
        base*=.72+.52*finish.b;
        rough=mix(rough,finish.a,relief*.59);
        if(!horizontal && !inShop) {
            float streak=noise2(uv*float2(5.,.27));
            float patina=(1.-smoothstep(.05,.91,room.y-.42*streak))*streak;
            float salt=smoothstep(.39,.86,finish.b)*smoothstep(.14,.52,patina);
            float4 worn=aegis::deposit_layer(float4(base,rough),float4(.32,.28,.21,.94),salt,patina*u.weather.z,.4);
            base=worn.rgb*mix(float3(1),float3(.41,.45,.29),patina);
            rough=worn.a;
        }
        if(kind==11) {
            float border=abs(abs(room.x)-3.19);
#if MR_LANDSCAPE
            float band=1.-smoothstep(.025,.04+length(abs(planeX)+abs(planeY)),border);
#else
            float band=1.-smoothstep(.025,.04+length(fwidth(uv)),border);
#endif
            base*=1.-.64*band;
        }
    }
    bool atelier=fiberLighting && showcase && silk && abs(room.x)<4.95 &&
                 room.z> -7.75 && room.z<1.96 && room.y<4.2;
    float foil=0.;
    if(fiberLighting && kind==92) {
#if MR_LANDSCAPE
        float4 weaveMap=albedo.sample(tile,i.uv,gradient2d(texX,texY));
#else
        float4 weaveMap=albedo.sample(tile,i.uv);
#endif
        // The dye recipe selects a weave while the woven selvage stays
        // continuous. Filter the overlaid thread patterns at street distance.
        float2 uv=i.uv;
        float2 edge=min(uv,1.-uv);
        float border=1.-smoothstep(.098,.124,min(edge.x,edge.y*1.66));
        float2 phase=uv*float2(6.,14.);
#if MR_LANDSCAPE
        float2 aa=(abs(texX)+abs(texY))*float2(6.,14.);
#else
        float2 aa=fwidth(phase);
#endif
        float lod=1.-smoothstep(.15,.72,max(aa.x,aa.y));
        float2 cell=abs(fract(phase)-.5);
        float diamond=1.-smoothstep(.034,.066+aa.x,abs(cell.x+cell.y-.38));
        float stripe=1.-smoothstep(.07,.115+aa.y,abs(fract(phase.y+cell.x)-.5));
        float pattern=base.r>2.*base.g ? mix(.14,diamond,lod) :
                      base.b>base.g ? mix(.14,stripe,lod) :
                      base.r>base.g ? .035 : weaveMap.g;
        foil=mix(pattern,weaveMap.g,border);
        base=mix(base*weaveMap.r*1.56,float3(.83,.49,.135),foil);
        rough=weaveMap.a;
        n=normalize(n+cross(float3(0,1,0),n)*(weaveMap.b-.5)*.45);
#if MR_LANDSCAPE
    } else if(kind==93) {
        // This opaque finish stays resident beyond the shop lighting radius.
        // One padded horizontal strip per address. The narrower existing
        // silk panel reads the centre of its own strip. Clamp LOD before
        // another shop's lettering could bleed in at distance.
        float bay=clamp(round((i.world.x-1145.)/11.),0.,7.);
        float width=bay==2. ? .36 : .98;
        float2 uv=float2(.5+(i.uv.x-.5)*width,(bay+mix(.97,.03,i.uv.y))*.125);
        float2 scale=float2(width,-.1175);
        constexpr sampler enamelSample(coord::normalized,address::clamp_to_edge,
                            filter::linear,mip_filter::linear,max_anisotropy(4),lod_clamp(0.,4.));
        float3 enamel=albedo.sample(enamelSample,uv,gradient2d(texX*scale,texY*scale)).rgb;
        float ink=smoothstep(.28,.76,enamel.r);
        float dust=aegis_land::terrain_signal(i.world.xy*11.,length(abs(pixelX)+abs(pixelY))*11.);
        foil=ink*(.49+.50*dust);
        base=enamel*(.79+.37*dust);
        rough=mix(.59,.31,foil);
#else
    } else if(fiberLighting && kind==93) {
        float4 enamel=albedo.sample(tile,i.uv);
        base=enamel.rgb;
        foil=enamel.a;
        rough=mix(.62,.28,foil);
#endif
    } else if(atelier && (kind==7 || kind==5 || kind==6)) {
        float2 uv=float2(abs(n.x)>.7 ? room.z : room.x, abs(n.y)>.7 ? room.z : room.y);
        float waviness=noise2(uv*float2(2.,6.));
        float grain=noise2(float2(uv.x*7.,uv.y*98.+waviness*3.));
#if MR_LANDSCAPE
        float3 width=abs(pixelX)+abs(pixelY);
        float2 plane=float2(abs(n.x)>.7 ? width.z : width.x, abs(n.y)>.7 ? width.z : width.y);
        float detail=1.-smoothstep(.004,.029,length(plane));
#else
        float detail=1.-smoothstep(.004,.029,length(fwidth(uv)));
#endif
        float salt=smoothstep(.54,.8,noise2(uv*float2(5.,1.4))+.16*grain*detail);
        float toe=1.-smoothstep(.04,.35,room.y);
        base*=.85+.22*waviness+detail*(grain-.5)*.5;
        base=mix(base,float3(.38,.26,.14),salt*(.09+.49*toe));
        rough=mix(.34,.79,salt*.7+toe*.3);
    }
    // Local axes align grain with the face, independent of either shop's tint.
    if(surfaceStudy && showcase && abs(room.x)<4.96 && room.z> -7.8 && room.z<1.96 &&
       room.y<4.12 && (kind==7 || kind==11 || kind==5 || kind==1)) {
        bool wood=kind==7 || kind==5;
        float4 substrate=wood ? u.timber : u.stone;
        float4 patina=wood ? u.timberLayer : u.stoneLayer;
        float4 detail=wood ? u.timberDetail : u.stoneDetail;
        float3 axisU=abs(geometricNormal.x)>.7 ? float3(0,0,1) : float3(1,0,0);
        float3 axisV=abs(geometricNormal.y)>.7 ? float3(0,0,1) : float3(0,1,0);
        float2 coord=float2(dot(room,axisU),dot(room,axisV));
        float2 du=float2(dot(pixelX,axisU),dot(pixelX,axisV));
        float2 dv=float2(dot(pixelY,axisU),dot(pixelY,axisV));
        float footprint=length(abs(du)+abs(dv));
        float2 uv=coord*detail.z;
        float4 mineral=mineralMap.sample(tile,uv,gradient2d(du*detail.z,dv*detail.z));
        float warp=noise2(uv*float2(2.,3.));
        float signal=noise2(float2(uv.x*2.,uv.y*62.+warp*3.));
        float fade=1.-smoothstep(.006,.042,footprint*detail.z);
        float grain=wood ? mix(warp,signal,.72*fade) : mineral.b;
        float2 grid=fract(coord*1.8)-.5;
        float seams=min(abs(grid.x),abs(grid.y));
        float grout=wood ? 0. : 1.-smoothstep(.003,.009+footprint,seams);
        float salt=(1.-smoothstep(.02,.65,room.y))*smoothstep(.23,.84,warp);
        float mask=saturate(.31*grain+salt+.68*grout);
        float4 finish=aegis::deposit_layer(substrate,patina,mask*detail.x,
                           u.weather.z*smoothstep(-.1,.62,room.z),detail.w);
        // Slopes in the cooked map remain defined at material and room edges.
        float2 bevel=abs(grid.x)<abs(grid.y) ? float2(sign(grid.x),0) : float2(0,sign(grid.y));
        float2 slope=(mineral.rg-.502)*detail.z*160.+bevel*grout*(1.-grout)*320.;
        n=aegis::height_normal(n,axisU,axisV,slope*detail.y*fade);
        float3 tint=kind==5 ? base : mix(base,finish.xyz,.54);
        base=tint*(.69+.55*grain)*(1.-.38*grout);
        rough=finish.w;
    }
    float wetRoad=(kind==2 || kind==8) ? u.weather.z : 0.;
    float pool=0.;
    if(wetRoad>0.) {
        float wear=noise2(i.world.xz*float2(.85,.36))*.7+.3*noise2(i.world.xz*2.2);
        pool=smoothstep(.50,.76,wear+.10*smoothstep(4.7,7.5,abs(i.world.x)));
        if(district) {
            // Same 16 metre spacing as the grate mesh. Sheet water drains
            // locally while tyre depressions and patched asphalt retain it.
            float dz=abs(fract((roadPoint.y+116.)/16.+.5)-.5)*16.;
            float drain=1.-smoothstep(.18,1.05,length(float2(verge-7.26,dz)));
            drain*=1.-smoothstep(116.4,117.2,abs(roadPoint.y));
            float rut=1.-smoothstep(.08,.32,abs(abs(verge-3.65)-.79));
            float basin=.7*wear+.3*noise2(roadPoint*float2(1.2,.33)+3.21);
            float elevation=max(0.,1.108-basin-.24*gutter-.12*rut+.6*drain);
            pool=aegis::film_coverage(.55*wetRoad,elevation,.055+span*.27);
            rough=mix(rough,.11,pool);
        } else if(regionalDeck) {
            pool=aegis::film_coverage(.58*wetRoad,1.08-wear-.21*wheelPath,.066+span*.29);
        }
        if(district || regionalDeck) {
            float2 cell=floor(roadPoint*2.);
            float seed=hash2(cell);
            float2 offset=(fract(roadPoint*2.)-.5)*.5-.078*(float2(seed,hash2(cell+17.))-.5);
            float age=fract(u.weather.w*2.4+seed);
            impact=aegis::drop_slope(offset,age,span)*u.weather.y*pool;
        }
        base*=1.-(.19+.20*pool)*wetRoad;
        rough=mix(rough,.16+.16*noise2(i.world.xz*.58),wetRoad);
        if(kind==2) n=normalize(mix(n,geometricNormal,wetRoad*(.25+.72*pool)));
    }
    if((district && carriageway) || regionalDeck) {
        n=normalize(n+float3(impact.x,0,impact.y));
        rough=mix(rough,.095,pool*wetRoad);
    }
    // Ground is an opaque upper surface. At a grazing angle a bump can face
    // away from the camera without exposing the underside of the hillside.
#if MR_LANDSCAPE
    if(showcase && kind==5 && i.world.z>278.8 && i.world.z<280.92 &&
       room.y>2.48 && room.y<3.26) {
        // Canvas runs down to the valance. Each sewn join traps a narrow
        // band of dirt while the exposed leading fold dries more slowly.
        float bay=round((i.world.x-1145.)/11.);
        float across=i.world.x-(1145.+bay*11.);
        float width=length(abs(pixelX)+abs(pixelY));
        float fall=i.world.z-278.82+max(0.,2.71-room.y);
        float seam=aegis_land::stripe_coverage(across/.64+.5,.028,
                    (abs(pixelX.x)+abs(pixelY.x))/.64);
        float wash=aegis_land::terrain_signal(float2(across*3.8,fall*.7),width*3.8);
        float hem=smoothstep(1.89,2.08,fall+.13*wash);
        base*=1.06-.27*seam-.26*wash-.25*hem*(.46+u.weather.z);
        rough=mix(.79,.48,hem*u.weather.z);
    }
    if(region && !farCrown && (kind==1 || kind==5 || kind==6 || (kind>=25 && kind<=27))) {
        float wear=aegis_land::field(i.world.xz).z;
        float pixel=length(abs(pixelX)+abs(pixelY));
        float4 wall=aegis_land::wall_finish(float4(base,rough),i.world,geometricNormal,
                                             pixel,wear,u.weather.z);
        if(arcadeMaps && (MR_DISTRICT_DETAIL || showcase) && !inShop && abs(geometricNormal.y)<.4 &&
           (kind==1 || kind==25 || kind==26 || kind==27 || kind==5) && pixel<.82) {
            // Limewash sheds in irregular chips. Water follows the pier edges.
            float3 tangent=normalize(cross(float3(0,1,0),geometricNormal));
            float3 down=float3(0,-1,0);
            float bay=round((i.world.x-1145.)/11.);
            if(!market) bay=round(dot(i.world,geometricNormal));
            float2 repeatMetres=market ? float2(3.72,3.1) : float2(5.7,4.69);
            float2 metres=float2(dot(i.world,tangent),-i.world.y);
            float2 textureUV=metres/repeatMetres+float2(.173*bay,.097*bay);
            float2 dx=float2(dot(pixelX,tangent),-pixelX.y)/repeatMetres;
            float2 dy=float2(dot(pixelY,tangent),-pixelY.y)/repeatMetres;
            auto patina=aegis_land::sample_relief(arcadePaint,arcadeChips,textureUV,dx,dy);
            float intensity=dot(patina.pigment,float3(.213,.715,.072));
            float loss=1.-smoothstep(.26,.58,intensity);
            float depth=(kind==5 ? .49 : kind==27 ? .72 : .95)*(1.-smoothstep(.29,.82,pixel));
            float3 render=wall.rgb*clamp(patina.pigment/float3(.78,.65,.51),.22,1.36);
            float3 mortar=float3(.21,.146,.102)*(.45+intensity);
            render=mix(render,mortar,loss*.71)*(.44+.56*patina.cavity);
            wall.rgb=mix(wall.rgb,render,depth);
            wall.a=mix(wall.a,patina.roughness,.65*depth*(1.-.77*u.weather.z));
            n=aegis_land::relief_normal(n,tangent,down,patina.slope,.86*depth);
        }
        if(!market && kind>=25 && abs(geometricNormal.y)<.65 && pixel<1.6 && mineralMap.get_width()>1) {
            float3 tangent=normalize(cross(float3(0,1,0),geometricNormal));
            float3 upright=cross(geometricNormal,tangent);
            float2 metres=float2(dot(i.world,tangent),i.world.y);
            float2 dx=float2(dot(pixelX,tangent),pixelX.y);
            float2 dy=float2(dot(pixelY,tangent),pixelY.y);
            float2 phase=floor(dot(i.world,geometricNormal)*2.)*float2(.157,.097);
            float4 detail=mineralMap.sample(tile,metres*.5+phase,gradient2d(dx*.5,dy*.5));
            float4 worn=aegis_land::weathered_render(wall,detail,metres,pixel,.44+.56*wear,u.weather.z);
            float resolve=1.-smoothstep(.62,1.6,pixel);
            wall=mix(wall,worn,resolve);
            float2 slope=(detail.xy-.502)*(.61*(1.-smoothstep(.012,.34,pixel)));
            n=normalize(n+tangent*slope.x+upright*slope.y);
        }
        base=wall.rgb;
        rough=wall.a;
        // Integer courses on settlement shells, with a closed weathered
        // foundation below zero. Filter the rails before they turn subpixel.
        if(kind==25 && i.uv.x < -4000. && i.uv.y>=0.) {
            float2 bay=float2(i.uv.x+4096.,i.uv.y);
            float2 sheet=fract(bay);
            float2 edge=abs(sheet-.5);
            float aa=clamp(.21*length(abs(pixelX)+abs(pixelY)),.005,.45);
            float2 width=abs(texX)+abs(texY);
            float transom=aegis_land::stripe_coverage(bay.x-.5,.042,width.x);
            float2 wallID=float2(round(i.color.w),17.);
            float profile=hash2(wallID+181.);
            float french=step(.69,profile);
            float2 recess=mix(float2(.29,.25),float2(.35,.37),french);
            float2 aperture=1.-smoothstep(recess-aa,recess+aa,edge);
            float pane=aperture.x*aperture.y;
            float variation=hash2(floor(bay)+wallID);
            float band=smoothstep(.414-aa,.474+aa,edge.y);
            float fine=1.-smoothstep(.054,.33,aa);
            float blind=step(.51,variation)*smoothstep(.22,.26,sheet.y+.47*variation-.54);
            float3 interior=mix(float3(.018,.025,.029),float3(.176,.254,.309),variation);
            interior=mix(interior,float3(.38,.31,.23),.65*blind);
            // A recessed loggia has a dark soffit, an open sash and a slatted
            // blind. The blind frequency is integrated over the screen footprint.
            float3 reflection=mix(interior,float3(.236,.218,.16),step(.81,variation));
            float louvre=aegis_land::stripe_coverage(bay.y*23.,.36,width.y*23.);
            reflection*=1.-.29*blind*louvre;
#if MR_DISTRICT_DETAIL
            float jamb=1.-smoothstep(.019,.049+aa,abs(edge.x-.321));
            float trim=step(.66,hash2(wallID+floor(bay.x)+9.));
            float sill=1.-smoothstep(.03,.055+aa,abs(sheet.y-.168));
            float3 paint=mix(float3(.088,.202,.198),float3(.48,.136,.061),step(.52,hash2(wallID)));
            base=mix(base,paint,(jamb*.41+sill*.56)*trim*fine);
            float leak=aegis_land::terrain_signal(float2(bay.x*12.,bay.y*.52)+wallID,width.x*12.);
            base*=1.-.44*smoothstep(.50,.81,leak)*smoothstep(.18,.32,edge.x)*fine;
#endif
            reflection*=1.-.68*transom*fine-.41*smoothstep(.52,.83,sheet.y);
            float ledge=1.-smoothstep(.017,.04+aa,abs(sheet.y-.2));
            float downpipe=1.-smoothstep(.012,.02+aa,abs(bay.x-1.04));
            float age=aegis_land::value(float2(bay.x*8.,bay.y*.66)+wallID);
            base*=1.-(.4*band+.28*downpipe+.32*ledge)*fine-.16*age;
            float farPane=smoothstep(.25,.89,max(width.x,width.y));
            base=mix(base,mix(reflection,float3(.105,.134,.142),farPane),mix(pane,.365,farPane));
            rough=mix(rough,.27,mix(pane,.365,farPane));
        }
    }
#endif
    if(inShop && u.teaStudy.w>0. && abs(room.y)<.08 && n.y>.85
       && all(i.world.xz>=u.teaTrackBounds.xy) && all(i.world.xz<=u.teaTrackBounds.zw)) {
        for(uint j=0;j<min(8u,uint(u.teaStudy.w));++j) {
            float4 m=j<4 ? u.teaTracksA[j] : u.teaTracksB[j-4];
            float2 d=i.world.xz-m.xy, axis=float2(sin(m.z),-cos(m.z));
            float2 sole=float2(dot(d,axis)/.123,dot(d,float2(-axis.y,axis.x))/.054);
            float ink=(1.-smoothstep(.82,1.,length(sole)))*m.w;
            base*=1.-.25*ink;
            rough=mix(rough,.19,ink);
        }
    }
    bool terrain=kind==32 || kind==28 || kind==33;
    // A smoothed normal can cross the silhouette as the head turns.
    // Project it to a grazing view instead of reflecting the underside
    // of the jaw into direct sky and sun.
    if(portrait) n=normalize(n+v*max(0.,.015-dot(v,n)));
    else if(!terrain && dot(v,n)<0)n=-n;
    // Fine lash tips cover only a fraction of a pixel. Borrow the facing
    // of the underlying lid as a ribbon turns edge-on. Preserve the dark
    // continuous root and never change the aperture or moving iris.
    if(optical && i.color.w>3.5) {
        float tip=smoothstep(.08,.92,i.color.z);
        n=normalize(mix(n,v,.54*tip));
    }
    // The fitted body retains rain after shelter. Upward surfaces
    // catch more water. Keep the pore relief and hairline mask intact.
    if(fittedSkin && u.refinement.y!=7.) {
        float film=saturate(u.castClimate.z)*(.54+.46*saturate(geometricNormal.y));
        rough=mix(rough,max(.28,rough*.72),film);
        base*=1.-.045*film;
    }
    float3 r=reflect(-v,n);
    float3 env=float3(.115,.13,.111);
    if (r.y>-.05) env=mix(env,reflectedSky(skyLight,r),smoothstep(-.05,.33,r.y));
    if(fittedSkin || fittedTextile || fittedLeather || tiedHair || (optical && i.color.w>.5)) {
        float spread=tiedHair ? mix(.62,.40,saturate(u.castClimate.z)) : rough;
        env=castEnvironment(env,r.y,spread,u.weather.x,u.sunlight.w);
    }
    float night=district ? smoothstep(.64,1.,u.sunlight.w) : 0.;
    env*=mix(float3(1),float3(.071,.14,.25),night);
    if(kind==4 || kind==10 || alpha<.9) {
        float skyline=.07+.16*noise2(float2(atan2(r.z,r.x)*15.,2));
        env*=mix(.27,1.,smoothstep(skyline-.01,skyline+.025,r.y));
    }
    if(kind==10 || alpha<.9) env=streetReflection(i.world,r,rough,env,faces,int(u.phase.w));
    if(kind==34) {
        uint style=uint(round(i.color.w));
        bool laneReturn=(style&0x10000u)!=0u;
        if(!laneReturn && abs(geometricNormal.x)>.5) {
            // Only original gallery glazing faces the central avenue's
            // reflected-façade list; a different lane cannot reflect it.
            env=streetReflection(i.world+geometricNormal*.40,r,.18,env,faces,int(u.phase.w));
        }
        float footprint=length(fwidth(i.uv));
        if(laneReturn) {
            // At sub-window pixel counts, smoothly converge to a cheap
            // room-average Fresnel finish. The close pane and curtain remain
            // full quality; the constrained tier fades sooner, not abruptly.
            float fade=u.quality.x>=2. ? smoothstep(.07,.17,footprint) : smoothstep(.15,.30,footprint);
            float cosine=saturate(dot(v,geometricNormal));
            float fresnel=.075+.925*pow(1.-cosine,5.);
            float3 day=float3(.105,.11,.105)*(1.-.24*u.weather.x);
            float3 evening=(style&0x8000u)!=0u ? float3(.18,.12,.075) : float3(.012,.015,.019);
            float3 average=mix(mix(day,evening,u.sunlight.w),env,fresnel);
            if(fade>=.999) return half4(half3(quarterAerialPerspective(average,i.world,u)),1);
            float3 detailed=apartmentLight(i.uv,i.color,geometricNormal,v,env,u.sunlight.w,u.weather.x,apartmentRooms,footprint);
            return half4(half3(quarterAerialPerspective(mix(detailed,average,fade),i.world,u)),1);
        }
        float3 glazed=apartmentLight(i.uv,i.color,geometricNormal,v,env,u.sunlight.w,u.weather.x,
                                     apartmentRooms,footprint);
        return half4(half3(quarterAerialPerspective(glazed,i.world,u)),1);
    }
    float ndl=max(dot(n,sun),0.), ndv=max(dot(n,v),.015),ndh=max(dot(n,h),0.),vdh=max(dot(v,h),0.);
    bool humanFace=u.refinement.y==10. && kind==47;
    if(humanFace || (u.refinement.y==7. && u.refinement.w==1. && skinMaterial)) {
        float wet=saturate(u.castClimate.z);
        rough=mix(rough,max(.22,rough*.64),wet);
        base*=1.-.075*wet;
    }
    if(kind==38) rough=mix(.62,.40,saturate(u.castClimate.z));
    float3 f0=mix(float3(dielectricF0),base,metal);
    float3 f=f0+(1.-f0)*pow(1.-vdh,5.);
    float a=max(.06,rough*rough), a2=a*a;
    float ggx=a2/(3.14159*pow(1.+(a2-1.)*ndh*ndh,2.));
    if(((u.refinement.y==9. || u.refinement.y==10.) && kind==47) || fittedSkin)
        ggx=aegis::layered_ggx(ndh,float2(rough*.73,rough*1.22),.74);
    float k=pow(rough+1.,2.)*.125;
    float vis=1./(4.*(ndl*(1.-k)+k)*(ndv*(1.-k)+k));
    float3 q=i.light.xyz/i.light.w;float2 uv=q.xy*float2(.5,-.5)+.5;
    float shade=1.;
    if(all(uv>0.)&&all(uv<1.)&&q.z>0.&&q.z<1.) {
        float bias=.00048+.0010*(1.-ndl);
        if(u.quality.x>=2.) {
            constexpr sampler reduced(coord::normalized,address::clamp_to_edge,filter::linear,compare_func::less_equal);
            shade=shadow.sample_compare(reduced,uv,q.z-bias);
        } else shade=quarterShadowVisibility(shadow,uv,q.z-bias,slopeLight);
    }
    float3 amb=mix(float3(.23,.214,.18),float3(.51,.56,.58),n.y*.5+.5);
    if(u.quality.y>.5) {
        float3 skyFill=mix(float3(.43,.50,.60),float3(.47,.51,.55),u.weather.x);
        float3 groundFill=mix(float3(.22,.19,.16),float3(.20,.20,.18),u.weather.x);
        amb=aegis::hemisphere_diffuse(n.y,1.,skyFill,groundFill);
#if !MR_LANDSCAPE
        if(roofField.get_width()==512 && roofField.get_height()==2048 &&
           all(abs(i.world.xz)<250.) && i.world.y<18. && teaWeight<1.) {
            float open=citySkyVisibility(roofField,i.world,geometricNormal);
            float3 bounce=float3(.14,.103,.069)*(1.-.25*u.weather.z);
            float3 street=aegis::hemisphere_diffuse(n.y,1.,mix(bounce,skyFill,open),
                                                     groundFill*(.30+.70*open));
            amb=mix(street,amb,teaWeight);
        }
#endif
    }
    if(enhanced) {
#if MR_LANDSCAPE
        float2 mass=aegis_land::deck(i.world,sun,u.living.y,u.weather.x);
        // The sun visibility lookup uses the same cloud mass as the sky.
        // The upper, lit lip affects view scattering only.
        float shadowCloud=saturate(mass.x*(.87+.27*u.weather.x)+.11*(mass.y-.5));
#else
        float shadowCloud=regionalCloud(i.world,sun,u.living.y);
#endif
        float visibility=terrain ? saturate(i.color.w) : 1.;
#if MR_LANDSCAPE
        bool exterior=region && hasRoofs && !inShop && (terrain || kind==2 || kind==3 ||
                      kind==4 || kind==1 || (kind>=25 && kind<=27) || kind==29);
        // Avoid walking the empty part of the atlas over the high range.
        float4 diffuseRoof=float4(0,0,0,1);
#if MR_DISTRICT_DETAIL
        float4 nearRoof=diffuseRoof;
#endif
        if(exterior && i.world.y<245. && abs(i.world.x)<2800. && i.world.z<600.) {
            float3 anchor=i.world+geometricNormal*2.5;
            diffuseRoof=aegis_land::roof_irradiance(roofField,anchor,geometricNormal,roofUV,roofY,9.);
#if MR_DISTRICT_DETAIL
            float reach=1.-smoothstep(55.,117.,distance(u.eye.xyz,i.world));
            if(terrain && u.quality.x<2. && reach>0.) {
                float4 local=aegis_land::roof_irradiance(roofField,anchor,geometricNormal,roofUV,roofY,4.5);
                nearRoof=mix(diffuseRoof,local,reach);
            } else nearRoof=diffuseRoof;
#endif
            float weight=aegis_land::roof_transition(q);
            if(weight>0.) {
                float extensionSun=aegis_land::roof_visibility(roofField,anchor,sun,roofUV,roofY,6.);
                shade=mix(shade,extensionSun,weight);
            }
        }
        if(terrain) shade*=mix(.24,1.,visibility);
#endif
        shade*=1.-shadowCloud*.46;
        float3 returnLight=float3(.31,.245,.165)*(.39+.37*shade)*(1.-.48*u.weather.z);
        amb=aegis::hemisphere_diffuse(n.y,visibility,float3(.39,.49,.63),returnLight);
        amb*=1.-.19*shadowCloud;
#if MR_LANDSCAPE
#if MR_DISTRICT_DETAIL
        amb=aegis_land::street_irradiance(amb,returnLight,diffuseRoof,nearRoof,shadowCloud,n.y);
#else
        amb=amb*diffuseRoof.w + diffuseRoof.rgb*returnLight*(1.-.29*shadowCloud);
#endif
#endif
    }
    if(market && (terrain || layeredCast)) {
        float2 p=i.world.xz;
        float dx=1145.+11.*clamp(round((p.x-1145.)/11.),0.,7.)-p.x;
        float height=layeredCast ? i.world.y-u.model[3].y : 0.;
        float4 shop=aegis::diffuse_blocker(n,float3(dx,3.4-height,276.-p.y),4.5,float3(.17,.096,.049));
        // Keep the storefront bounce. Fade the smaller bench contribution
        // only when the adaptive view no longer resolves local detail.
        float seatFade=u.quality.x>0. ? smoothstep(45.,85.,distance(u.eye.xyz,i.world)) : 0.;
        float4 seat=float4(0.,0.,0.,1.);
        if(seatFade<1.) {
            float4 local=aegis::diffuse_blocker(n,float3(dx-clamp(dx,-1.7,1.7),.45-height,287.-p.y),.92,float3(.057,.072,.037));
            seat=mix(local,seat,seatFade);
        }
        amb=(amb*shop.w+shop.xyz)*seat.w+seat.xyz;
        if(showcase) {
            // Eight local samples, indexed by bay. Bounce is warmer at the
            // open fabric shops and falls off into the cool light of the lane.
            float at=clamp((p.x-1145.)/11.,0.,7.);
            float bayA=floor(at), bayB=min(bayA+1.,7.);
            float3 cool=float3(.064,.064,.061), warm=float3(.185,.097,.043);
            float3 a=mix(cool,warm,(bayA==2. || bayA==3.) ? 1. : .21);
            float3 b=mix(cool,warm,(bayB==2. || bayB==3.) ? 1. : .21);
            float coverage=(1.-smoothstep(1.,9.,abs(p.y-278.)))*(1.-smoothstep(39.,45.,abs(p.x-1183.5)));
            float incidence=saturate(.37+.55*n.y-.54*n.z);
            amb+=aegis::probe_pair(float3(0),a,b,fract(at),coverage*incidence)*(.55+.65*u.sunlight.w);
            if(terrain && distance(p,u.eye.xz)<40.) {
                float occlusion=0.;
                for(int j=0;j<4;++j) {
                    float4 walker=u.walkers[j];
                    if(walker.w>0. && all(abs(walker.xz-p)<.84))
                        occlusion=max(occlusion,.39*aegis::ground_contact(i.world,walker.xyz,walker.xyz,.42,.36));
                }
                for(int j=0;j<4;j+=2) {
                    if(u.playerSoles[j].w>0. && all(abs(u.playerSoles[j].xz-p)<.72))
                        occlusion=max(occlusion,.84*aegis::ground_contact(i.world,u.playerSoles[j].xyz,u.playerSoles[j+1].xyz,.14,.21));
                    if(u.shoes[j].w>0. && u.shoes[j+1].w>0. && all(abs(u.shoes[j].xz-p)<.72))
                        occlusion=max(occlusion,.82*aegis::ground_contact(i.world,u.shoes[j].xyz,u.shoes[j+1].xyz,.125,.19));
                }
                if(u.marketCar.w>0. && all(abs(u.marketCar.xz-p)<5.2))
                    occlusion=max(occlusion,.72*aegis::ground_contact(i.world,u.marketCar.xyz,u.marketAxle.xyz,1.29,.68));
                float fade=1.-smoothstep(27.,40.,distance(p,u.eye.xz));
                amb*=1.-occlusion*fade;
            }
        }
        float spill=exp(-abs(p.y-279.)*.69)*(1.-smoothstep(3.7,5.4,abs(dx)));
        if(layeredCast) {
            // The awning lights face the lane. Let the pavement return
            // softer light onto downward-facing cheeks and the underside of the chin.
            float3 lamp=float3(dx-clamp(dx,-2.8,2.8),3.4-height,279.-p.y);
            float3 toLamp=lamp*rsqrt(max(.01,dot(lamp,lamp)));
            float skyReturn=(.5-.5*n.y)*(1.-.48*u.weather.z)*(1.-u.sunlight.w);
            amb+=float3(.24,.207,.17)*skyReturn;
            spill*=saturate(.3+.7*dot(n,toLamp));
        }
        amb+=float3(1.,.57,.23)*spill*(.16+.74*u.sunlight.w);
    }
    if(fittedSurface && (fittedSkin || fittedTextile || tiedHair || fittedLeather)) {
        // Broad warm return from the exposed apron, falling off at its
        // perimeter. Cloud and wet concrete reduce the reflected daylight.
        float2 margin=float2(60.,35.)-abs(i.world.xz-float2(2170.,405.));
        float apron=smoothstep(0.,7.,min(margin.x,margin.y));
        float daylight=(1.-u.sunlight.w)*(1.-.55*u.weather.x)*(1.-.46*u.weather.z);
        float3 reflected=aegis::hemisphere_diffuse(n.y,1.,float3(.038,.046,.056),float3(.27,.223,.166));
        amb+=reflected*apron*daylight;
    }
    amb*=mix(float3(1.),float3(.43,.47,.57),u.sunlight.w);
    if(district) {
        amb*=mix(float3(1),float3(.21,.32,.48),night);
        // Cosine-weighted street canyon and a local diffuse return from
        // sunlit pavement. Indoor surfaces retain their opening probes.
        if(carriageway || (kind==3 && i.world.y<.39)) {
            float visible=aegis::edge_sky(abs(9.48-verge),8.4)
                         +aegis::edge_sky(9.48+verge,8.4)-1.;
            float2 f=u.districtStudy.yz;
            float2 rel=roadPoint-u.carLamps.xy;
            float2 local=float2(dot(rel,float2(-f.y,f.x)),dot(rel,f));
            float contact=1.-smoothstep(.72,1.18,length(local/float2(1.24,2.65)));
            if(!plain && u.living.x>0.) {
                float2 cars[4]={u.trafficA.xy,u.trafficA.zw,u.trafficB.xy,u.trafficB.zw};
                for(int j=0;j<4;++j)
                    contact=max(contact,1.-smoothstep(.72,1.18,length((roadPoint-cars[j])/float2(1.24,2.65))));
            }
            amb*=mix(1.,visible,.68)*(1.-.76*contact);
        } else if(abs(n.y)<.9 && verge>9.4 && verge<10.6 && n.x*roadPoint.x<0.) {
            float3 delta=float3(-sign(roadPoint.x)*1.8,.036-i.world.y,0);
            amb+=aegis::patch_return(delta,n,float3(0,1,0),2.8,float3(1.1,1.03,.93),
                  float3(.32,.29,.24),(1.-.58*u.weather.z)*(1.-u.sunlight.w));
        }
    }
    bool homeOutside=!plain && u.bungalowLighting.x>=0. &&
        (abs(i.world.x-50.)>9. || abs(i.world.z)>8. || i.world.y>3.38);
    if(homeOutside) {
        // Cool skylight in shade, warmer sun on dry stone and vegetation.
        float openSky=saturate(n.y*.5+.5);
        float3 fairFill=mix(float3(.24,.215,.166),float3(.43,.54,.62),openSky);
        amb=mix(amb,fairFill,(1.-u.weather.x)*(1.-u.sunlight.w)*.82);
    }
    if (teaWeight > 0.) {
        float3 lo = u.teaMinimum.xyz, hi = u.teaMaximum.xyz;
        constexpr sampler probe(coord::normalized, address::clamp_to_edge, filter::linear);
        float3 cell = (i.world-lo)/(hi-lo);
        float4 xy = openingXY.sample(probe,cell);
        float2 z = openingZ.sample(probe,cell).xy;
        float visible = openingVisibility(n,xy,z);
        float3 daylight = mix(float3(.77,.86,.96),float3(.61,.67,.72),u.weather.x)
                        * mix(float3(1.),float3(.32,.36,.49),u.sunlight.w);
        // A low, warm fill represents unresolved diffuse interreflection.
        // The directional component comes from the actual exterior apertures.
        float3 fill = float3(.135,.115,.091)*mix(1.,.60,u.sunlight.w);
        if(studyRoom>0.) {
            // Approximate diffuse return from the floor and glazed service wall.
            float3 floorLight=aegis::patch_return(float3(16.,.04,6.)-i.world,n,float3(0,1,0),
                 3.4,daylight,float3(.36,.20,.115),.42+.58*xy.y);
            float3 incident=i.backsplash;
            float3 rearLight=aegis::patch_return(float3(21.71,1.42,5.4)-i.world,n,float3(-1,0,0),
                 2.2,float3(.37,.30,.19)+incident,float3(.44,.55,.49),.85);
            fill=fill*.88+floorLight+rearLight;
            // Secondary return from the pale ceiling above the lit counter.
            // Sky contribution follows the existing opening visibility field.
            float3 overhead=float3(18.8,3.17,5.3)-i.world;
            fill+=aegis::patch_return(overhead,n,float3(0,-1,0),2.6,
                float3(.67,.49,.32)+daylight*.34*xy.y,float3(.69,.62,.54),.92);
            // Secondary return from the warm service lights onto the counter.
            fill+=aegis::patch_return(float3(19.95,2.5,4.6)-i.world,n,float3(0,-1,0),
                                     1.65,float3(1.28,.94,.65),float3(.42,.36,.28),.85);
            float edges=min(min(i.world.z-lo.z,hi.z-i.world.z),min(hi.x-i.world.x,i.world.y-lo.y));
            float wallDistance=abs(n.y)>.7 ? min(min(i.world.z-lo.z,hi.z-i.world.z),hi.x-i.world.x) : edges;
            fill*=mix(.63,1.,smoothstep(.0,.32,wallDistance));
        }
        amb = mix(amb,fill+(visible+.09*xy.y)*daylight,teaWeight);
        float reflectedVisibility = openingVisibility(r,xy,z);
        if (rough < .57 && r.x < -.08) {
            // Project the reflection onto the frontage. Sampling deeper into
            // the baked field widens the opening by the reflected lobe size.
            float distanceToFront = max(0.,(lo.x-i.world.x)/r.x);
            float3 hit = i.world+r*distanceToFront;
            float spread = max(.04,rough*rough*distanceToFront);
            float2 spill = max(max(lo.yz-hit.yz,hit.yz-hi.yz),float2(0.));
            float inside = 1.-smoothstep(0.,spread+.08,length(spill));
            float3 samplePoint = float3(lo.x+spread,hit.yz);
            float opening = openingXY.sample(probe,(samplePoint-lo)/(hi-lo)).y*inside;
            float gloss = (1.-smoothstep(.36,.57,rough))*smoothstep(.08,.30,-r.x);
            reflectedVisibility = mix(reflectedVisibility,opening,gloss);
        }
        env = mix(env,fill+max(env,daylight*.85)*reflectedVisibility,teaWeight);
        if(studyRoom>0. && metal>.5 && i.world.x>18. && i.world.y>1.) {
            // Trace the reflection into the lit shelf plane and the daylight openings.
            float horizon=smoothstep(-.24,.28,r.y);
            float3 room=mix(float3(.086,.049,.033),float3(.39,.265,.16),horizon);
            // Place the ceiling pendant and dark counter in the reflected room.
            float4 boundary=aegis::interior_exit(i.world,r,float3(lo.x,1.005,lo.z),float3(hi.x,2.798,hi.z));
            if(boundary.w>0.) {
                float blur=.04+length(boundary.xyz-i.world)*rough*rough;
                float3 offset=max(abs(boundary.xyz-float3(16.25,2.798,7.))-float3(.0925,.017,.625),0.);
                room+=float3(3.7,2.9,1.8)*exp(-dot(offset,offset)/(blur*blur));
                float edge=max(abs(boundary.x-20.01)-.395,abs(boundary.z-5.525)-3.01);
                float slab=1.-smoothstep(0.,blur,max(edge,boundary.y-1.005));
                room=mix(room,float3(.19,.17,.135),slab);
                reflectedVisibility*=1.-slab;
            }
            room+=daylight*reflectedVisibility*2.6;
            float spread=.036+.29*rough*rough;
            if(r.x>.05) {
                float2 shelf=i.world.yz+r.yz*((21.5-i.world.x)/r.x);
                float band=abs(shelf.x-2.156);
                float end=max(0.,min(abs(shelf.y-3.7)-.789,abs(shelf.y-6.68)-.979));
                room+=float3(4.1,3.6,2.5)*exp(-(band*band+end*end)/(spread*spread));
            }
            env=mix(env,room,.70);
        }
    }
    if(u.homeWindow.w>0. && i.world.z<u.homeWindow.z && i.world.z>u.homeOpening.z &&
       abs(i.world.x-u.homeOpening.w)<3.83 && i.world.y>=.039 && i.world.y<3.06) {
        // Diffuse daylight from the uncovered part of this one real aperture.
        // Direct sun and the moving blind use the ordinary scene shadow map.
        float exposed=max(0.,u.homeOpening.y-u.homeOpening.x);
        float distance=u.homeWindow.z-i.world.z;
        float2 aperture=float2(u.homeWindow.x,(u.homeOpening.x+u.homeOpening.y)*.5);
        float2 nearPoint=clamp(i.world.xy,
            float2(aperture.x-u.homeWindow.w,u.homeOpening.x),
            float2(aperture.x+u.homeWindow.w,u.homeOpening.y));
        float3 ray=float3(mix(aperture,nearPoint,.47)-i.world.xy,distance);
        float d2=max(.04,dot(ray,ray));
        float facing=max(0.,dot(n,ray)*rsqrt(d2));
        float openness=exposed*2.*u.homeWindow.w;
        float visibility=facing*openness/(1.9+2.4*d2);
        float3 sky=mix(float3(.71,.87,1.0),float3(.48,.58,.67),u.weather.x);
        float skyPower=mix(1.0,.18,u.sunlight.w);
        float blend=smoothstep(.0,.13,distance)*smoothstep(u.homeOpening.z,u.homeOpening.z+.5,i.world.z);
        amb=mix(amb,float3(.120,.107,.091)+sky*skyPower*(visibility*2.9+.034*exposed),blend);
    }
    // The Sangam shop has one real opening. Compute a bounded approximation
    // of the sky seen through it and clip the sun ray to the same opening.
    // Room bounds include the floor, ceiling and people, so all use the same
    // indoor response. The canopy attenuates diffuse sky and blocks direct sun.
    float shopSun = 1.;
    if (u.shopBounds.x < u.shopBounds.z &&
        all(i.world.xz > u.shopBounds.xy + .001) && all(i.world.xz < u.shopBounds.zw - .001) &&
        i.world.y >= u.shopHeight.x - .03 && i.world.y <= u.shopHeight.y + .03) {
        float3 doorPoint = float3(u.shopDoor.x,
            clamp(i.world.y, u.shopHeight.x, u.shopDoor.w),
            clamp(i.world.z, u.shopDoor.y, u.shopDoor.z));
        float3 ray = doorPoint - i.world;
        float dist2 = max(.04, dot(ray, ray));
        float direction = max(0., dot(n, ray) * rsqrt(dist2));
        float area = (u.shopDoor.z-u.shopDoor.y) * (u.shopDoor.w-u.shopHeight.x);
        float aperture = area / (area + 2.4 * dist2);
        float3 sky = mix(float3(.72,.84,.96), float3(.50,.59,.67), u.weather.x)
                   * mix(1., .16, u.sunlight.w);
        // Nearby surfaces face the visible rectangle; the small diffuse bounce
        // represents light scattered from the floor and walls.
        amb = float3(.095,.085,.073) * mix(1., .75, u.sunlight.w)
            + sky * aperture * (.055 + .42 * direction) * .68;
        env = amb;
        shopSun = 0.;
        if (sun.x < -.0001) {
            float t = (u.shopDoor.x-i.world.x) / sun.x;
            float3 hit = i.world + max(0.,t)*sun;
            bool throughDoor = t >= 0. && hit.y >= u.shopHeight.x && hit.y <= u.shopDoor.w
                            && hit.z >= u.shopDoor.y && hit.z <= u.shopDoor.z;
            // Intersection with the sloped canopy plane above the frontage.
            float slope = (u.shopHeight.w-u.shopHeight.z) / (u.shopCanopy.z-u.shopCanopy.x);
            float divisor = sun.y - slope*sun.x;
            float canopyT = abs(divisor) > .0001 ?
                (u.shopHeight.z + slope*(i.world.x-u.shopCanopy.x)-i.world.y)/divisor : -1.;
            float3 canopyHit = i.world + max(0.,canopyT)*sun;
            bool canopyBlocks = canopyT > t && canopyT >= 0.
                && canopyHit.x >= u.shopCanopy.x && canopyHit.x <= u.shopCanopy.z
                && canopyHit.z >= u.shopCanopy.y && canopyHit.z <= u.shopCanopy.w;
            shopSun = throughDoor && !canopyBlocks ? 1. : 0.;
        }
    }
    if(!plain && u.bungalowLighting.x>=0. && i.world.x>=41.2 && i.world.x<=58.8 &&
       abs(i.world.z)<=7.8 && i.world.y<=3. && (i.world.x<=48.7 || i.world.x>=51.3)) {
        bool west=i.world.x<50., front=i.world.z<0.;
        float enabled=u.bungalowLighting[(front ? 0 : 2)+(west ? 0 : 1)];
        float3 lamp=float3(west ? 44.7 : 55.3,2.92,front ? -4. : 4.);
        float3 ray=lamp-i.world;
        float d2=max(.03,dot(ray,ray));
        float towardLamp=max(0.,dot(ray,n)*rsqrt(d2));
        float local=enabled*(.08+.98*towardLamp/(1.+.57*d2));
        float window=front ? exp2(-.36*max(0.,i.world.z+7.8))*(1.-.69*u.sunlight.w) : 0.;
        amb=.66*amb+local*float3(1.,.83,.65)+window*float3(.105,.139,.172);
        if(inBedroom) {
            // Diffuse aperture light reaches the floor, bed, clothes and
            // people from the same west window. The warm sconces stay local.
            float3 aperture=float3(41.13,clamp(i.world.y,1.04,2.45),clamp(i.world.z,4.06,7.03));
            float3 delta=aperture-i.world;
            float d=max(.05,length(delta));
            float facing=saturate(dot(n,delta/d));
            float power=mix(1.,.14,u.sunlight.w)*mix(1.,.77,u.weather.x);
            float sky=power*(.17+(.16+.83*facing)/(1.+.095*d*d));
            amb=float3(.104,.087,.062)+sky*float3(.98,1.,.92)+enabled*float3(.11,.081,.05);
            for(int side=0;side<2;++side) {
                float3 toLamp=float3(side==0 ? 42.915 : 45.675,1.21,7.53)-i.world;
                float dist2=max(.015,dot(toLamp,toLamp));
                float3 l=toLamp*rsqrt(dist2);
                float cone=.18+.82*smoothstep(-.12,.88,l.y);
                amb+=enabled*float3(1.,.65,.32)*cone*(.17+.83*saturate(dot(l,n)))/(.54+3.*dist2);
            }
            if(kind==56) amb+=power*float3(.40,.36,.26);
            env=amb;
        }
        if(kind==53) return half4(half3(base*(.27+1.39*enabled)),1.);
    }
    if(inShop) {
        // Two authored diffuse probes, interpolated away from the street.
        float depth=smoothstep(.1,5.7,-room.z);
        float3 bounce=silk?float3(.32,.13,.091):float3(.094,.20,.155);
        float3 sky=float3(.74,.86,1.)*(1.-.8*u.sunlight.w)*(1.-.4*u.weather.x);
        float3 warm=float3(1.,.71,.45);
        float3 door=aegis::ambient_cube(n,.19+bounce,.19+bounce,.49*sky+.31*warm,
                                         .16*bounce,.87*sky,.16*warm);
        float3 rear=aegis::ambient_cube(n,.22*warm+bounce*.5,.22*warm+bounce*.5,
                                        .59*warm,.15*warm,.3*sky+.18*warm,.12*warm);
        float clearance=min(4.64-abs(room.x),room.z+7.6);
        float shadow=smoothstep(.0,.44,max(0.,clearance));
        amb=mix(door,rear,depth)*mix(.46,1.,shadow);
        float3 strip=float3(copysign(2.36,room.x),2.917,-1.18-2.37*clamp(round((-room.z-1.18)/2.37),0.,2.));
        float3 toLamp=strip-room;
        toLamp.x-=clamp(toLamp.x,-1.30,1.30);
        float d2=max(.09,dot(toLamp,toLamp));
        float attenuation=saturate(dot(n,toLamp*rsqrt(d2)))/(1.+.64*d2);
        amb+=warm*1.85*attenuation;
        if(surfaceStudy) {
            // Daylight through the opening and the warm under-shelf return.
            float3 aperture=aegis::opening_irradiance(room-float3(0,1.25,0),n,float2(1.45,1.25),sky);
            float3 returnLight=aegis::opening_irradiance(float3(room.x,room.z+3.6,-room.y),
                                float3(n.x,n.z,-n.y),float2(3.4,2.5),bounce);
            float gap=min(3.6-abs(room.x),room.z+6.);
            float under=1.-smoothstep(.0,.55,max(0.,gap));
            float contact=under*(1.-smoothstep(.0,.54,abs(room.y)));
            amb=(amb*(.64+.21*shadow)+aperture*.83+returnLight*.32)*(1.-.53*contact);
            float3 reflected=aegis::ambient_cube(r,.22*warm,.22*warm,.43*warm,.12*bounce,sky,.24*warm);
            env=mix(env,reflected,.76);
        }
        shade*=1.-smoothstep(.05,2.5,-room.z);
        if(kind==11) {
            float2 gap=float2(3.58-abs(room.x),room.z+5.96);
            amb*=mix(.35,1.,smoothstep(.0,.5,min(gap.x,gap.y)));
        }
    }
    if(atelier && inShop) {
        float fall=exp(.49*room.z);
        float window=exp(-1.8*abs(abs(room.x)-3.16));
        float counterGap=smoothstep(.0,.19,abs(room.y-.75));
        float shelf=smoothstep(3.65,4.1,abs(room.x))+smoothstep(6.2,7.1,-room.z);
        amb*=mix(.66,1.04,fall)*mix(1.,.51+.49*counterGap,saturate(shelf));
        amb+=float3(.49,.29,.136)*window*fall*saturate(.56-.44*n.y);
    }
    if (u.ambientContact.x > 0.0 && alpha >= 1.0) {
        amb *= ambientVisibility(i.position, u.ambientContact, contact);
    }
    float3 diffuseLight=float3(ndl);
    if(layeredCast) {
        float4 layers=aegis::layered_diffuse(dot(n,sun),ndv,float2(i.uv.y,i.color.w),u.weather.z);
        diffuseLight=layers.rgb;
        // Lift grazing fibres towards the yarn tint without adding emission.
        base=mix(base,sqrt(saturate(base)),.38*layers.w);
    }
    float3 keyLight=mix(float3(1.32,1.27,1.13),float3(.91,.48,.25),u.sunlight.w);
    if(u.quality.y>.5) keyLight*=mix(1.16,1.02,u.weather.x);
    float3 rgb=base*(1.-metal)*amb+(base*(1.-metal)*.8+f*ggx*vis)*ndl*shade*shopSun*(1.-.79*u.weather.x)*keyLight;
    if(kind==91 && (showcase || u.quality.y>.5)) {
        // Thin fronds scatter some of the backlight through their edges.
        float thickness=smoothstep(.015,.37,abs(i.uv.x-.5));
        float back=saturate(-dot(n,sun))*(.28+.72*powr(saturate(-dot(v,sun)),4.));
        rgb+=base*float3(.73,.92,.42)*back*thickness*shade*(1.-.78*u.weather.x)*(1.-u.sunlight.w);
    }
    if(layeredCast) rgb+=base*(1.-metal)*.8*(diffuseLight-ndl)*shade*shopSun*(1.-.79*u.weather.x)*keyLight;
    if(atelier && kind==92) {
        float3 key=float3(copysign(2.36,room.x),2.917,room.z< -4. ? -3.55 : -1.18)-room;
        float3 fill=float3(-room.x,1.76-room.y,1.9-room.z);
        float3 warp=float3(0,1,0);
        float lobe=aegis::fiber_lobe(n,warp,key,v,.21,.83)
                  +.62*aegis::fiber_lobe(n,warp,fill,v,.28,.68);
        float3 sheen=mix(.18+.4*base,float3(.94,.62,.22),foil);
        float occlusion=.63+.37*smoothstep(.0,.14,min(i.uv.x,1.-i.uv.x));
        rgb=(rgb+sheen*lobe*.42)*occlusion;
        rgb*=.56+.44*smoothstep(0.,.17,1.-i.uv.y);
    }
#if MR_LANDSCAPE
    if(showcase && kind==93) rgb+=base*foil*(.34+.59*u.sunlight.w);
#else
    if(atelier && kind==93) rgb+=float3(.7,.45,.16)*foil*(.36+.49*u.sunlight.w);
#endif
    if(night>0. && teaWeight==0.) rgb*=1.-.68*night;
    if(skinMaterial) {
        // Broaden the diffuse terminator on skin but keep specular response and
        // visibility on the original normal. The squared divisor spreads the
        // diffuse energy over the wider lobe and lowers its head-on peak.
        constexpr float wrap=.27;
        float wrapped=max(0.,(dot(n,sun)+wrap)/((1.+wrap)*(1.+wrap)));
        float3 sunlight=mix(float3(1.32,1.27,1.13),float3(.91,.48,.25),u.sunlight.w);
        float3 response=float3(wrapped);
        if(u.refinement.y==6. || u.refinement.y==7. || (u.refinement.y==9. || u.refinement.y==10.) || fittedSkin)
            response=aegis::diffuse_wrap_rgb(dot(n,sun),float3(.43,.25,.16));
        rgb+=base*.8*(response-ndl)*shade*shopSun*(1.-.79*u.weather.x)*sunlight;
    }
    if(fittedTextile) {
        // Woven cloth has a low-energy yarn/fibre lobe at grazing angles.
        // It borrows incident illumination rather than glowing in a shadow.
        float4 fabric=aegis::layered_diffuse(dot(n,sun),ndv,float2(0.,u.textile.z),u.castClimate.z);
        rgb+=base*sqrt(saturate(base))*fabric.w*.16*(amb+ndl*shade*shopSun*keyLight);
    }
    if(u.refinement.y==10. && kind==44) {
        float3 t=dfdy(i.world)*dfdx(i.uv.x)-dfdx(i.world)*dfdy(i.uv.x);
        if(dot(t,t)>1.e-18) {
            float2 sheen=aegis::fiber_lobes(dot(normalize(t),h),rough);
            rgb+=float3(.11,.074,.049)*dot(sheen,float2(.8,.2))*ndl*shade*shopSun;
        }
    }
    if(humanFace) {
        float2 cheek=float2(abs(i.color.x),i.color.y);
        float front=smoothstep(.042,.072,i.color.z);
        float warmth=1.-smoothstep(.006,.032,length(cheek-float2(.041,1.633)));
        float lip=1.-smoothstep(.66,1.1,length((cheek-float2(0,1.600))/float2(.024,.008)));
        rgb*=1.+front*(float3(.10,-.045,-.04)*warmth+float3(.14,-.09,-.07)*lip);
        float fuzz=powr(1.-saturate(ndv),4.);
        rgb+=float3(.048,.036,.028)*fuzz*(amb+ndl*shade*shopSun);
    }
    float3 grazingReflectance=(terrain || skinMaterial || (kind==91 && u.quality.y>.5)) ? max(f0,float3(1.-rough)) : float3(1.);
    if(fittedTextile) {
        // The woven surface already has a fibre sheen. The folded edges
        // occlude the broad environment lobe, especially when dry. Full
        // dielectric sky reflection would outline the entire turned hem.
        float exposure=mix(.10,.38,saturate(u.castClimate.z));
        grazingReflectance=mix(f0,max(f0,float3(1.-rough)),exposure);
    }
    if(fittedSkin || (optical && i.color.w>.5)) {
        // The broad lobe is substantially masked at grazing angles,
        // especially on the narrow lash strips and the lower eyelid.
        grazingReflectance=mix(f0,grazingReflectance,optical ? .04 : .22);
    }
#if MR_LANDSCAPE
    if(region && (kind==91 || farCrown)) {
        // A cluster contains leaves of many orientations. Soften the grazing
        // lobe and let sunlight through to the underside of the canopy.
        grazingReflectance=float3(.086,.113,.059);
        float scatter=saturate(dot(-sun,v))*saturate(.62-.38*geometricNormal.y);
        rgb+=base*float3(.64,.83,.26)*(.29+.94*scatter)*shade*(1.-u.sunlight.w);
    }
#endif
    if(kind==36 || kind==37 || kind==38) {
        // Opaque shell and locks share one response. Infer the strand axis
        // from each mesh's actual UV flow. Bound degenerate projections at
        // seams by blending back to the smooth dielectric lobe.
        float2 du= dfdx(i.uv), dv= dfdy(i.uv);
        float3 px= dfdx(i.world), py= dfdy(i.world);
        float3 axis=kind==36 ? px*dv.y-py*du.y : py*du.x-px*dv.x;
        float lane=0.;
        if(tiedHair) {
            // The compact scalp has no valid strand UV tangent on many
            // triangles. Follow the sweep from the hairline to the nape.
            float3 rest=i.color.xyz;
            float crown=smoothstep(1.48,1.62,rest.y);
            float swept=rest.x+.35*rest.z*rest.x*6.3+.009*sin(rest.z*21.+rest.y*23.);
            float braid=rest.x-.018*sin(18.*rest.y)+.32*rest.z;
            lane=mix(braid,swept,crown);
            // World-space derivatives of subpixel cards lose precision at
            // regional coordinates. Keep the old fallback for tea lighting.
            axis=u.teaStudy.x>.5 ? py*dfdx(lane)-px*dfdy(lane) : cross(n,i.backsplash);
        }
        axis-=n*dot(axis,n);
        float extent=dot(axis,axis);
        float denom=max(1.e-16, extent);
        float axial=abs(dot(axis,h))*rsqrt(denom);
        float strand=exp2(-18.*axial*axial);
        float flow=tiedHair && u.teaStudy.x<=.5 ? smoothstep(.003,.05,extent)
                                                : smoothstep(2.e-17,2.e-16,extent);
        float light=ndl*shade*shopSun*(1.-.79*u.weather.x);
        float3 direct=mix(float3(.93,.75,.59),float3(.70,.41,.25),u.sunlight.w);
        rgb=base*amb+light*(base*.8+mix(f*ggx*vis*.33,direct*.043*strand,flow));
        if(tiedHair) {
            // Vary the parting and clump sizes in the head's local frame.
            // Keep the low-frequency sweep readable as fine fibres fade.
            float sweep=i.color.z*22.+i.color.y*17.;
            float group=sin(295.*lane+1.3*sin(sweep))+ .46*sin(495.*lane-sweep);
            float frequency=(lane+.00068*group)*730.;
            // Estimate metres per pixel from this pass's projection and
            // reciprocal clip W. Subpixel cards may lack stable neighbours.
            float width=u.textile.w/(max(.00001,i.position.w)*max(.32,ndv));
            float resolved=1.-smoothstep(.18,.60,width*730.);
            float strandTint=sin(6.283185*frequency+1.1*sin(frequency*1.73));
            float2 lobes=aegis::fiber_lobes(dot(axis,h)*rsqrt(denom),rough);
            float3 sheen=lobes.x*float3(.044,.035,.029)+lobes.y*float3(.016,.009,.006);
            float rim=i.color.w>=1. ? saturate(2.-i.color.w) : 0.;
            float3 scalp=u.refinement.w==2. ? float3(.128,.048,.025) : float3(.21,.092,.055);
            // Broader locks remain legible when the fine strands mip out.
            float2 bundle=float2(lane*152.,i.color.y*11.+i.color.z*15.);
            float lockFade=1.-smoothstep(.18,.65,width*152.);
            float lock=(noise2(bundle)-.5)*2.*lockFade;
            float cluster=group*lockFade;
            float fringe=rim*rim*clamp(.27+.095*strandTint*resolved+.18*lock+.06*cluster,.035,.62);
            // Vary clump tint away from the scalp using the filtered lock mask.
            float3 root=mix(base,scalp,fringe);
            root*=1.+float3(.090,.041,.012)*lock*(1.-rim);
            float skyFiber=flow*(1.-.56*rim)*(.55+.45*n.y)*(1.-u.sunlight.w);
            float graze=1.-saturate(ndv);
            rgb=root*amb*(1.30+.11*strandTint*resolved+.21*lock+.10*cluster)
                +light*(root*.76+flow*sheen*(1.-.56*rim)*(1.+.34*strandTint*resolved+.26*lock+.14*cluster))
                +amb*float3(.032,.028,.024)*skyFiber*(.28+graze*graze)*(1.+.35*lock);
        }
        if(u.refinement.y==1.) {
            float across=kind==36 ? i.uv.y : i.uv.x;
            float pitch=across*(kind==36 ? 163. : 31.);
            float resolved=1.-smoothstep(.16,.58,fwidth(pitch));
            float fibers=sin(6.283185*pitch+1.4*sin(pitch*.61));
            rgb*=1.+.36*resolved*fibers;
            float3 toStrip=float3(19.95,2.5,4.6)-i.world;
            float3 halfStrip=teaDirection(v+teaDirection(toStrip));
            float2 glints=aegis::fiber_lobes(dot(axis,halfStrip)*rsqrt(denom),rough);
            float3 gloss=glints.x*float3(.043,.034,.026)+glints.y*float3(.016,.007,.004);
            rgb+=studyRoom*flow*gloss*saturate(dot(n,teaDirection(toStrip)))
                 *(1.+.72*resolved*fibers)/(1.+.38*dot(toStrip,toStrip));
        }
        float rim=.17*pow(1.-ndv,4.);
        rgb+=env*mix(float3(.022),float3(.42,.34,.27),rim);
    } else {
        rgb+=env*(f0+(grazingReflectance-f0)*pow(1.-ndv,5.))*(1.-rough*.60);
    }
    if(wetRoad>0.) {
        float grazing=pow(1.-ndv,3.);
        float sheen=wetRoad*(.02+.09*pool+.16*pool*grazing);
        float3 film=env;
        float detail=1.-smoothstep(.09,.48,length(fwidth(i.world.xz)));
        if(u.roadReflection.w==1. && pool>.025 && geometricNormal.y>.94 && detail>0.) {
            constexpr sampler reflected(coord::normalized,address::clamp_to_edge,filter::linear);
            float2 reflectedUV=i.position.xy/u.roadReflection.xy;
            if(kind==8) {
                float4 projected=u.vp*float4(i.world.x,u.roadReflection.z,i.world.z,1);
                reflectedUV=projected.xy/projected.w*float2(.5,-.5)+.5;
            }
            float2 edge=min(reflectedUV,1.-reflectedUV);
            float weight=detail*smoothstep(.025,.22,pool)*smoothstep(0.,.028,min(edge.x,edge.y));
            float2 ripple=sin(i.world.xz*float2(18.,21.)+u.weather.w*float2(12.,-9.));
            reflectedUV+=ripple*(.00065*u.weather.y);
            if(district) reflectedUV+=impact*.16;
            float2 texel=1./float2(road.get_width(),road.get_height());
            float2 spread=texel*mix(2.6,.85,pool);
            float2 offset=spread*float2(.8,.60);
            float3 mirror=.5*road.sample(reflected,reflectedUV,level(0.)).rgb
                +.25*road.sample(reflected,reflectedUV+offset,level(0.)).rgb
                +.25*road.sample(reflected,reflectedUV-offset,level(0.)).rgb;
            film=mix(film,mirror,weight);
            sheen+=.36*weight*wetRoad*pool*grazing;
        }
        if(district) {
            float fresnel=.02+.98*pow(1.-saturate(ndv),5.);
            sheen=mix(sheen,min(.88,.12+.84*fresnel),pool*wetRoad);
            float2 f=u.districtStudy.yz;
            float2 rel=roadPoint-u.carLamps.xy;
            float run=-dot(rel,f)-1.94;
            float across=abs(dot(rel,float2(-f.y,f.x)));
            float lamp=smoothstep(0.,.4,run)*(1.-smoothstep(.4,3.9,run))
                       *(1.-smoothstep(.06,.28,abs(across-.67+impact.x)));
            film+=float3(.84,.042,.009)*lamp*u.sunlight.w*wetRoad;
            float trail=smoothstep(0.,.45,run)*(1.-smoothstep(.5,4.,run))
                        *(1.-smoothstep(.05,.19,abs(across-.793)));
            sheen*=1.-.44*trail*u.districtStudy.w;
        }
        rgb=mix(rgb,film,saturate(sheen));
    }
    if(kind==4) {
        bool marketPane=!plain && u.living.w>1. && geometricNormal.z>.99 && abs(i.world.z-278.89)<.012 && abs(i.world.x-1183.5)<44.;
        if(marketPane) {
            // A recessed display. The central door opens visually onto a dark aisle.
            float2 shelf=i.uv-.32*v.xy/max(.12,v.z);
            float bay=round((i.world.x-1145.)/11.);
            float2 cell=shelf*float2(3.8+fmod(bay,3.),2.35);
            float2 st=fract(cell);
            float seed=hash2(floor(cell)+bay*17.);
            float stock=step(.07,st.x)*step(st.x,.92)*step(.1,st.y)*step(st.y,.42+.51*seed);
            float3 label=mix(float3(.11,.24,.19),float3(.75,.26,.068),seed);
            label=mix(label,float3(.92,.76,.53),step(.29,st.y)*step(st.y,.36));
            if(showcase) {
                float group=fmod(bay,3.);
                float2 jar=float2((st.x-.5)*2.,(st.y-.32)*2.85);
                if(group==0.) {
                    stock=(1.-smoothstep(.68,.82,dot(jar,jar)))*step(.1,st.y);
                    label=mix(float3(.18,.086,.046),float3(.55,.64,.63),seed);
                    label*=.49+.78*saturate(1.-dot(jar+float2(.25,-.24),jar+float2(.25,-.24)));
                } else if(group==1.) {
                    float tier=step(.21,fract(st.y*4.));
                    stock*=tier;
                    label=mix(float3(.045,.09,.14),float3(.55,.17,.083),seed);
                }
                label*=.47+.68*seed;
            }
            float3 rack=mix(float3(.07,.035,.017),label,stock);
            rack=mix(rack,float3(.32,.17,.074),1.-step(.09,st.y));
            float side=abs(shelf.x);
            float display=step(1.52,side)*step(side,4.68)*step(.57,shelf.y)*step(shelf.y,2.12);
            display*=1.-smoothstep(.32,1.25,length(fwidth(cell)));
            float3 room=mix(float3(.055,.035,.021),rack,display);
            float lamp=1.-smoothstep(.022,.062,abs(shelf.y-2.37));
            room+=float3(1.,.75,.41)*lamp*step(side,4.4);
            float fresnel=.18+.65*powr(saturate(1.-ndv),4.);
            float3 litRoom=room*(.74+.35*u.sunlight.w);
            rgb=showcase ? aegis::sheet_radiance(env,litRoom,float3(13.,4.,8.),.008,ndv,1.52)
                         : mix(litRoom,env,fresnel);
        } else rgb=mix(rgb,env,.49);
#if MR_LANDSCAPE
        if(region && !marketPane && abs(geometricNormal.y)<.1) {
            float2 pane=float2(abs(geometricNormal.x)>.5 ? i.world.z:i.world.x,i.world.y);
            float footprint=length(abs(pixelX)+abs(pixelY));
            float3 skyReturn=regionalSky(i.world,r,u);
            if(hasRoofs && r.y<.82) {
                // The closest occupied sample replaces the sky. The colour
                // is diffuse return from the facing block, never a live mirror.
                for(int k=3;k>=1;--k) {
                    float3 hit=i.world+geometricNormal*2.5+r*(float(k)*14.);
                    float4 roof=aegis_land::roof_probe(roofField,hit.xz*roofUV.zw+roofUV.xy,
                                                       hit.y,roofY,float(k)*4.);
                    skyReturn=mix(skyReturn,roof.rgb*(.54-.31*u.sunlight.w),roof.a);
                }
            }
            rgb=aegis_land::glazing(rgb,skyReturn,pane,footprint,ndv,u.sunlight.w);
        }
#endif
        if(i.color.w>1.5 && geometricNormal.z>.99 && !marketPane) {
            float bay=round((i.world.x-720.)/5.6);
            rgb=stationGlazing(rgb,i.uv,v,i.color.w,u.sunlight.w,length(abs(pixelX)+abs(pixelY)),bay);
        } else if(!marketPane && night>0.) {
            // Alternate occupied floors using the actual storey height.
            float floorIndex=floor(i.world.y/2.96);
            float occupied=step(.38,hash2(float2(sign(i.world.x),floorIndex+3.)));
            float blind=.66+.24*sin(19.*i.world.y)*(1.-smoothstep(.04,.18,surfaceWidth.y));
            rgb+=night*occupied*blind*float3(1.32,.74,.31);
        }
    }
#if MR_DISTRICT_DETAIL
    if(yardFilm>0.) {
        rgb=aegis_land::film_return(rgb,env,ndv,yardFilm,rough,length(abs(pixelX)+abs(pixelY)));
    }
#endif
    if(enhanced && kind==30) {
        float3 reflected=regionalSky(i.world,r,u);
#if MR_LANDSCAPE
        // Suppress unresolved cloud reflections at grazing angles.
        float spread=length(fwidth(r));
        float3 horizon=float3(.45,.52,.56)*(1.-.78*u.sunlight.w);
        reflected=mix(reflected,horizon,.72*smoothstep(.005,.073,spread));
#endif
        float fresnel=.035+.83*powr(saturate(1.-ndv),5.);
        rgb=mix(rgb,reflected,fresnel);
        rgb=mix(rgb,float3(.79,.86,.84)*(.32+.68*shade)*(1.-.82*u.sunlight.w),whitewater);
    } else if(kind==30 && u.quality.y>.5 && !region) {
        float spread=smoothstep(.025,.5,length(abs(pixelX.xz)+abs(pixelY.xz)));
        float fresnel=.021+.79*powr(saturate(1.-ndv),5.);
        float3 horizon=reflectedSky(skyLight,normalize(float3(-v.x,.078,-v.z)));
        float3 reflected=reflectedSky(skyLight,normalize(float3(r.x,max(.028,r.y),r.z)));
        reflected=mix(reflected,horizon,.64*spread);
        rgb=mix(rgb,reflected,fresnel)*mix(float3(1.),float3(.23,.39,.43),hullShadow);
        float3 foam=float3(.72,.81,.79)*(.45+.55*shade)*(1.-.63*u.sunlight.w);
        rgb=mix(rgb,foam,whitewater);
    } else if(kind==30) rgb=mix(rgb,env,.24+.43*pow(1.-ndv,3.));
    if(enhanced && (kind==30 || kind==2 || kind==3)) {
        float wet=kind==30 ? 1.-whitewater : u.weather.z;
        float glitter=powr(saturate(dot(r,sun)),mix(90.,310.,wet));
        rgb+=float3(1.,.91,.73)*glitter*shade*wet*(1.-u.weather.x)*(1.-u.sunlight.w);
    }
    if(kind==29) {
        // Three hooded fixtures along the warehouse wall. Only the outward apron
        // catches their light. UV.y is in bay spacings, with the middle bay at zero.
        float bay=clamp(round(i.uv.y),-1.,1.);
        float2 local=float2(i.uv.x,(i.uv.y-bay)*6.5);
        float outward=1.-smoothstep(.1,1.,local.x);
        float pool=outward*exp(-dot((local+float2(1.3,0.))*float2(.31,.55),
                                     (local+float2(1.3,0.))*float2(.31,.55)));
        rgb+=pool*u.sunlight.w*base*float3(1.42,.98,.49);
        // A lifted foot loses contact as the animated heel and toe leave the deck.
        if(distance(i.world,u.eye.xyz)<24.) {
            float occlusion=0.;
            for(int j=0;j<4;j+=2) {
                if(u.playerSoles[j].w>0. && all(abs(u.playerSoles[j].xz-i.world.xz)<.75))
                    occlusion=max(occlusion,aegis::ground_contact(i.world,u.playerSoles[j].xyz,u.playerSoles[j+1].xyz,.103,.135));
                if(u.shoes[j].w>0. && all(abs(u.shoes[j].xz-i.world.xz)<.75))
                    occlusion=max(occlusion,aegis::ground_contact(i.world,u.shoes[j].xyz,u.shoes[j+1].xyz,.103,.135));
            }
            rgb*=1.-.59*occlusion*(1.-smoothstep(14.,24.,distance(i.world,u.eye.xyz)));
        }
        float grain=noise2(i.world.xz*.83);
        rgb=mix(rgb,env,.14*u.weather.z*(.4+.6*grain)*pow(1.-ndv,2.));
    }
    if(kind==31) rgb=mix(rgb,env,.32)+u.sunlight.w*float3(.54,.32,.14);
    // A second dielectric interface sits above the pigmented automotive finish.
    if(kind==10) {
        float coat=.042+.958*pow(1.-ndv,5.);
        rgb=rgb*(1.-coat)+env*coat;
        if(district) {
            float fleck=hash2(floor(i.uv*390.))-.5;
            float detail=1.-smoothstep(.25,1.,length(fwidth(i.uv))*390.);
            float facing=pow(1.-saturate(ndv),2.);
            rgb*=float3(.94,1.09,1.12)*(1.+.32*facing+.09*fleck*detail);
            float3 highlight=aegis::clearcoat_over_direct(float3(0),n,v,sun,float2(.81,.22));
            rgb+=min(highlight,float3(2.))*shade*(1.-.83*u.weather.x)*(1.-u.sunlight.w);
        }
    }
    if(alpha<.9 && kind!=56) {
        float grazing=pow(1.-ndv,4.);
        rgb=mix(base*.14,env,.18+.73*grazing);
        alpha=mix(alpha,.87,grazing);
    }
    if(!inBedroom && u.roomBounds.x < u.roomBounds.z && all(i.world.xz >= u.roomBounds.xy) &&
       all(i.world.xz <= u.roomBounds.zw) && i.world.y >= u.roomLight.w-.03 && i.world.y <= u.roomLight.y+.18) {
        float3 offset = u.roomLight.xyz-i.world;
        float distanceSquared = dot(offset,offset);
        float d2 = max(.003,distanceSquared);
        float3 l = distanceSquared > 1.e-8 ? offset*rsqrt(distanceSquared) : float3(0);
        float falloff = 1.-smoothstep(45.,88.,d2);
        float3 warm = float3(1.,.85,.68)*falloff;
        rgb += warm*(aegis::diffuser_direct(base,metal,rough,dielectricF0,n,v,l,.18*rsqrt(d2))*M_PI_F*
                     (7.5*smoothstep(-.10,.28,l.y)/(1.+d2)) + base*(1.-metal)*(.19/(1.+.11*d2)));
    }
    if (teaWeight > 0.) {
        // Match the warm pendant and two shelf diffusers in QuarterStreetscape.
        constexpr float3 down = float3(0,-1,0);
        float3 arm = float3(16.25,2.798,7.)-i.world;
        // Bound all quadrature nodes by the two ends of each fixed strip.
        float3 pendant = 0;
        if(arm.y>0. && dot(n,arm)+.625*abs(n.z)>-.00001)
            pendant = aegis::strip_direct(base,metal,rough,dielectricF0,n,v,
                                             arm,float3(0,0,.625),down,.0925);
        float3 lampColor = float3(1.,.80,.60);
        if(eyeOpening>0.) {
            float3 target=float3(21.60,2.11,3.70)-i.world;
            float3 dir=teaDirection(target);
            // The ten-vertex iris shell is almost flat. Approximate the
            // corneal dome over its central radius for the reflected strip.
            float3 lateral=(u.model*float4(eyeOffset.x,eyeOffset.y,0,0)).xyz;
            float3 cornea=teaDirection(n+.54*(lateral-n*dot(n,lateral)));
            float glint=powr(saturate(dot(cornea,teaDirection(dir+v))),kind==88 ? 360. : 95.);
            if(u.refinement.y==10.) {
                // Broad reflected service light over the curved eye surface.
                float3 ray=reflect(-v,cornea);
                float coverage=aegis::reflected_disc(dot(ray,dir),.21,.15);
                rgb+=lampColor*(eyeOpening*coverage*1.85*saturate(dot(cornea,dir)));
            }
            rgb+=lampColor*(eyeOpening*glint*saturate(dot(cornea,dir))*6.4/(1.+dot(target,target)));
        }
        float bounce = .24/(1.+.43*dot(arm,arm));
        if(studyRoom>0.) {
            float3 blocker=float3(19.99,1.25,4.25)-i.world;
            float mask=length(blocker)>.215 ? aegis::sphere_shadow(arm,.38,blocker,.19) : 0.;
            if(kind==11) {
                float3 body=float3(u.teaPeople.x,.88,u.teaPeople.y)-i.world;
                float3 host=float3(u.teaPeople.z,.88,u.teaPeople.w)-i.world;
                mask=max(mask,aegis::sphere_shadow(arm,.43,body,.26));
                float nearFoot=length(body.xz);
                if(!plain && u.teaStudy.x>1.5) {
                    mask=max(mask,aegis::sphere_shadow(arm,.43,host,.25));
                    nearFoot=min(nearFoot,length(host.xz));
                }
                rgb*=1.-.35*(1.-smoothstep(.02,.36,nearFoot));
            }
            // Shadow the stone top at the foot of the urn and each tumbler.
            if(abs(i.world.y-1.005)<.003 && n.y>.9) {
                float footprint=length(i.world.xz-float2(19.99,4.25));
                float cup=length(i.world.xz-float2(19.676,4.25));
                rgb*=mix(.28,1.,smoothstep(.169,.254,footprint))*mix(.41,1.,smoothstep(.06,.09,cup));
            }
            if(i.world.x>19.52 && i.world.x<20.50 && i.world.y>1. && metal>.5) {
                // A finite daylight source across the room leave broad highlights on brushed metal.
                float3 tall=float3(13.,2.,6.6)-i.world;
                float3 accent=0;
                if(dot(n,tall)+1.05*abs(n.y)>-.00001)
                    accent=aegis::strip_direct(base,metal,rough,dielectricF0,n,v,
                                                  tall,float3(0,1.05,0),float3(1,0,0),.29);
                rgb+=float3(.82,.93,1.)*accent*38.*(1.-.5*u.weather.x);
            }
            pendant*=1.-mask;
            bounce*=1.-.45*mask;
            // The pendant is an authored warm emitter. Keep the housing silhouette in glossy floors.
            if(kind==11 && r.y>.03) {
                float2 hit=i.world.xz+r.xz*(2.798-i.world.y)/r.y;
                float2 gap=max(abs(hit-float2(16.25,7.))-float2(.0925,.625),0.);
                float blur=.08+rough*rough*1.8;
                rgb+=lampColor*exp(-dot(gap,gap)/(blur*blur))*(.07+.30*transferred);
            }
            if(kind==24) {
                float glint=powr(saturate(dot(r,normalize(arm))),48.);
                rgb+=lampColor*.57*glint*(1.-smoothstep(.2,.48,rough));
            }
            if(kind==36 || kind==37) {
                float sheen=powr(saturate(dot(r,normalize(arm))),8.);
                rgb+=float3(.044,.025,.012)*sheen*(1.-mask);
            }
            if(skinMaterial && (u.refinement.y==1. || (u.refinement.y==9. || u.refinement.y==10.) || (u.refinement.y==7. && u.refinement.z==1.))) {
                // The broad lit service wall wraps onto the lower face and
                // hands. Attenuate by solid angle and the kettle occluder.
                float3 toWall=float3(21.68,1.64,3.72)-i.world;
                float wallMask=length(blocker)>.215 ? aegis::sphere_shadow(toWall,1.22,blocker,.19) : 0.;
                float3 reflected=aegis::patch_return(toWall,n,float3(-1,0,0),
                    1.22,float3(2.7,2.38,2.08),float3(.53,.60,.58),1.-wallMask);
                rgb+=base*reflected*studyRoom;
                if(humanFace) {
                    // Low-frequency wall reflection over the forehead, nose
                    // and cheekbones. Share the same kettle visibility.
                    float3 dir=teaDirection(toWall);
                    float coverage=aegis::reflected_disc(dot(reflect(-v,n),dir),.56,.49);
                    rgb+=reflected*coverage*(.044+.09*(1.-rough))*studyRoom;
                }
            }
            if(skinMaterial) {
                float3 scatter=aegis::thin_wrap(dot(n,normalize(arm)),.9);
                if(u.refinement.y==6. || u.refinement.y==7. || (u.refinement.y==9. || u.refinement.y==10.))
                    scatter=aegis::diffuse_wrap_rgb(dot(n,normalize(arm)),float3(.43,.25,.16));
                rgb+=base*lampColor*(.35*scatter*(1.-mask));
                float edge=powr(1.-saturate(dot(n,v)),3.);
                rgb+=base*float3(.13,.052,.031)*edge*saturate(dot(-n,normalize(arm)));
            }
        }
        rgb += teaWeight*lampColor*((studyRoom>0. ? 24. : 19.)*pendant + base*(1.-metal)*bounce);
        if(i.world.x>18.2 && i.world.y<2.16) {
            constexpr float2 strips[2]={{3.7,.789},{6.68,.979}};
            float mask=smoothstep(18.2,18.9,i.world.x)*(1.-smoothstep(2.09,2.16,i.world.y));
            for(float2 strip : strips) {
                float3 offset=float3(21.51,2.156,strip.x)-i.world;
                if(offset.y<=0. || dot(n,offset)+strip.y*abs(n.z)<-.00001) continue;
                float3 task=aegis::strip_direct(base,metal,rough,dielectricF0,n,v,
                                                offset,float3(0,0,strip.y),down,.017);
                rgb+=float3(1.,.88,.72)*(1.95*teaWeight*mask)*task;
            }
        }
    }
    bool hospital=all(i.world.xz>float2(10.,-21.)) && all(i.world.xz<float2(21.,-12.));
    bool ticket=all(i.world.xz>float2(-20.,-17.)) && all(i.world.xz<float2(-10.,-8.));
    if((hospital||ticket) && i.world.y<3.4) {
        float2 center=hospital?float2(15.5,-16.5):float2(-15.,-12.5);
        for(int j=0;j<2;j++) {
            float3 d=float3(center.x,3.29,center.y+(j==0?-1.7:1.7))-i.world;
            rgb+=base*float3(.94,.94,.84)*max(.07,dot(n,normalize(d)))*2.05/(1.+dot(d,d));
        }
    }
    if(kind==20) {rgb=env*float3(.90,.97,.96);alpha=.095+.34*pow(1.-ndv,4.);}
    if(u.sunlight.w>0. && abs(i.world.x)<9.48) {
        constexpr float lampZ[]={MR_AVENUE_LAMPS};
        float dz=250.;
        for(uint j=0;j<sizeof(lampZ)/sizeof(float);j++) if(abs(lampZ[j]-i.world.z)<abs(dz)) dz=lampZ[j]-i.world.z;
        float3 d=float3((i.world.x>=0.?8.11:-8.11)-i.world.x,4.59-i.world.y,dz);
        float down=smoothstep(.0,.6,normalize(d).y);
        rgb+=base*float3(1.0,.74,.44)*down*max(0.,dot(n,normalize(d)))*u.sunlight.w*(7.5+night*24.)/(1.+dot(d,d));
        if(u.wheelPlane.w==0.) {
            float2 f=u.carLamps.zw;
            if(dot(f,f)>.9 && i.world.y<1.45) {
                float2 side=float2(-f.y,f.x);
                float2 rel=i.world.xz-u.carLamps.xy;
                float run=dot(f,rel)-1.92;
                if(run>0.) {
                    float across=abs(dot(side,rel));
                    float spread=.45+.15*run;
                    float cone=1.-smoothstep(spread,spread+.65,abs(across-.61));
                    rgb+=base*float3(1.12,.98,.75)*cone*(1.-smoothstep(5.,23.,run))*u.sunlight.w*.85;
                }
            }
        }
    }
    // Shadow the lit surface and reflected sky together. No additional
    // shadow map or scene-length traffic loop on individual pixels.
    if(u.wheelPlane.w>0. && (carriageway || kind==3 || kind==29 || kind==32) && geometricNormal.y>.48) {
        float2 offset=roadPoint-u.carLamps.xy;
        float near2=dot(offset,offset);
        float mask=0.;
        if(near2<750.) {
            float2 q=wheelFrame(offset,u.districtStudy.yz);
            float h=i.world.y-axleHeight(q,u.wheelPlane);
            if(near2<12. && abs(h)<.4) mask=hatchOcclusion(q);
            if(dot(u.carLamps.zw,u.carLamps.zw)>.9) {
                rgb+=base*dippedLamp(q,h,u.sunlight.w,u.weather.y);
                if(near2<52. && abs(h)<.38) {
                    float stop=u.wheelPlane.w-1.;
                    float jitter=(noise2(roadPoint*float2(8.1,3.7))-.5)*.12;
                    float glints=noise2(roadPoint*float2(13.,31.));
                    float breakup=mix(.18+1.42*glints*glints,.59,smoothstep(.02,.12,length(pixelX)+length(pixelY)));
                    rgb+=float3(1.,.044,.015)*breakup*wakeFilm(q,wetRoad,u.sunlight.w,stop,jitter);
                }
            }
        }
        if(abs(i.world.y-.036)<.32 && abs(i.world.x)<228. && abs(i.world.z)<228.) {
            for(int car=0;car<4;++car) {
                float4 axis=u.commuterFrames[car];
                if(dot(axis.zw,axis.zw)<.9) break;
                float2 rel=roadPoint-axis.xy;
                if(dot(rel,rel)<12.) mask=max(mask,hatchOcclusion(wheelFrame(rel,axis.zw)));
            }
        }
        rgb*=1.-mask;
    }
    if(kind==21) rgb+=float3(1.0,.79,.51)*u.sunlight.w;
    if(kind==22 && (u.living.z>0. || dot(u.carLamps.zw,u.carLamps.zw)>.9))
        rgb+=float3(1.6,1.45,1.19)*max(u.sunlight.w,u.wheelPlane.w>0. ? .33*u.weather.y : 0.);
#if MR_LANDSCAPE
    if(showcase && kind==20 && geometricNormal.z>.95) {
        // Dirt remains on the outside of the two recessed display panes.
        // Use an uninterrupted reflected sky above the awning cutoff.
        float2 z=i.world.xy;
        float width=length(abs(pixelX)+abs(pixelY));
        float wipe=aegis_land::terrain_signal(z*float2(19.,1.9),width*19.);
        float tide=1.-smoothstep(.69,.85,room.y+.042*wipe);
        float edge=1.-smoothstep(.01,.086,abs(abs(room.x)-3.16));
        float3 sky=regionalSky(i.world,r,u);
        float shade=1.-smoothstep(2.48,2.83,room.y+1.96*r.y/max(.07,r.z));
        rgb=mix(rgb,sky*float3(.69,.77,.8),.51*shade*smoothstep(-.18,.14,r.y));
        alpha=saturate(alpha+.075*wipe+.16*tide+.08*edge);
    }
#endif
    if(atelier && kind==20) {
        float2 pane=room.xy;
        float streak=noise2(pane*float2(24.,3.));
        float film=smoothstep(.53,.84,streak+.17*noise2(pane*52.));
        float sill=1.-smoothstep(.66,.91,pane.y);
        alpha=saturate(alpha+.05+.11*film+.19*sill);
        rgb=mix(rgb,float3(.33,.28,.19),.18*film+.39*sill);
    }
    if(kind==16) {rgb=mix(float3(.48,.55,.51),env,.55);alpha=.19+.49*pow(1.-ndv,3.);}
    if(studyRoom>0. && kind==16) {
        float3 behind=mix(float3(.42,.34,.23),float3(.28,.087,.022),
                          step(i.world.y,1.018+u.interaction.y*.076));
        // A reflected strip from the actual shelf housing, softened near the rim.
        float4 exitPoint=aegis::interior_exit(i.world,r,float3(9.75,1.005,.25),float3(21.5,2.798,10.75));
        float3 gap=max(abs(exitPoint.xyz-float3(21.5,2.156,3.7))-float3(.02,.025,.81),0.);
        env+=exitPoint.w*float3(5.,4.6,3.7)*exp(-dot(gap,gap)*48.);
        rgb=aegis::sheet_radiance(env,behind,float3(11.,3.,8.),.0035,ndv,1.51);
        float lip=smoothstep(1.098,1.103,i.world.y);
        float highlight=powr(saturate(dot(r,normalize(float3(-.35,.48,.8)))),48.);
        rgb+=float3(1.,.91,.76)*(.48*lip+1.65*highlight);
        alpha=.18+.54*powr(1.-saturate(ndv),4.)+.19*lip;
    }
    if(kind==12) rgb+=base*1.65;
    // The eleven existing Sangam fixtures share a canopy. Evaluate just
    // the closest bay on the lower ticket wall and paved approach at dusk.
    if(u.quality.w>.5 && u.terrainWindow.z>u.terrainWindow.x && u.sunlight.w>.45
       && abs(i.world.x-720.)<33. && i.world.z>=-1256.5 && i.world.z< -1248.
       && (kind==32 || kind==7 || kind==8 || kind==27)) {
        float x=i.world.x-720.;
        float bay=clamp(round(x/5.6),-5.,5.);
        float2 delta=float2(x-5.6*bay,i.world.z+1254.3);
        float pool=saturate(1.-dot(delta,delta)/20.);
        rgb+=base*float3(1.45,.86,.38)*smoothstep(.45,.95,u.sunlight.w)*pool*pool;
    }
    if((district || u.wheelPlane.w>0.) && kind==14) rgb+=float3(1.04,.032,.006)*max(.38*u.weather.y,u.sunlight.w);
    if(kind==14 && u.color.w>.5) rgb+=float3(1.68,.035,.013);
    if(kind==15 && u.color.w>.5) rgb+=float3(1.22,1.17,.97);
    if(!plain && u.teaStudy.y>.001 && alpha>.99 && u.eye.x>14. && u.eye.x<21.) {
        // One soft plume above the liquid. Only integrate up to the opaque surface.
        float3 origin=float3(19.676,1.018+.076*u.interaction.y,4.25);
        float3 ray=-v;
        float t=dot(origin+float3(0,.13,0)-u.eye.xyz,ray);
        float3 local=u.eye.xyz+ray*t-origin;
        if(t>0. && length(local)<.24) {
            float end=length(i.world-u.eye.xyz);
            float density=0.;
            for(int j=0;j<10;++j) {
                float stepT=t+(float(j)-4.5)*.035;
                float3 q=u.eye.xyz+ray*stepT-origin;
                // Samples are ordered by distance. Once behind the opaque
                // surface all remaining steps are occluded as well.
                if(stepT>end) break;
                if(stepT<=0. || q.y<=0. || q.y>.32) continue;
                float time=u.phase.x*3.4;
                float drift=q.y*(.19+.13*sin(time*3.-q.y*21.));
                float radius=.021+.16*q.y;
                float2 gap=q.xz-float2(drift,.012*sin(3.1*time-q.y*30.));
                // Beyond five radii the density is below 1.4e-11.
                if(dot(gap,gap)>25.*radius*radius) continue;
                float noise=noise2(float2(q.z*52.,q.y*31.-time*3.));
                density+=exp(-dot(gap,gap)/(radius*radius))*noise*(1.-q.y/.32);
            }
            rgb=mix(rgb,float3(.86,.79,.67),1.-exp(-.19*density*u.teaStudy.y));
        }
    }
    if(standing>0.) {
        float3 mirror=regionalSky(i.world,r,u);
        // Project a warm fascia reflection only along rays that reach the shop row.
        float t=(279.-i.world.z)/min(r.z,-.001);
        float2 hit=i.world.xy+t*r.xy;
        float local=hit.x-1145.-11.*clamp(round((hit.x-1145.)/11.),0.,7.);
        if(showcase) {
            float center=1145.+11.*clamp(round((hit.x-1145.)/11.),0.,7.);
            float4 panel=aegis::panel_hit(float3(i.world.x-center,-3.5,i.world.z-279.),r,float2(4.9,3.5),48.);
            if(panel.w>0.) {
                float light=1.-smoothstep(.014,.085,abs(panel.y+.19));
                float panes=step(.09,fract((panel.x+1.)*3.));
                mirror=float3(.078,.068,.059)+float3(1.,.72,.38)*(light+.16*panes);
            }
        } else if(r.z<-.001 && t>0. && abs(local)<4.9 && t*r.y<7.) {
            float lit=1.-smoothstep(.03,.23,abs(t*r.y-2.86));
            mirror=float3(.06,.053,.045)+float3(1.,.72,.38)*lit;
        }
        if(showcase && u.roadReflection.w==2.) {
            constexpr sampler gloss(coord::normalized,address::clamp_to_edge,filter::linear);
            float2 uv=i.position.xy/u.roadReflection.xy+clamp(n.xz,-.12,.12)*.026;
            float weight=aegis::planar_weight(uv,i.world.y-u.roadReflection.z,.36,rough);
            float2 spread=(.52+2.*rough)/float2(road.get_width(),road.get_height());
            float3 reflected=.5*road.sample(gloss,uv,level(0.)).rgb
                +.25*road.sample(gloss,uv-spread,level(0.)).rgb
                +.25*road.sample(gloss,uv+spread,level(0.)).rgb;
            mirror=mix(mirror,reflected,weight);
        }
        rgb=mix(rgb,mirror,standing*(.11+.72*powr(saturate(1.-ndv),4.)));
    }
    if(surfaceStudy && u.weather.y>0. && !inShop) {
        float3 centre=float3(1174.,u.shopFloors.x+1.1,291.);
        float haze=aegis::mist_opacity(u.eye.xyz-centre,i.world-centre,12.,.024*u.weather.y);
        rgb=mix(rgb,float3(.38,.44,.49)*(1.-.72*u.sunlight.w),haze);
    }
    // Planar radiance is exposed by the receiving camera exactly once.
    if(!plain && u.living.w>2. && u.clipPlane.y==0.) {
        float nearMarket=1.-smoothstep(56.,111.,distance(u.eye.xz,float2(1184.,286.)));
        float adapted=exp2(mix(-.16,.36,u.weather.x)*nearMarket);
        if(marketLighting && u.shopFloors.z>0. && nearMarket>0.) {
            float inside=(1.-smoothstep(3.5,4.7,min(abs(u.eye.x-1167.),abs(u.eye.x-1178.))))
                         *smoothstep(0.,3.,279.-u.eye.z)*smoothstep(270.,272.,u.eye.z);
            // The lane is calibrated at EV 11. Bias ISO smoothly through the
            // doorway while keeping shutter and aperture fixed.
            float iso=mix(100.,148.,u.weather.x)*(1.+inside*.43);
            float ev=aegis::camera_stops(4.,1./128.,iso,11.);
            rgb=mix(rgb,aegis::expose_sdr(rgb,ev,.68),nearMarket);
        } else {
            rgb*=adapted;
            rgb/=1.+nearMarket*.32*max(rgb-.65,0.);
        }
    }
    if(optical && i.color.w<.5) {
        // Soft window catchlight moves with view, independent of pigment.
        float3 ray=reflect(-v,n);
        float3 opening=normalize(float3(-.36,.72,.18)+v);
        float sheen=powr(saturate(dot(ray,opening)),115.);
        rgb+=float3(.70,.79,.86)*sheen*(.64-.46*u.sunlight.w);
    }
    return half4(half3(quarterAerialPerspective(rgb,i.world,u)),half(alpha));
}

// Deterministic, periodic masonry recipes baked once into linear R8 mip chains.
// One repeat measures 4 m (lime), 8 m (formed concrete), or 8 m (brick).
static float masonryHash(uint2 p) {
    uint h = p.x * 0x9e3779b9u + p.y * 0x85ebca77u;
    h ^= h >> 15; h *= 0xc2b2ae3du; h ^= h >> 16;
    return float(h & 65535u) / 65535.;
}
static float masonryValue(uint2 p, uint kind) {
    float grit = masonryHash(p), clump = masonryHash(p >> 3);
    float value = .56 + .09*(grit-.5) + .06*(clump-.5);
    if (kind == 27u) {
        // 32 stretchers and 96 courses in 8 m, with alternating half-brick offsets.
        uint row = (p.y * 96u) >> 14;
        uint sx = p.x + (row & 1u)*256u;
        float2 cell = float2(float(sx & 511u)/512., float((p.y*96u) & 16383u)/16384.);
        float2 edge = min(cell,1.-cell)*float2(0.25,8./96.);
        float fired = smoothstep(.003,.0065,min(edge.x,edge.y)+.0018*(clump-.5));
        value = mix(.28+.07*grit,.65+.18*(masonryHash(uint2((sx>>9)&31u,row))-.5)+.09*(clump-.5)+.08*(grit-.5),fired);
    } else if (kind == 26u) {
        uint row = p.y >> 8;
        uint sx = p.x + (row & 1u)*1024u;
        float seam = min(float(min(p.y & 255u,255u-(p.y & 255u))),float(min(sx & 2047u,2047u-(sx & 2047u))));
        float2 hole = float2(p % uint2(1024)) - 512.;
        value += .055*(masonryHash(uint2((sx>>11)&3u,row))-.5)-.18*(1.-smoothstep(0.,4.,seam))-.22*(1.-smoothstep(7.,12.,length(hole)));
    } else {
        value += .08*(masonryHash(p>>5)-.5) - .12*step(.954,clump)*smoothstep(.35,.75,grit);
    }
    return value;
}

kernel void cityMasonry(texture2d<float, access::write> out [[texture(0)]],
                        constant uint &kind [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    // Preserve metric courses and mortar when dropping the finest level.
    // Filter the exact source footprint without allocating a larger map.
    uint edge = kind == 27u ? 16384u : (kind == 26u ? 8192u : 4096u);
    float value;
    if(out.get_width() == edge) {
        value = masonryValue(p, kind);
    } else if(out.get_width() == edge / 4u) {
        uint2 origin = p * 4u;
        float sum = 0.;
        for(uint y=0u;y<4u;++y)
            for(uint x=0u;x<4u;++x)
                sum += masonryValue(origin+uint2(x,y),kind);
        value = sum*.0625;
    } else {
        uint2 origin = p * 2u;
        value = .25f * (masonryValue(origin,kind) + masonryValue(origin+uint2(1,0),kind)
                      + masonryValue(origin+uint2(0,1),kind) + masonryValue(origin+uint2(1,1),kind));
    }
    out.write(float4(value,0,0,1),p);
}

kernel void teaStationaryResolve(texture2d<half, access::read> current [[texture(0)]],
                                  texture2d<half, access::read> prior [[texture(1)]],
                                  texture2d<half, access::write> output [[texture(2)]],
                                  uint2 pixel [[thread_position_in_grid]]) {
    if(pixel.x>=current.get_width() || pixel.y>=current.get_height()) return;
    output.write(half4(aegis::stationary_pair(float4(current.read(pixel)),float4(prior.read(pixel)))),pixel);
}
