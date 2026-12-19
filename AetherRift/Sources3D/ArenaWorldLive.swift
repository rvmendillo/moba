import SceneKit
import UIKit

/// "Live Map" theme: the same arena dressed as a real daytime city seen from above,
/// like a 3D satellite map. Gameplay layout (lanes, river, walls, brush) is unchanged.
extension ArenaRenderer {
    static var liveMap = false
    static var livePhoto:UIImage?
    static let livePlaces:[(name:String,lat:Double,lon:Double,span:Double)] = [
        ("Manila · Rizal Park",14.5826,120.9787,900),("Tokyo · Shibuya",35.6595,139.7005,800),
        ("New York · Central Park",40.7794,-73.9632,1100),("Paris · Champ de Mars",48.8556,2.2986,900),
        ("Dubai · Downtown",25.1972,55.2744,1000),("Sydney · Opera House",-33.8572,151.2153,900)]

    func liveSky()->UIImage {
        let format=UIGraphicsImageRendererFormat();format.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:512,height:256),format:format).image{ctx in
            let colors=[UIColor(rgb:0x4E8FD6).cgColor,UIColor(rgb:0x9CC7EE).cgColor,UIColor(rgb:0xDCE9F2).cgColor] as CFArray
            ctx.cgContext.drawLinearGradient(CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,0.6,1])!,start:.zero,end:CGPoint(x:0,y:256),options:[])
            UIColor(white:1,alpha:0.55).setFill()
            for i in 0..<14 {let x=CGFloat((i*97)%512),y=CGFloat(30+(i*41)%120);for k in 0..<4{ctx.cgContext.fillEllipse(in:CGRect(x:x+CGFloat(k)*18,y:y-CGFloat(k%2)*8,width:46,height:24))}}
        }
    }
    private func liveTexture(_ base:UInt32,_ speck:UInt32,count:Int,seed:UInt64)->UIImage {
        let format=UIGraphicsImageRendererFormat();format.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:256,height:256),format:format).image{ctx in
            UIColor(rgb:base).setFill();ctx.fill(CGRect(x:0,y:0,width:256,height:256))
            var s=seed
            func next()->CGFloat{s=s &* 6364136223846793005 &+ 1442695040888963407;return CGFloat(s>>40)/CGFloat(1<<24)}
            for _ in 0..<count {UIColor(rgb:speck).withAlphaComponent(0.25+next()*0.35).setFill();let w=1+next()*3;ctx.cgContext.fillEllipse(in:CGRect(x:next()*256,y:next()*256,width:w,height:w))}
        }
    }
    private func windowTexture(_ tint:UInt32)->UIImage {
        let format=UIGraphicsImageRendererFormat();format.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:128,height:128),format:format).image{ctx in
            UIColor(rgb:tint).setFill();ctx.fill(CGRect(x:0,y:0,width:128,height:128))
            for row in 0..<8 {for col in 0..<6 {
                let lit=(row*7+col*3)%5==0
                UIColor(rgb:lit ? 0xF6E3A6:0x2C3E52).withAlphaComponent(0.9).setFill()
                ctx.fill(CGRect(x:CGFloat(col)*21+4,y:CGFloat(row)*16+3,width:13,height:10))
            }}
        }
    }
    private func texturedMaterial(_ img:UIImage,repeatX:Float,repeatY:Float,rough:CGFloat)->SCNMaterial {
        let m=SCNMaterial();m.lightingModel = .physicallyBased;m.diffuse.contents=img;m.roughness.contents=rough;m.metalness.contents=0.0
        m.diffuse.wrapS = .repeat;m.diffuse.wrapT = .repeat;m.diffuse.contentsTransform=SCNMatrix4MakeScale(repeatX,repeatY,1);m.diffuse.mipFilter = .linear
        return m
    }
    func buildLiveMapTerrain(){
        let batch=SCNNode()
        // park grass ground
        let ground=mesh(SCNPlane(width:260,height:260),.white,SCNVector3(50,-0.14,-50),world);ground.eulerAngles.x = -.pi/2
        ground.geometry?.materials=[texturedMaterial(liveTexture(0x5E8A45,0x8CB060,count:5000,seed:3),repeatX:40,repeatY:40,rough:0.95)]
        let photo=Self.livePhoto
        if let photo {
            // real satellite imagery under the arena (Apple Maps), edges blend into grass
            let sat=mesh(SCNPlane(width:132,height:132),.white,SCNVector3(50,-0.1,-50),world);sat.eulerAngles.x = -.pi/2
            let m=SCNMaterial();m.lightingModel = .physicallyBased;m.diffuse.contents=photo;m.roughness.contents=0.92;m.metalness.contents=0.0;m.diffuse.mipFilter = .linear;m.diffuse.maxAnisotropy=8
            sat.geometry?.materials=[m]
        }
        let asphalt=liveTexture(0x3E4247,0x6A6E72,count:3500,seed:9)
        // roads with sidewalks and dashed center lines
        for path in Battlefield.lanes {for (a,b) in zip(path,path.dropFirst()) {
            _=line(a,b,width:8.2,color:UIColor(rgb:0xB9B4AA),parent:batch,height:-0.06)
            let road=line(a,b,width:6.2,color:.white,parent:batch,height:-0.02)
            road.geometry?.materials=[texturedMaterial(asphalt,repeatX:2,repeatY:Float(a.distance(b)/4),rough:0.85)];if photo != nil {road.geometry?.firstMaterial?.transparency=0.45}
            let d=(b-a).normalized;var t=1.0
            while t<a.distance(b)-1 {let p=a+d*t;_=line(p,p+d*1.4,width:0.16,color:UIColor(rgb:0xF2D36B),parent:batch,height:0.0);t+=3.2}
        }}
        // canal along the river line with concrete banks
        _=line(V2(-6,106),V2(106,-6),width:10.5,color:UIColor(rgb:0xA9A69E),parent:batch,height:-0.05)
        let water=mesh(SCNPlane(width:7,height:158),UIColor(rgb:0x2F6E8F),SCNVector3(50,0.1,-50),world,metal:0.2);water.eulerAngles=SCNVector3(-Float.pi/2,Float.pi/4,0)
        water.geometry?.firstMaterial?.roughness.contents=0.12
        for p in [V2(12,88),V2(50,50),V2(88,12)] {let br=SCNNode();br.position=SCNVector3(Float(p.x),0,Float(-p.y));br.eulerAngles.y = -.pi/4;batch.addChildNode(br)
            _=box(6.4,0.3,10,UIColor(rgb:0x8A8C8E),SCNVector3(0,0.2,0),br,bevel:0.05)
            for side:Float in [-1,1]{_=box(0.2,0.6,10,UIColor(rgb:0xC8C8C4),SCNVector3(side*3.1,0.6,0),br,bevel:0.03)}}
        // city blocks on wall positions
        let walls=[0x8E9AA8,0xB7A58C,0x9C8F84,0xA6B2B8,0xC9BFAE] as [UInt32]
        for (i,rock) in Battlefield.rocks.enumerated() where photo == nil {
            for j in 0..<3 {
                let r=rock.radius*(j==0 ? 0.75:0.5);let h=CGFloat(4+((i*5+j*3)%7)*2)
                let p=SCNVector3(Float(rock.position.x)+Float(j-1)*1.5,Float(h/2),Float(-rock.position.y)+Float(j%2)*0.8)
                let b=box(CGFloat(r*1.5),h,CGFloat(r*1.4),.white,p,batch,bevel:0.04)
                let facade=texturedMaterial(windowTexture(walls[(i+j)%walls.count]),repeatX:Float(r)/1.5,repeatY:Float(h)/4,rough:0.55)
                let roof=SCNMaterial();roof.lightingModel = .physicallyBased;roof.diffuse.contents=UIColor(rgb:0x5B5F63);roof.roughness.contents=0.9
                b.geometry?.materials=[facade,facade,facade,facade,roof,roof]
                _=box(0.8,0.5,0.8,UIColor(rgb:0xBFC3C7),SCNVector3(0,Float(h/2)+0.25,0),b,bevel:0.05,metal:0.4)
            }
        }
        // hedges where brush is
        for (i,p) in Battlefield.brush.enumerated() {for j in 0..<9 {let a=Double(j)*0.7,r=Double(j%3)*1.1
            _=sphere(0.9,UIColor(rgb:(i+j)%2==0 ? 0x3F6E33:0x4E7F3B),SCNVector3(Float(p.x+cos(a)*r),0.55,Float(-(p.y+sin(a)*r))),batch,scale:SCNVector3(1.3,0.8,1.3))}}
        // street trees, lamp posts and parked cars
        let cars=[0xC23B3B,0xE8E6E1,0x2D4E8C,0x1E1F22,0xD9B43C] as [UInt32]
        for (k,path) in Battlefield.lanes.enumerated() {for (a,b) in zip(path,path.dropFirst()) {
            let d=(b-a).normalized,side=V2(-d.y,d.x);var t=4.0;var n=k
            while t<a.distance(b)-2 {
                let q=a+d*t+side*5.0
                _=cylinder(0.12,1.6,UIColor(rgb:0x5A4632),SCNVector3(Float(q.x),0.8,Float(-q.y)),batch)
                _=sphere(1.0,UIColor(rgb:0x467A38),SCNVector3(Float(q.x),2.2,Float(-q.y)),batch,scale:SCNVector3(1,0.9,1))
                if n%3==0 && photo == nil {let c=a+d*(t+2)+side*(-4.1);let car=box(1.1,0.55,2.2,UIColor(rgb:cars[n%cars.count]),SCNVector3(Float(c.x),0.3,Float(-c.y)),batch,bevel:0.18,metal:0.6);car.eulerAngles.y=Float(atan2(d.x,-d.y))
                    _=box(0.9,0.4,1.1,UIColor(rgb:0x22303D),SCNVector3(0,0.42,-0.1),car,bevel:0.12,metal:0.3)}
                n+=1;t+=8
            }
        }}
        // base plazas with fountains
        for team in 0...1 {let p=Battlefield.bases[team],root=SCNNode();root.position=SCNVector3(Float(p.x),0,Float(-p.y));batch.addChildNode(root)
            _=cylinder(7.2,0.16,UIColor(rgb:0xD6D0C4),SCNVector3Zero,root)
            _=cylinder(2.2,0.5,UIColor(rgb:0xB0A99C),SCNVector3(0,0.3,0),root);_=cylinder(1.9,0.1,UIColor(rgb:0x4D9BC4),SCNVector3(0,0.56,0),root)
            _=ring(6.4,color:team==0 ? Self.blue:Self.red,parent:root,height:0.18)}
        mergeStaticMaterials(batch);world.addChildNode(batch.flattenedClone())
    }
}
