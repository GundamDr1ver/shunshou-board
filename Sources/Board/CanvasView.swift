import AppKit

final class CanvasTextView: NSTextView {
    weak var canvasView: CanvasView?

    static func make() -> CanvasTextView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(containerSize: CGSize(width: 200, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        container.heightTracksTextView = false
        layout.addTextContainer(container)
        let view = CanvasTextView(frame: .zero, textContainer: container)
        view.drawsBackground = false
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.usesFontPanel = false
        view.usesRuler = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.textContainerInset = .zero
        view.isHidden = true
        return view
    }

    override func copy(_ sender: Any?) {
        if selectedRange().length == 0 {
            canvasView?.controller?.copy(sender)
        } else {
            super.copy(sender)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if canvasView?.controller?.handleShortcut(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

class CanvasView: NSView, NSTextViewDelegate {
    static let crosshairLineSnapPoints: CGFloat = 8
    static let crosshairCenterSnapPoints: CGFloat = 14

    let model: BoardModel
    weak var controller: BoardWindow?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    let textEditor = CanvasTextView.make()
    private(set) var isEditingText = false
    var pointer = CGPoint.zero
    var crosshair = false
    var trackingCrosshair = true
    var frozenPoint = CGPoint.zero
    private var track: NSTrackingArea?
    private enum Drag { case none, draw, move, resizeObject, rotateObject, select, expand, pixel }
    private var drag = Drag.none
    private var start = CGPoint.zero
    private var rawStart = CGPoint.zero
    private var previous = CGPoint.zero
    private var rawPointer = CGPoint.zero
    private var leftCrosshairCenter = true
    private(set) var snapping = false
    private var originalFrame = CGRect.zero
    private var originalObject: EditableObject?
    private var rotationCenter = CGPoint.zero
    private var initialRotation: CGFloat = 0
    private var dragStartAngle: CGFloat = 0
    private var initialCanvas = CGSize.zero
    private var dirtyError: String?
    private var panStart=CGPoint.zero
    private var panOrigin=CGPoint.zero
    private(set) var resizePreview: CGSize?
    var pixelEditing: Bool { zoom >= 8 }
    var crosshairSnapActive: Bool { crosshair && !trackingCrosshair }
    var isManipulatingObject: Bool { drag == .move || drag == .resizeObject || drag == .rotateObject }
    var showObjectOutline: Bool { drag != .draw || model.pending?.tool == .text }

    init(model: BoardModel) {
        self.model=model; super.init(frame:CGRect(origin:.zero,size:CGSize(width:model.state.size.width+36,height:model.state.size.height+36)))
        textEditor.canvasView=self; textEditor.delegate=self; addSubview(textEditor)
        registerForDraggedTypes([.fileURL,.tiff,.png])
        setAccessibilityElement(true); setAccessibilityLabel("画布"); setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let track { removeTrackingArea(track) }
        track=NSTrackingArea(rect:.zero,options:[.mouseMoved,.activeInKeyWindow,.inVisibleRect,.mouseEnteredAndExited],owner:self)
        addTrackingArea(track!)
    }
    func syncSize() {
        let size=CGSize(width:model.state.size.width+36,height:model.state.size.height+36)
        if frame.size != size { setFrameSize(size) }
    }
    var zoom: CGFloat { enclosingScrollView?.magnification ?? 1 }

    override func draw(_ dirtyRect: NSRect) {
        guard let c=NSGraphicsContext.current?.cgContext else { return }
        NSColor.windowBackgroundColor.setFill(); dirtyRect.fill()
        let rect=dirtyRect.intersection(model.state.rect)
        guard !rect.isNull else { drawEdge(on:c); return }
        c.saveGState(); c.clip(to:model.state.rect)
        c.interpolationQuality=zoom >= 1 ? .none:.high
        c.setFillColor(NSColor.white.cgColor); c.fill(rect)
        let checker: CGFloat=12
        c.setFillColor(NSColor(white:0.91,alpha:1).cgColor)
        for y in Int(floor(rect.minY/checker))...Int(ceil(rect.maxY/checker)) {
            for x in Int(floor(rect.minX/checker))...Int(ceil(rect.maxX/checker)) where (x+y)%2 == 0 { c.fill(CGRect(x:CGFloat(x)*checker,y:CGFloat(y)*checker,width:checker,height:checker)) }
        }
        do {
            try model.state.draw(on:c,region:rect,pending:isEditingText ? nil : model.pending)
            if !isEditingText, drag != .draw, let pending=model.pending, pending.tool == .text, pending.text.isEmpty {
                let gc=NSGraphicsContext(cgContext:c,flipped:true)
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current=gc
                let hintFont=NSFont(name:pending.fontName,size:min(pending.fontSize,16)) ?? .systemFont(ofSize:min(pending.fontSize,16))
                ("双击输入文字" as NSString).draw(in:pending.frame.insetBy(dx:4,dy:4),withAttributes:[.font:hintFont,.foregroundColor:NSColor.secondaryLabelColor.withAlphaComponent(0.65)])
                NSGraphicsContext.restoreGraphicsState()
            }
            dirtyError=nil
        } catch {
            let message=error.localizedDescription
            if dirtyError != message { dirtyError=message; DispatchQueue.main.async { [weak self] in self?.controller?.show(error) } }
        }
        c.restoreGState(); drawEdge(on:c)
    }
    func beginTextEditing() {
        guard var object=model.pending, object.tool == .text else { return }
        object.fitText(maxWidth:model.state.size.width-object.frame.minX)
        model.pending=object
        isEditingText=true
        textEditor.string=object.text
        syncTextEditorStyle()
        textEditor.isHidden=false
        window?.makeFirstResponder(textEditor)
        textEditor.setSelectedRange(NSRange(location:(object.text as NSString).length,length:0))
        setNeedsDisplay(object.bounds)
        controller?.crosshairOverlay.updateGuides()
    }
    func syncTextEditorStyle() {
        guard isEditingText, let object=model.pending, object.tool == .text else { return }
        let font=NSFont(name:object.fontName,size:object.fontSize) ?? .systemFont(ofSize:object.fontSize)
        textEditor.font=font
        textEditor.textColor=object.color.ns
        textEditor.typingAttributes=[.font:font,.foregroundColor:object.color.ns]
        textEditor.insertionPointColor=object.color.a > 0.2 ? object.color.ns : .controlAccentColor
        textEditor.frame=object.frame
        textEditor.textContainer?.containerSize=CGSize(width:max(1,object.frame.width),height:.greatestFiniteMagnitude)
    }
    func syncPendingTextFromEditor() {
        guard isEditingText, var object=model.pending, object.tool == .text else { return }
        object.text=textEditor.string
        object.fitText(maxWidth:model.state.size.width-object.frame.minX)
        model.pending=object
    }
    func endTextEditing() {
        guard isEditingText else { return }
        let oldBounds=model.pending?.bounds
        syncPendingTextFromEditor()
        isEditingText=false
        textEditor.isHidden=true
        if let bounds=oldBounds ?? model.pending?.bounds { setNeedsDisplay(bounds.union(model.pending?.bounds ?? bounds)) }
        else { needsDisplay=true }
        controller?.crosshairOverlay.updateGuides()
    }
    func dismissTextEditor() {
        guard isEditingText else { return }
        isEditingText=false
        textEditor.isHidden=true
        if window?.firstResponder === textEditor { window?.makeFirstResponder(self) }
        needsDisplay=true
        controller?.crosshairOverlay.updateGuides()
    }
    func confirmTextEditingAndBake() {
        endTextEditing()
        do { try model.bake() } catch { controller?.show(error) }
        window?.makeFirstResponder(self)
    }
    func textDidChange(_ notification: Notification) {
        guard isEditingText, var object=model.pending, object.tool == .text else { return }
        let old=object.bounds
        object.text=textEditor.string
        object.fitText(maxWidth:max(240,model.state.size.width-object.frame.minX))
        model.pending=object
        textEditor.frame=object.frame
        textEditor.textContainer?.containerSize=CGSize(width:max(1,object.frame.width),height:.greatestFiniteMagnitude)
        let prevSize=model.state.size
        _ = try? model.expandCanvasToFitPending(recordUndo:false)
        if model.state.size != prevSize { syncSize(); needsDisplay=true; controller?.rulersChanged() }
        else { model.notify(old.union(object.bounds)) }
    }
    func textDidEndEditing(_ notification: Notification) {
        if isEditingText { endTextEditing() }
    }
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
            if NSApp.currentEvent?.modifierFlags.intersection([.shift,.option]).isEmpty == false {
                textView.insertNewlineIgnoringFieldEditor(nil)
                return true
            }
            confirmTextEditingAndBake()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            isEditingText=false
            textEditor.isHidden=true
            model.cancel()
            window?.makeFirstResponder(self)
            return true
        }
        return false
    }
    private func drawEdge(on c: CGContext) {
        c.setStrokeColor(NSColor.separatorColor.cgColor); c.setLineWidth(1/zoom); c.stroke(model.state.rect)
        c.setFillColor(NSColor.controlAccentColor.cgColor)
        let s=model.state.size, n=6/zoom
        for p in [CGPoint(x:s.width,y:s.height/2),CGPoint(x:s.width/2,y:s.height),CGPoint(x:s.width,y:s.height)] {
            c.fill(CGRect(x:p.x-n/2,y:p.y-n/2,width:n,height:n))
        }
    }
    private func gridAligned(_ point: CGPoint) -> CGPoint {
        guard snapping else { return point }
        let step=CGFloat(controller?.snapStep ?? 10)
        return CGPoint(x:(point.x/step).rounded()*step,y:(point.y/step).rounded()*step)
    }
    private func crosshairAligned(_ point: CGPoint, preferCenter: Bool = true, excludeX: CGFloat? = nil, excludeY: CGFloat? = nil) -> CGPoint {
        guard crosshairSnapActive else { return gridAligned(point) }
        let z=max(zoom,0.01)
        let centerRadius=Self.crosshairCenterSnapPoints/z
        let lineRadius=Self.crosshairLineSnapPoints/z
        let fx=frozenPoint.x, fy=frozenPoint.y
        if preferCenter, hypot(point.x-fx,point.y-fy) <= centerRadius {
            return frozenPoint
        }
        let step=CGFloat(controller?.snapStep ?? 10)
        let canSnapX = excludeX.map { abs($0-fx) > 0.001 } ?? true
        let canSnapY = excludeY.map { abs($0-fy) > 0.001 } ?? true
        let x: CGFloat
        if canSnapX && abs(point.x-fx) <= lineRadius {
            x=fx
        } else if snapping {
            x=(point.x/step).rounded()*step
        } else {
            x=point.x
        }
        let y: CGFloat
        if canSnapY && abs(point.y-fy) <= lineRadius {
            y=fy
        } else if snapping {
            y=(point.y/step).rounded()*step
        } else {
            y=point.y
        }
        return CGPoint(x:x,y:y)
    }
    private func departingCenterAligned(_ point: CGPoint) -> CGPoint {
        guard crosshairSnapActive else { return gridAligned(point) }
        let z=max(zoom,0.01)
        let lineRadius=Self.crosshairLineSnapPoints/z
        let fx=frozenPoint.x, fy=frozenPoint.y
        let dx=abs(point.x-fx), dy=abs(point.y-fy)
        if dx > lineRadius || dy > lineRadius {
            return crosshairAligned(point,preferCenter:false)
        }
        let step=CGFloat(controller?.snapStep ?? 10)
        if dy <= max(2/z,dx*0.65) && dx >= dy {
            let x = snapping ? (point.x/step).rounded()*step : point.x
            return CGPoint(x:x,y:fy)
        }
        if dx <= max(2/z,dy*0.65) && dy > dx {
            let y = snapping ? (point.y/step).rounded()*step : point.y
            return CGPoint(x:fx,y:y)
        }
        return gridAligned(point)
    }
    private func position(_ event: NSEvent) -> CGPoint {
        rawPointer=convert(event.locationInWindow,from:nil)
        snapping=event.modifierFlags.contains(.shift)
        return crosshairAligned(rawPointer,preferCenter:true)
    }
    func snapSpacingChanged() {
        pointer=crosshairAligned(rawPointer,preferCenter:true); controller?.crosshairOverlay.update()
    }
    override func flagsChanged(with event: NSEvent) {
        snapping=event.modifierFlags.contains(.shift)
        snapSpacingChanged(); controller?.updateStatus()
    }
    override func mouseMoved(with event: NSEvent) {
        pointer=position(event); controller?.crosshairOverlay.update()
        controller?.updateStatus()
    }
    private enum ObjectControlHit { case topFlip, bottomFlip, leftFlip, rightFlip, resize, rotate, body }

    private func hitTestPendingObject(_ object: EditableObject, at hit: CGPoint) -> ObjectControlHit? {
        let local = object.canvasToLocal(hit)
        let hw = object.frame.width / 2, hh = object.frame.height / 2
        let lxPt = local.x * zoom, lyPt = local.y * zoom
        let hwPt = hw * zoom, hhPt = hh * zoom
        // Top, bottom, left & right mirror-flip triangle buttons
        if abs(lxPt) <= 10 && lyPt >= -hhPt - 19 && lyPt <= -hhPt - 3 { return .topFlip }
        if abs(lxPt) <= 10 && lyPt >= hhPt + 3 && lyPt <= hhPt + 19 { return .bottomFlip }
        if abs(lyPt) <= 10 && lxPt >= -hwPt - 19 && lxPt <= -hwPt - 3 { return .leftFlip }
        if abs(lyPt) <= 10 && lxPt >= hwPt + 3 && lxPt <= hwPt + 19 { return .rightFlip }
        // Bottom-right square resize handle
        if abs(lxPt - hwPt) <= 7.5 && abs(lyPt - hhPt) <= 7.5 { return .resize }
        // Bottom-right outer curved arrow rotation arc
        let cdx = lxPt - hwPt, cdy = lyPt - hhPt
        let cr = hypot(cdx, cdy)
        if cr >= 8 && cr <= 24 && cdx >= -6 && cdy >= -6 { return .rotate }
        // Object body (with generous stroke margin)
        let margin = max(object.lineWidth, 2) * 3
        if abs(local.x) <= hw + margin && abs(local.y) <= hh + margin { return .body }
        return nil
    }

    private func applyMirrorFlip(_ edge: MirrorEdge) {
        guard var object = model.pending else { return }
        let old = object.bounds
        object.flipMirror(edge)
        model.pending = object
        model.notify(old.union(object.bounds))
    }

    override func mouseDown(with event: NSEvent) {
        guard controller?.busy != true else { return }
        let wasEditingText=isEditingText
        if wasEditingText { endTextEditing() }
        window?.makeFirstResponder(self)
        start=position(event); rawStart=rawPointer; previous=start; pointer=start
        leftCrosshairCenter = !crosshairSnapActive || start != frozenPoint
        controller?.crosshairOverlay.update()
        let hit=rawPointer
        let s=model.state.size
        let editingPixels=pixelEditing && (controller?.tool == .brush || controller?.tool == .eraser)

        // Check active pending object handles first so edge-adjacent handles remain clickable.
        if let object=model.pending, !editingPixels {
            if let controlHit=hitTestPendingObject(object,at:hit), controlHit != .body {
                switch controlHit {
                case .topFlip:
                    drag = .none; applyMirrorFlip(.top); return
                case .bottomFlip:
                    drag = .none; applyMirrorFlip(.bottom); return
                case .leftFlip:
                    drag = .none; applyMirrorFlip(.left); return
                case .rightFlip:
                    drag = .none; applyMirrorFlip(.right); return
                case .resize:
                    drag = .resizeObject; start=hit; originalFrame=object.frame; originalObject=object
                    controller?.crosshairOverlay.updateGuides(); return
                case .rotate:
                    drag = .rotateObject; start=hit; originalObject=object; rotationCenter=object.center
                    initialRotation=object.rotation; dragStartAngle=atan2(hit.y-rotationCenter.y,hit.x-rotationCenter.x)
                    controller?.crosshairOverlay.updateGuides(); return
                case .body: break
                }
            }
        }

        let onRightEdge = abs(hit.x - s.width) <= 6/zoom && hit.y >= -4/zoom && hit.y <= s.height + 8/zoom
        let onBottomEdge = abs(hit.y - s.height) <= 6/zoom && hit.x >= -4/zoom && hit.x <= s.width + 8/zoom
        if onRightEdge || onBottomEdge {
            drag = .expand; start=hit; initialCanvas=s; resizePreview=s
            originalFrame=CGRect(x:0,y:0,width:onRightEdge ? 1:0,height:onBottomEdge ? 1:0)
            controller?.crosshairOverlay.updateGuides()
            return
        }

        let insideCanvas = model.state.rect.contains(hit) || (model.pending == nil && crosshairSnapActive && model.state.rect.contains(start))
        guard insideCanvas, let controller else { return }
        if let object=model.pending, !editingPixels {
            if !wasEditingText, hitTestPendingObject(object,at:hit) == .body {
                if object.tool == .text, event.clickCount >= 2 {
                    drag = .none; beginTextEditing(); return
                }
                drag = .move; start=hit; originalFrame=object.frame; originalObject=object
                controller.crosshairOverlay.updateGuides(); return
            }
            do { try model.bake(); model.selection=nil } catch { controller.show(error) }
            drag = .none
            return
        }
        do {
            try model.bake(); model.selection=nil
            if controller.tool != .select { controller.rememberCurrentColor() }
            if editingPixels {
                drag = .pixel
                try model.pixel(at:start,color:controller.color,continuing:false,erase:controller.tool == .eraser)
                controller.crosshairOverlay.updateGuides(); return
            }
            switch controller.tool {
            case .select: drag = .select; model.selection=CGRect(origin:start,size:.zero); controller.crosshairOverlay.updateGuides()
            case .text:
                _=try model.editable()
                let size=EditableObject.defaultTextSize(fontName:controller.fontName,fontSize:controller.fontSize)
                drag = .draw
                model.startObject(EditableObject(tool:.text,points:[start],frame:CGRect(origin:start,size:size),color:controller.color,lineWidth:controller.lineWidth,text:"",fontName:controller.fontName,fontSize:controller.fontSize,layerID:model.state.activeID))
            default:
                _=try model.editable()
                drag = .draw
                model.startObject(EditableObject(tool:controller.tool,points:[start],frame:CGRect(origin:start,size:CGSize(width:1,height:1)),color:controller.color,lineWidth:controller.lineWidth,filled:controller.filled,layerID:model.state.activeID))
            }
        } catch { drag = .none; controller.show(error) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard controller?.busy != true else { return }
        rawPointer=convert(event.locationInWindow,from:nil)
        snapping=event.modifierFlags.contains(.shift)
        if crosshairSnapActive, !leftCrosshairCenter,
           hypot(rawPointer.x-frozenPoint.x,rawPointer.y-frozenPoint.y) > Self.crosshairCenterSnapPoints/max(zoom,0.01) {
            leftCrosshairCenter=true
        }
        let movedFromClick = hypot(rawPointer.x-rawStart.x,rawPointer.y-rawStart.y) >= 0.5/max(zoom,0.1)
        var p=movedFromClick ? crosshairAligned(rawPointer,preferCenter:true) : start
        do {
            switch drag {
            case .draw:
                guard var object=model.pending else { return }
                let old=object.bounds
                if object.tool == .brush || object.tool == .eraser {
                    p = !movedFromClick ? start : (leftCrosshairCenter ? crosshairAligned(rawPointer,preferCenter:true) : departingCenterAligned(rawPointer))
                    let d=hypot(p.x-previous.x,p.y-previous.y)
                    guard d >= 0.35/max(zoom,0.1) else { pointer=p; return }
                    object.points.append(p); object.frame=Geometry.bounds(object.points)
                    // Only the newest segment is invalidated while a stroke grows.
                    let segment=Geometry.bounds([previous,p]).insetBy(dx:-object.lineWidth*2,dy:-object.lineWidth*2)
                    model.pending=object; model.notify(segment)
                } else if object.tool == .line || object.tool == .arrow {
                    p = !movedFromClick ? start : (leftCrosshairCenter ? crosshairAligned(rawPointer,preferCenter:true) : departingCenterAligned(rawPointer))
                    object.points=[start,p]; object.frame=Geometry.bounds([start,p]); model.pending=object; model.notify(old.union(object.bounds))
                } else if object.tool == .text {
                    let canSnapCenter = abs(start.x-frozenPoint.x) > 0.001 && abs(start.y-frozenPoint.y) > 0.001
                    p = !movedFromClick ? start : crosshairAligned(rawPointer,preferCenter:canSnapCenter,excludeX:start.x,excludeY:start.y)
                    guard hypot(p.x-start.x,p.y-start.y) >= 4 else { pointer=p; return }
                    let minHeight=EditableObject.defaultTextSize(fontName:object.fontName,fontSize:object.fontSize).height
                    object.customWidth=true
                    object.points=[start,p]
                    object.frame=CGRect(x:min(start.x,p.x),y:min(start.y,p.y),width:max(40,abs(p.x-start.x)),height:max(minHeight,abs(p.y-start.y)))
                    model.pending=object; model.notify(old.union(object.bounds))
                } else {
                    let canSnapCenter = abs(start.x-frozenPoint.x) > 0.001 && abs(start.y-frozenPoint.y) > 0.001
                    p = !movedFromClick ? start : crosshairAligned(rawPointer,preferCenter:canSnapCenter,excludeX:start.x,excludeY:start.y)
                    object.points=[start,p]; object.frame=Geometry.bounds([start,p]); model.pending=object; model.notify(old.union(object.bounds))
                }
            case .move:
                guard var object=model.pending else { return }
                let old=object.bounds
                let origin=gridAligned(CGPoint(x:originalFrame.minX+rawPointer.x-start.x,y:originalFrame.minY+rawPointer.y-start.y))
                object.move(by:CGPoint(x:origin.x-object.frame.minX,y:origin.y-object.frame.minY))
                model.pending=object
                let box=object.occupiedBounds, prevSize=model.state.size
                if ceil(box.maxX) > prevSize.width || ceil(box.maxY) > prevSize.height {
                    model.state.size=CGSize(width:max(prevSize.width,ceil(box.maxX)),height:max(prevSize.height,ceil(box.maxY)))
                    model.dirty=true; syncSize(); needsDisplay=true; controller?.rulersChanged()
                } else {
                    model.notify(old.union(object.bounds))
                }
            case .resizeObject:
                guard var object=model.pending else { return }
                let old=object.bounds
                if object.rotation == 0 {
                    let end=gridAligned(CGPoint(x:originalFrame.maxX+rawPointer.x-start.x,y:originalFrame.maxY+rawPointer.y-start.y))
                    object.resize(to:CGRect(x:originalFrame.minX,y:originalFrame.minY,width:max(1,end.x-originalFrame.minX),height:max(1,end.y-originalFrame.minY)))
                } else {
                    let orig=originalObject ?? object
                    let anchor=orig.localToCanvas(CGPoint(x:-orig.frame.width/2,y:-orig.frame.height/2))
                    let oldCorner=orig.localToCanvas(CGPoint(x:orig.frame.width/2,y:orig.frame.height/2))
                    let end=gridAligned(CGPoint(x:oldCorner.x+rawPointer.x-start.x,y:oldCorner.y+rawPointer.y-start.y))
                    let vx=end.x-anchor.x, vy=end.y-anchor.y, cs=cos(orig.rotation), sn=sin(orig.rotation)
                    let newW=max(1,vx*cs+vy*sn), newH=max(1,-vx*sn+vy*cs)
                    let cx=anchor.x+(newW/2)*cs-(newH/2)*sn, cy=anchor.y+(newW/2)*sn+(newH/2)*cs
                    object.resize(to:CGRect(x:cx-newW/2,y:cy-newH/2,width:newW,height:newH))
                }
                model.pending=object
                let box=object.occupiedBounds, prevSize=model.state.size
                if ceil(box.maxX) > prevSize.width || ceil(box.maxY) > prevSize.height {
                    model.state.size=CGSize(width:max(prevSize.width,ceil(box.maxX)),height:max(prevSize.height,ceil(box.maxY)))
                    model.dirty=true; syncSize(); needsDisplay=true; controller?.rulersChanged()
                } else {
                    model.notify(old.union(object.bounds))
                }
            case .rotateObject:
                guard var object=model.pending else { return }
                let old=object.bounds
                let currentAngle=atan2(rawPointer.y-rotationCenter.y,rawPointer.x-rotationCenter.x)
                var angle=initialRotation+(currentAngle-dragStartAngle)
                if snapping {
                    let step=CGFloat.pi/12
                    angle=(angle/step).rounded()*step
                }
                object.rotation=angle
                model.pending=object
                let box=object.occupiedBounds, prevSize=model.state.size
                if ceil(box.maxX) > prevSize.width || ceil(box.maxY) > prevSize.height {
                    model.state.size=CGSize(width:max(prevSize.width,ceil(box.maxX)),height:max(prevSize.height,ceil(box.maxY)))
                    model.dirty=true; syncSize(); needsDisplay=true; controller?.rulersChanged()
                } else {
                    model.notify(old.union(object.bounds))
                }
            case .select:
                let canSnapCenter = abs(start.x-frozenPoint.x) > 0.001 && abs(start.y-frozenPoint.y) > 0.001
                p = !movedFromClick ? start : crosshairAligned(rawPointer,preferCenter:canSnapCenter,excludeX:start.x,excludeY:start.y)
                model.selection=Geometry.bounds([start,p]).intersection(model.state.rect).integral; controller?.crosshairOverlay.updateGuides()
            case .expand:
                let target=gridAligned(CGPoint(x:initialCanvas.width+rawPointer.x-start.x,y:initialCanvas.height+rawPointer.y-start.y))
                let minSize=model.minimumCanvasSizeForPending()
                let w=originalFrame.width > 0 ? max(minSize.width,target.x):initialCanvas.width
                let h=originalFrame.height > 0 ? max(minSize.height,target.y):initialCanvas.height
                resizePreview=CGSize(width:ceil(w),height:ceil(h)); controller?.crosshairOverlay.updateGuides()
                controller?.status.stringValue="画布 \(Int(ceil(w))) × \(Int(ceil(h))) · 松开确认，缩小会裁切所有层"
            case .pixel:
                p = !movedFromClick ? start : (leftCrosshairCenter ? crosshairAligned(rawPointer,preferCenter:true) : departingCenterAligned(rawPointer))
                // Interpolate mouse samples so a fast drag cannot leave gaps in a pixel stroke.
                let count=max(1,Int(max(abs(p.x-previous.x),abs(p.y-previous.y))))
                for i in 1...count { let t=CGFloat(i)/CGFloat(count); try model.pixel(at:CGPoint(x:previous.x+(p.x-previous.x)*t,y:previous.y+(p.y-previous.y)*t),color:controller?.color ?? .black,continuing:true,erase:controller?.tool == .eraser) }
            case .none: break
            }
        } catch { controller?.show(error); drag = .none }
        pointer=p; previous=p; controller?.crosshairOverlay.update()
        if drag != .expand { controller?.updateStatus(); autoscroll(with:event) }
    }
    override func mouseUp(with event: NSEvent) {
        // The release can carry a final position or modifier change without a drag event.
        if drag != .none {
            mouseDragged(with:event)
        }
        let finishedDrawing = drag == .draw
        let finishedPixels = drag == .pixel
        if drag == .draw, controller?.geometryMode == true, model.pending?.tool == .brush, let pending=model.pending {
            model.pending=Geometry.recognize(pending); model.notify(pending.bounds.union(model.pending!.bounds))
        }
        if drag == .rotateObject, let pending = model.pending, (pending.occupiedBounds.minX < 0 || pending.occupiedBounds.minY < 0) {
            if let shift = try? model.expandCanvasToFitPending(recordUndo: false), shift != .zero {
                syncSize(); needsDisplay = true; controller?.rulersChanged()
            }
        }
        if drag == .expand {
            if let resizePreview { do { try model.resize(resizePreview) } catch { controller?.show(error) } }
            resizePreview=nil; syncSize(); needsDisplay=true
        }
        drag = .none
        originalObject = nil
        if finishedDrawing, let pending=model.pending { model.notify(pending.bounds) }
        if finishedPixels { controller?.refreshLayerPanel() }
        controller?.crosshairOverlay.updateGuides()
        controller?.updateStatus()
    }
    override func keyDown(with event: NSEvent) {
        guard controller?.busy != true else { return }
        if controller?.handleShortcut(event) == true { return }
        switch event.keyCode {
        case 36,76: do { try model.bake() } catch { controller?.show(error) }
        case 53:
            if drag == .expand { drag = .none; resizePreview=nil; controller?.crosshairOverlay.updateGuides() }
            else { drag = .none; originalObject=nil; model.cancel() }
        case 51,117:
            if model.pending != nil { drag = .none; originalObject=nil; model.cancel() }
            else { do { _=try model.cut(currentOnly:event.modifierFlags.contains(.shift)) } catch { controller?.show(error) } }
        case 123,124,125,126:
            guard var object=model.pending else { return }
            let step: CGFloat=event.modifierFlags.contains(.shift) ? CGFloat(controller?.snapStep ?? 10):1
            let d=CGPoint(x:event.keyCode == 123 ? -step:event.keyCode == 124 ? step:0,y:event.keyCode == 126 ? -step:event.keyCode == 125 ? step:0)
            let old=object.bounds; object.move(by:d); model.pending=object
            let box=object.occupiedBounds, prevSize=model.state.size
            if ceil(box.maxX) > prevSize.width || ceil(box.maxY) > prevSize.height {
                model.state.size=CGSize(width:max(prevSize.width,ceil(box.maxX)),height:max(prevSize.height,ceil(box.maxY)))
                model.dirty=true; syncSize(); needsDisplay=true; controller?.rulersChanged()
            } else {
                model.notify(old.union(object.bounds))
            }
        default: super.keyDown(with:event)
        }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if controller?.handleShortcut(event) == true { return true }
        return super.performKeyEquivalent(with:event)
    }
    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command) else { super.scrollWheel(with:event); return }
        zoomByScroll(event.scrollingDeltaY,at:convert(event.locationInWindow,from:nil))
    }
    func zoomByScroll(_ delta: CGFloat, at point: CGPoint) {
        guard let scroll=enclosingScrollView else { return }
        scroll.setMagnification(min(scroll.maxMagnification,max(scroll.minMagnification,zoom*exp(delta*0.03))),centeredAt:point)
        needsDisplay=true; controller?.rulersChanged()
    }
    override func rightMouseDown(with event: NSEvent) {
        panStart=event.locationInWindow; panOrigin=enclosingScrollView?.contentView.bounds.origin ?? .zero
    }
    override func rightMouseDragged(with event: NSEvent) {
        guard let scroll=enclosingScrollView else { return }
        let p=event.locationInWindow
        let target=CGPoint(x:panOrigin.x-(p.x-panStart.x)/zoom,y:panOrigin.y+(p.y-panStart.y)/zoom)
        let rect=CGRect(origin:target,size:scroll.contentView.bounds.size)
        scroll.contentView.scroll(to:scroll.contentView.constrainBoundsRect(rect).origin); scroll.reflectScrolledClipView(scroll.contentView)
        controller?.rulersChanged()
    }
    override func rightMouseUp(with event: NSEvent) {}
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let p=convert(sender.draggingLocation,from:nil)
        return controller?.receiveDrop(sender.draggingPasteboard,layerID:model.state.activeID,point:p) ?? false
    }
}

final class BoardRuler: NSView {
    static let baseUnit: CGFloat = 10
    static let labelThreshold: CGFloat = 75

    static func scaleSteps(forZoom zoom: CGFloat) -> (labelStep: CGFloat, snapStep: Int) {
        let z = max(zoom, 0.01)
        var labelStep = baseUnit
        while labelStep * z < labelThreshold {
            labelStep *= 2
        }
        let snap = labelStep >= 80 ? Int(labelStep / 4) : Int(baseUnit)
        return (labelStep, max(10, snap))
    }

    weak var canvas: CanvasView?
    var vertical = false
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill(); bounds.fill()
        guard let canvas,let c=NSGraphicsContext.current?.cgContext else { return }
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:bounds)
        let steps=Self.scaleSteps(forZoom:canvas.zoom)
        let unit=CGFloat(steps.snapStep)
        let labelStep=steps.labelStep
        let first=canvas.convert(CGPoint.zero,from:self), last=canvas.convert(CGPoint(x:bounds.maxX,y:bounds.maxY),from:self)
        let lo=vertical ? first.y:first.x, hi=vertical ? last.y:last.x
        guard hi > lo else { return }
        // The ruler can omit crowded labels while snapping remains tied to the configured image-pixel unit.
        let minor=unit/5*canvas.zoom >= 5 ? unit/5:unit*canvas.zoom >= 5 ? unit:labelStep
        let begin=Int(floor(lo/minor)), end=Int(ceil(hi/minor))
        c.setStrokeColor(NSColor.secondaryLabelColor.cgColor); c.setLineWidth(1)
        for i in begin...end {
            let value=CGFloat(i)*minor
            guard value >= 0 else { continue }
            let at=convert(CGPoint(x:value,y:value),from:canvas)
            let major=abs((value/unit).rounded()-value/unit)<0.001
            let label=abs((value/labelStep).rounded()-value/labelStep)<0.001
            if vertical {
                c.move(to:CGPoint(x:0,y:at.y)); c.addLine(to:CGPoint(x:major ? 9:5,y:at.y))
                if label { ("\(Int(value))" as NSString).draw(at:CGPoint(x:9,y:at.y+1),withAttributes:[.font:NSFont.monospacedDigitSystemFont(ofSize:8,weight:.regular),.foregroundColor:NSColor.secondaryLabelColor]) }
            } else {
                c.move(to:CGPoint(x:at.x,y:bounds.maxY)); c.addLine(to:CGPoint(x:at.x,y:bounds.maxY-(major ? 9:5)))
                if label { ("\(Int(value))" as NSString).draw(at:CGPoint(x:at.x+2,y:1),withAttributes:[.font:NSFont.monospacedDigitSystemFont(ofSize:9,weight:.regular),.foregroundColor:NSColor.secondaryLabelColor]) }
            }
        }
        c.strokePath()
    }
}
