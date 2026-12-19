import SceneKit
import UIKit

/// Procedural "stylized-realistic" surfaces: a height field per surface is turned into
/// matching albedo, normal and roughness maps so lighting reveals real surface detail.
enum SurfaceKind { case snow, cobble, rock, bark, ice }

final class SurfaceLibrary {
    static let shared = SurfaceLibrary()
    private var cache:[String:(UIImage,UIImage,UIImage)] = [:]
    private let size = 512

    func maps(_ kind:SurfaceKind)->(albedo:UIImage, normal:UIImage, rough:UIImage) {
        let key = "\(kind)"
        if let c = cache[key] { return c }
        let h = height(kind)
        let result = (albedo(kind, h), normalMap(h, strength: kind == .snow ? 2.2 : kind == .ice ? 1.2 : 5.0), roughness(kind, h))
        cache[key] = result
        return result
    }

    func apply(_ kind:SurfaceKind, to m:SCNMaterial, tiles:Float) {
        let t = maps(kind)
        m.lightingModel = .physicallyBased
        m.diffuse.contents = t.albedo
        m.normal.contents = t.normal
        m.roughness.contents = t.rough
        m.metalness.contents = 0.0
        for p in [m.diffuse, m.normal, m.roughness] as [SCNMaterialProperty] {
            p.wrapS = .repeat; p.wrapT = .repeat
            p.contentsTransform = SCNMatrix4MakeScale(tiles, tiles, 1)
            p.mipFilter = .linear
            p.maxAnisotropy = 8
        }
        if kind == .ice { m.metalness.contents = 0.15; m.transparency = 0.92 }
    }

    // MARK: height fields (tileable value noise + feature layers)
    private func hash(_ x:Int, _ y:Int, _ seed:Int)->Float {
        var n = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ seed &* 2147483647)
        n = (n ^ (n >> 13)) &* 1274126177
        return Float((n ^ (n >> 16)) & 0xffff) / 65535.0
    }
    private func noise(_ x:Float, _ y:Float, period:Int, seed:Int)->Float {
        let xi = Int(floor(x)), yi = Int(floor(y)); let fx = x - Float(xi), fy = y - Float(yi)
        func h(_ a:Int, _ b:Int)->Float { hash(((a % period) + period) % period, ((b % period) + period) % period, seed) }
        let ux = fx*fx*(3-2*fx), uy = fy*fy*(3-2*fy)
        let a = h(xi,yi), b = h(xi+1,yi), c = h(xi,yi+1), d = h(xi+1,yi+1)
        return (a + (b-a)*ux) + ((c + (d-c)*ux) - (a + (b-a)*ux))*uy
    }
    private func fbm(_ u:Float, _ v:Float, base:Int, octaves:Int, seed:Int)->Float {
        var s:Float = 0, amp:Float = 0.5, f = base
        for o in 0..<octaves { s += amp * noise(u*Float(f), v*Float(f), period:f, seed:seed+o); amp *= 0.5; f *= 2 }
        return s
    }
    private func height(_ kind:SurfaceKind)->[Float] {
        var hgt = [Float](repeating:0, count:size*size)
        let cells = 9
        var centers:[(Float,Float)] = []
        if kind == .cobble { for j in 0..<cells { for i in 0..<cells { centers.append(((Float(i)+0.2+hash(i,j,7)*0.6)/Float(cells), (Float(j)+0.2+hash(i,j,9)*0.6)/Float(cells))) } } }
        for y in 0..<size { for x in 0..<size {
            let u = Float(x)/Float(size), v = Float(y)/Float(size)
            var h:Float
            switch kind {
            case .snow:
                h = fbm(u,v,base:4,octaves:6,seed:3)*0.8 + fbm(u,v,base:32,octaves:2,seed:11)*0.2
            case .rock:
                let n = fbm(u,v,base:4,octaves:6,seed:21)
                h = abs(n*2-1); h = 1 - h; h = h*h*0.7 + fbm(u,v,base:16,octaves:3,seed:5)*0.3
            case .bark:
                h = 0.5 + 0.5*sin(u*Float.pi*2*14 + fbm(u,v,base:4,octaves:4,seed:8)*6) * 0.6 + fbm(u,v,base:8,octaves:3,seed:2)*0.4
            case .ice:
                h = fbm(u,v,base:2,octaves:5,seed:31)*0.6 + fbm(u,v,base:8,octaves:2,seed:4)*0.15
            case .cobble:
                var d1:Float = 9, d2:Float = 9
                let gx = Int(u*Float(cells)), gy = Int(v*Float(cells))
                for oj in -1...1 { for oi in -1...1 {
                    let ci = gx+oi, cj = gy+oj
                    let wi = ((ci % cells)+cells)%cells, wj = ((cj % cells)+cells)%cells
                    let c = centers[wj*cells+wi]
                    let cx = c.0 + Float(ci-wi)/Float(cells), cy = c.1 + Float(cj-wj)/Float(cells)
                    let dx = u-cx, dy = v-cy; let d = sqrt(dx*dx+dy*dy)
                    if d < d1 { d2 = d1; d1 = d } else if d < d2 { d2 = d }
                }}
                let edge = min(1, (d2-d1)*Float(cells)*3.2)
                h = edge*0.85 + fbm(u,v,base:16,octaves:3,seed:13)*0.15
            }
            hgt[y*size+x] = h
        }}
        return hgt
    }
    // MARK: maps
    private func image(_ pixel:(Int,Int)->(UInt8,UInt8,UInt8))->UIImage {
        var data = [UInt8](repeating:255, count:size*size*4)
        for y in 0..<size { for x in 0..<size { let p = pixel(x,y); let i = (y*size+x)*4; data[i]=p.0; data[i+1]=p.1; data[i+2]=p.2 } }
        let provider = CGDataProvider(data: Data(data) as CFData)!
        let cg = CGImage(width:size, height:size, bitsPerComponent:8, bitsPerPixel:32, bytesPerRow:size*4, space:CGColorSpaceCreateDeviceRGB(), bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue), provider:provider, decode:nil, shouldInterpolate:true, intent:.defaultIntent)!
        return UIImage(cgImage:cg)
    }
    private func at(_ h:[Float], _ x:Int, _ y:Int)->Float { h[((y+size)%size)*size + (x+size)%size] }
    private func byte(_ f:Float)->UInt8 { let v:Float = max(0, min(255, f*255)); return UInt8(v) }
    private func normalMap(_ h:[Float], strength:Float)->UIImage {
        image { x,y in
            let dx:Float = (self.at(h,x+1,y)-self.at(h,x-1,y))*strength
            let dy:Float = (self.at(h,x,y+1)-self.at(h,x,y-1))*strength
            let l:Float = (dx*dx+dy*dy+1).squareRoot()
            let nx:Float = -dx/l*0.5+0.5
            let ny:Float = -dy/l*0.5+0.5
            let nz:Float = 1/l*0.5+0.5
            return (self.byte(nx), self.byte(ny), self.byte(nz))
        }
    }
    private func roughness(_ kind:SurfaceKind, _ h:[Float])->UIImage {
        image { x,y in
            let v = h[y*size+x]
            let r:Float
            switch kind { case .snow: r = 0.78 - v*0.25; case .ice: r = 0.08 + v*0.12; case .cobble: r = 0.95 - v*0.35; case .rock: r = 0.9 - v*0.2; case .bark: r = 0.92 }
            let b = UInt8(max(0,min(255,r*255))); return (b,b,b)
        }
    }
    private func albedo(_ kind:SurfaceKind, _ h:[Float])->UIImage {
        image { x,y in
            let v = h[y*size+x], g = self.fbm(Float(x)/Float(self.size), Float(y)/Float(self.size), base:8, octaves:3, seed:77)
            var c:(Float,Float,Float)
            switch kind {
            case .snow:
                c = (0.84+v*0.14, 0.89+v*0.1, 0.98)
                c.0 -= (1-v)*0.08; c.1 -= (1-v)*0.05
                if self.hash(x,y,99) > 0.9985 { c = (1,1,1) }
            case .cobble:
                let stone = 0.42+g*0.22
                c = v > 0.18 ? (stone*0.92, stone*0.96, stone*1.06) : (0.2, 0.22, 0.26)
                if v > 0.18 && g > 0.62 { c = (c.0+0.25, c.1+0.27, c.2+0.3) } // snow dusting on stone tops
            case .rock:
                let s = 0.34+v*0.3+g*0.1; c = (s*0.9, s*0.95, s*1.08)
                if v > 0.72 { c = (0.9,0.93,1.0) }
            case .bark:
                let s = 0.22+v*0.18; c = (s*1.25, s*0.95, s*0.72)
            case .ice:
                c = (0.55+v*0.25, 0.82+v*0.12, 0.95)
            }
            func b(_ f:Float)->UInt8 { UInt8(max(0,min(255,f*255))) }
            return (b(c.0), b(c.1), b(c.2))
        }
    }
}
