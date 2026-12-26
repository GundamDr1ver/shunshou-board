import AppKit
import QuartzCore

final class CrosshairOverlay: NSView {
    weak var canvas: CanvasView?
    let horizontal=CALayer(), vertical=CALayer()
    let grid=CAShapeLayer(), selection=CAShapeLayer(), objectOutline=CAShapeLayer(), objectHandle=CAShapeLayer(), flipHandles=CAShapeLayer(), rotateHandle=CAShapeLayer(), resizeOutline=CAShapeLayer()
    private var gridClip=CGRect.null
    private var gridZoom: CGFloat=0
    private var gridSize=CGSize.zero
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame:frame)
        wantsLayer=true; layer?.isGeometryFlipped=true
        layer?.masksToBounds=true
        for shape in [grid,selection,objectOutline,objectHandle,flipHandles,rotateHandle,resizeOutline] {
            shape.fillColor=nil; shape.strokeColor=NSColor.controlAccentColor.cgColor
            shape.lineWidth=1; layer?.addSublayer(shape)
        }
        grid.strokeColor=NSColor.black.withAlphaComponent(0.16).cgColor
        selection.lineDashPattern=[4,3]; objectOutline.lineDashPattern=[4,3]; resizeOutline.lineDashPattern=[6,4]
        objectHandle.fillColor=NSColor.controlAccentColor.cgColor
        flipHandles.fillColor=NSColor.controlAccentColor.cgColor
        flipHandles.strokeColor=NSColor.white.cgColor
        flipHandles.lineWidth=1.2
        rotateHandle.lineWidth=1.6
        rotateHandle.lineCap = .round
        rotateHandle.lineJoin = .round
        for line in [horizontal,vertical] {
            line.backgroundColor=NSColor.systemPink.withAlphaComponent(0.8).cgColor
            layer?.addSublayer(line)
        }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); update(); updateGuides() }

    private static func clipSegment(_ a: CGPoint, _ b: CGPoint, to rect: CGRect) -> (CGPoint, CGPoint)? {
        guard !rect.isNull, !rect.isEmpty else { return nil }
        let dx=b.x-a.x, dy=b.y-a.y
        var t0: CGFloat=0, t1: CGFloat=1
        let checks: [(CGFloat,CGFloat)]=[
            (-dx,a.x-rect.minX),
            ( dx,rect.maxX-a.x),
            (-dy,a.y-rect.minY),
            ( dy,rect.maxY-a.y)
        ]
        for (p,q) in checks {
            if abs(p) < 1e-9 {
                if q < 0 { return nil }
            } else {
                let r=q/p
                if p < 0 {
                    if r > t1 { return nil }
                    if r > t0 { t0=r }
                } else {
                    if r < t0 { return nil }
                    if r < t1 { t1=r }
                }
            }
        }
        guard t0 <= t1 else { return nil }
        return (CGPoint(x:a.x+t0*dx,y:a.y+t0*dy),CGPoint(x:a.x+t1*dx,y:a.y+t1*dy))
    }

    func update() {
        guard let canvas, let clip=canvas.enclosingScrollView?.contentView else { return }
        let point=canvas.trackingCrosshair ? canvas.pointer:canvas.frozenPoint
        let area=convert(clip.bounds,from:clip).intersection(convert(canvas.model.state.rect,from:canvas)).intersection(bounds)
        let position=convert(point,from:canvas)
        let hidden = !canvas.crosshair || area.isNull || !area.contains(position)
        // The overlay is viewport-sized; moving its two lines never invalidates image pixels.
        CATransaction.begin(); CATransaction.setDisableActions(true)
        horizontal.isHidden=hidden; vertical.isHidden=hidden
        if !hidden {
            horizontal.frame=CGRect(x:area.minX,y:position.y,width:area.width,height:1)
            vertical.frame=CGRect(x:position.x,y:area.minY,width:1,height:area.height)
        }
        CATransaction.commit()
    }

    func updateGuides() {
        guard let canvas, let clip=canvas.enclosingScrollView?.contentView else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        let visible=convert(clip.bounds,from:clip).intersection(bounds)
        let scale=window?.backingScaleFactor ?? 2
        for shape in [grid,selection,objectOutline,objectHandle,flipHandles,rotateHandle,resizeOutline] { shape.contentsScale=scale }
        for shape in [selection,objectOutline,objectHandle,flipHandles,rotateHandle,resizeOutline] { shape.frame=bounds }
        if gridClip != clip.bounds || gridZoom != canvas.zoom || gridSize != canvas.model.state.size || grid.frame != bounds {
            gridClip=clip.bounds; gridZoom=canvas.zoom; gridSize=canvas.model.state.size
            grid.frame=bounds
            let area=visible.intersection(convert(canvas.model.state.rect,from:canvas))
            let path=CGMutablePath()
            if canvas.pixelEditing && !area.isNull {
                let source=canvas.convert(area,from:self)
                func aligned(_ value: CGFloat) -> CGFloat { (value*scale).rounded()/scale+0.5/scale }
                for x in Int(floor(source.minX))...Int(ceil(source.maxX)) {
                    let at=aligned(convert(CGPoint(x:CGFloat(x),y:source.minY),from:canvas).x)
                    path.move(to:CGPoint(x:at,y:area.minY)); path.addLine(to:CGPoint(x:at,y:area.maxY))
                }
                for y in Int(floor(source.minY))...Int(ceil(source.maxY)) {
                    let at=aligned(convert(CGPoint(x:source.minX,y:CGFloat(y)),from:canvas).y)
                    path.move(to:CGPoint(x:area.minX,y:at)); path.addLine(to:CGPoint(x:area.maxX,y:at))
                }
            }
            grid.lineWidth=1/scale; grid.path=path
        }
        selection.path=canvas.model.selection.map { CGPath(rect:convert($0,from:canvas),transform:nil) }
        let object=canvas.showObjectOutline ? canvas.model.pending:nil
        if let object {
            let centerOv=convert(object.center,from:canvas)
            let wOv=object.frame.width*canvas.zoom, hOv=object.frame.height*canvas.zoom
            var transform=CGAffineTransform(translationX:centerOv.x,y:centerOv.y).rotated(by:object.rotation)
            let canvasArea=visible.intersection(convert(canvas.model.state.rect,from:canvas))
            if canvas.isManipulatingObject, !canvasArea.isNull, !canvasArea.isEmpty {
                let hw=wOv/2, hh=hOv/2
                let span=hypot(bounds.width,bounds.height)+max(wOv,hOv)+64
                let lines: [(full0: CGPoint, full1: CGPoint, box0: CGPoint, box1: CGPoint)]=[
                    (CGPoint(x:-span,y:-hh),CGPoint(x:span,y:-hh),CGPoint(x:-hw,y:-hh),CGPoint(x:hw,y:-hh)),
                    (CGPoint(x:-span,y:hh),CGPoint(x:span,y:hh),CGPoint(x:-hw,y:hh),CGPoint(x:hw,y:hh)),
                    (CGPoint(x:-hw,y:-span),CGPoint(x:-hw,y:span),CGPoint(x:-hw,y:-hh),CGPoint(x:-hw,y:hh)),
                    (CGPoint(x:hw,y:-span),CGPoint(x:hw,y:span),CGPoint(x:hw,y:-hh),CGPoint(x:hw,y:hh))
                ]
                let extended=CGMutablePath()
                for line in lines {
                    let f0=line.full0.applying(transform), f1=line.full1.applying(transform)
                    if let clipped=Self.clipSegment(f0,f1,to:canvasArea) {
                        extended.move(to:clipped.0); extended.addLine(to:clipped.1)
                    } else {
                        let b0=line.box0.applying(transform), b1=line.box1.applying(transform)
                        extended.move(to:b0); extended.addLine(to:b1)
                    }
                }
                objectOutline.path=extended
            } else {
                objectOutline.path=CGPath(rect:CGRect(x:-wOv/2,y:-hOv/2,width:wOv,height:hOv),transform:&transform)
            }
            objectHandle.path=CGPath(rect:CGRect(x:wOv/2-3.5,y:hOv/2-3.5,width:7,height:7),transform:&transform)

            let triangles=CGMutablePath()
            // Top mirror-flip triangle button pointing upward
            triangles.move(to:CGPoint(x:0,y:-hOv/2-15),transform:transform)
            triangles.addLine(to:CGPoint(x:-6.5,y:-hOv/2-6),transform:transform)
            triangles.addLine(to:CGPoint(x:6.5,y:-hOv/2-6),transform:transform)
            triangles.closeSubpath()
            // Bottom mirror-flip triangle button pointing downward
            triangles.move(to:CGPoint(x:0,y:hOv/2+15),transform:transform)
            triangles.addLine(to:CGPoint(x:-6.5,y:hOv/2+6),transform:transform)
            triangles.addLine(to:CGPoint(x:6.5,y:hOv/2+6),transform:transform)
            triangles.closeSubpath()
            // Left mirror-flip triangle button pointing left
            triangles.move(to:CGPoint(x:-wOv/2-15,y:0),transform:transform)
            triangles.addLine(to:CGPoint(x:-wOv/2-6,y:-6.5),transform:transform)
            triangles.addLine(to:CGPoint(x:-wOv/2-6,y:6.5),transform:transform)
            triangles.closeSubpath()
            // Right mirror-flip triangle button pointing right
            triangles.move(to:CGPoint(x:wOv/2+15,y:0),transform:transform)
            triangles.addLine(to:CGPoint(x:wOv/2+6,y:-6.5),transform:transform)
            triangles.addLine(to:CGPoint(x:wOv/2+6,y:6.5),transform:transform)
            triangles.closeSubpath()
            flipHandles.path=triangles

            // Curved double-arrow rotation arc slightly outside the bottom-right corner handle
            let arc=CGMutablePath()
            let corner=CGPoint(x:wOv/2,y:hOv/2)
            let r: CGFloat=14
            let a0: CGFloat = -0.15, a1: CGFloat = .pi/2 + 0.15
            arc.addArc(center:corner,radius:r,startAngle:a0,endAngle:a1,clockwise:false,transform:transform)
            let p0=CGPoint(x:corner.x+r*cos(a0),y:corner.y+r*sin(a0))
            let back0=atan2(cos(a0),-sin(a0))
            let wing: CGFloat=4.5
            arc.move(to:CGPoint(x:p0.x+wing*cos(back0-0.55),y:p0.y+wing*sin(back0-0.55)),transform:transform)
            arc.addLine(to:p0,transform:transform)
            arc.addLine(to:CGPoint(x:p0.x+wing*cos(back0+0.55),y:p0.y+wing*sin(back0+0.55)),transform:transform)
            let p1=CGPoint(x:corner.x+r*cos(a1),y:corner.y+r*sin(a1))
            let back1=atan2(-cos(a1),sin(a1))
            arc.move(to:CGPoint(x:p1.x+wing*cos(back1-0.55),y:p1.y+wing*sin(back1-0.55)),transform:transform)
            arc.addLine(to:p1,transform:transform)
            arc.addLine(to:CGPoint(x:p1.x+wing*cos(back1+0.55),y:p1.y+wing*sin(back1+0.55)),transform:transform)
            rotateHandle.path=arc
        } else {
            objectOutline.path=nil
            objectHandle.path=nil
            flipHandles.path=nil
            rotateHandle.path=nil
        }
        resizeOutline.path=canvas.resizePreview.map { CGPath(rect:convert(CGRect(origin:.zero,size:$0),from:canvas),transform:nil) }
    }
}
