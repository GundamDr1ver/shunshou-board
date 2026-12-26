import AppKit
import XCTest
@testable import Board

// These events are delivered directly to hidden test views, never posted to the user's desktop.
final class NativeAcceptanceTests: XCTestCase {
    private func board(tool: Tool) -> BoardWindow {
        _=NSApplication.shared
        let board=BoardWindow()
        board.window?.contentView?.layoutSubtreeIfNeeded()
        board.toolControl.selectedSegment=Tool.allCases.firstIndex(of:tool)!
        return board
    }
    private func mouse(_ board: BoardWindow,_ type: NSEvent.EventType,_ point: CGPoint,_ flags: NSEvent.ModifierFlags = [],clickCount: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with:type,location:board.canvas.convert(point,to:nil),modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:board.window!.windowNumber,context:nil,eventNumber:1,clickCount:clickCount,pressure:1)!
    }
    private func drag(_ board: BoardWindow,from start: CGPoint,to end: CGPoint,flags: NSEvent.ModifierFlags = []) {
        board.canvas.mouseDown(with:mouse(board,.leftMouseDown,start,flags))
        board.canvas.mouseDragged(with:mouse(board,.leftMouseDragged,end,flags))
        board.canvas.mouseUp(with:mouse(board,.leftMouseUp,end,flags))
    }
    private func key(_ board: BoardWindow,code: UInt16,flags: NSEvent.ModifierFlags = []) {
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:board.window!.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
        board.canvas.keyDown(with:event)
    }

    func testContinuousBrushThenMoveConfirmAndUndo() throws {
        let b=board(tool:.brush)
        drag(b,from:CGPoint(x:100,y:100),to:CGPoint(x:200,y:200))
        XCTAssertEqual(b.model.pending?.points.count,2)
        XCTAssertTrue(b.model.state.layers[0].raster.tiles.isEmpty)

        // Clicking/dragging outside on canvas without geometry mode confirms and bakes first instead of starting next stroke.
        drag(b,from:CGPoint(x:300,y:300),to:CGPoint(x:360,y:340))
        XCTAssertNil(b.model.pending)
        XCTAssertFalse(b.model.state.layers[0].raster.tiles.isEmpty)
        XCTAssertEqual(b.model.undoStack.count,1)

        // Next drag starts the second brush stroke, and dragging inside moves it directly with brush still selected.
        drag(b,from:CGPoint(x:120,y:150),to:CGPoint(x:200,y:100))
        XCTAssertEqual(b.model.pending?.points.first,CGPoint(x:120,y:150))
        drag(b,from:CGPoint(x:150,y:130),to:CGPoint(x:180,y:150))
        XCTAssertEqual(b.model.pending?.points.first,CGPoint(x:150,y:170))
        key(b,code:124); key(b,code:125,flags:.shift)
        XCTAssertEqual(b.model.pending?.points.first,CGPoint(x:151,y:190))
        key(b,code:36); XCTAssertNil(b.model.pending); XCTAssertEqual(b.model.undoStack.count,2)
        let revision=b.model.state.layers[0].contentRevision
        b.undo(nil); XCTAssertNotEqual(b.model.state.layers[0].contentRevision,revision)
        b.redo(nil); XCTAssertEqual(b.model.state.layers[0].contentRevision,revision)
        b.model.dirty=false
    }

    func testBrushSelectionOutlineAppearsOnlyAfterRelease() throws {
        let b=board(tool:.brush)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:100,y:100)))
        b.canvas.mouseDragged(with:mouse(b,.leftMouseDragged,CGPoint(x:200,y:200)))
        b.crosshairOverlay.updateGuides()
        XCTAssertNil(b.crosshairOverlay.objectOutline.path)
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:200,y:200)))
        XCTAssertNotNil(b.crosshairOverlay.objectOutline.path)
        b.cancelObject()
    }

    func testRecognizedBrushShapesStayEditableWithBrushSelected() throws {
        let rectangle = [CGPoint(x:100,y:100), CGPoint(x:200,y:100), CGPoint(x:200,y:180), CGPoint(x:100,y:180), CGPoint(x:100,y:100)]
        let triangle = [CGPoint(x:150,y:100), CGPoint(x:200,y:190), CGPoint(x:100,y:190), CGPoint(x:150,y:100)]
        let circle = (0...40).map { index -> CGPoint in
            let angle = Double(index) * .pi / 20
            return CGPoint(x:150 + 50 * cos(angle), y:150 + 50 * sin(angle))
        }
        for (corners, tool) in [(rectangle, Tool.rectangle), (triangle, .triangle), (circle, .ellipse)] {
            let b = board(tool:.brush)
            b.geometry.state = .on
            var points = [corners[0]]
            for (a, b) in zip(corners, corners.dropFirst()) {
                points.append(CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2))
                points.append(b)
            }
            b.canvas.mouseDown(with:mouse(b,.leftMouseDown,points[0]))
            for point in points.dropFirst() {
                b.canvas.mouseDragged(with:mouse(b,.leftMouseDragged,point))
            }
            b.canvas.mouseUp(with:mouse(b,.leftMouseUp,points[0]))
            let shape = try XCTUnwrap(b.model.pending)
            XCTAssertEqual(shape.tool,tool)
            let frame = shape.frame
            let handle = CGPoint(x:frame.maxX,y:frame.maxY)
            drag(b,from:handle,to:handle)
            XCTAssertEqual(b.model.pending?.frame,frame)
            drag(b,from:handle,to:CGPoint(x:handle.x+30,y:handle.y+20))
            let resized = CGRect(origin:frame.origin,size:CGSize(width:frame.width+30,height:frame.height+20))
            XCTAssertEqual(b.model.pending?.frame,resized)
            drag(b,from:CGPoint(x:resized.midX,y:resized.midY),to:CGPoint(x:resized.midX+40,y:resized.midY+25))
            XCTAssertEqual(b.model.pending?.frame,resized.offsetBy(dx:40,dy:25))
            XCTAssertEqual(b.model.pending?.tool,tool)
            XCTAssertTrue(b.model.undoStack.isEmpty)
            XCTAssertTrue(b.model.state.layers[0].raster.tiles.isEmpty)
            drag(b,from:CGPoint(x:350,y:350),to:CGPoint(x:410,y:390))
            XCTAssertEqual(b.model.undoStack.count,1)
            XCTAssertFalse(b.model.state.layers[0].raster.tiles.isEmpty)
            b.model.dirty=false
        }
    }

    func testShapeResizeSnapsItsEndpoint() throws {
        let b=board(tool:.rectangle)
        b.scroll.magnification=2.0; b.rulersChanged() // snapStep = 10
        drag(b,from:CGPoint(x:103,y:107),to:CGPoint(x:207,y:183))
        XCTAssertEqual(b.model.pending?.frame,CGRect(x:103,y:107,width:104,height:76))
        drag(b,from:CGPoint(x:207,y:183),to:CGPoint(x:237,y:214),flags:.shift)
        XCTAssertEqual(b.model.pending?.frame.maxX,240)
        XCTAssertEqual(b.model.pending?.frame.maxY,210)
        b.scroll.magnification=0.75; b.rulersChanged() // snapStep = 40
        drag(b,from:CGPoint(x:240,y:210),to:CGPoint(x:390,y:315),flags:.shift)
        XCTAssertEqual(b.model.pending?.frame.maxX,400)
        XCTAssertEqual(b.model.pending?.frame.maxY,320)
        key(b,code:53); XCTAssertNil(b.model.pending); XCTAssertTrue(b.model.state.layers[0].raster.tiles.isEmpty)
    }

    func testTextChangesDoNotBakeAndLayerSwitchDoes() throws {
        let b=board(tool:.text)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:80,y:80),clickCount:1))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:80,y:80),clickCount:1))
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:90,y:90),clickCount:2))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:90,y:90),clickCount:2))
        XCTAssertTrue(b.canvas.isEditingText)
        b.canvas.textEditor.insertText("验收文字",replacementRange:b.canvas.textEditor.selectedRange())
        XCTAssertEqual(b.model.pending?.text,"验收文字")
        b.canvas.textEditor.setSelectedRange(NSRange(location:0,length:2))
        b.canvas.textEditor.insertText("修改",replacementRange:b.canvas.textEditor.selectedRange())
        b.fontSizeField.doubleValue=48
        b.foreground.color=NSColor(srgbRed:0,green:0,blue:1,alpha:1)
        b.settingsChanged(b.fontSizeField); b.settingsChanged(b.foreground)
        XCTAssertEqual(b.model.pending?.text,"修改文字"); XCTAssertEqual(b.model.pending?.fontSize,48)
        XCTAssertTrue(b.model.undoStack.isEmpty)
        b.addLayer()
        XCTAssertFalse(b.canvas.isEditingText)
        XCTAssertNil(b.model.pending); XCTAssertFalse(b.model.state.layers[0].raster.tiles.isEmpty)
        XCTAssertEqual(b.model.state.layers.count,2)
        b.model.dirty=false
    }

    func testDoubleClickInlineTextCRUDAndEnterBakesWithFontAndSize() throws {
        let b=board(tool:.text)
        let settings=try XCTUnwrap(b.fontSizeField.superview as? NSStackView)
        XCTAssertFalse(settings.arrangedSubviews.contains { ($0 as? NSTextField)?.placeholderString == "添加文字内容" })

        drag(b,from:CGPoint(x:60,y:60),to:CGPoint(x:260,y:140))
        XCTAssertEqual(b.model.pending?.tool,.text)
        XCTAssertEqual(b.model.pending?.text,"")
        XCTAssertFalse(b.canvas.isEditingText)

        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:100,y:90),clickCount:2))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:100,y:90),clickCount:2))
        XCTAssertTrue(b.canvas.isEditingText)
        XCTAssertTrue(b.window?.firstResponder === b.canvas.textEditor)

        b.canvas.textEditor.insertText("Hello 画板!",replacementRange:b.canvas.textEditor.selectedRange())
        XCTAssertEqual(b.model.pending?.text,"Hello 画板!")
        b.canvas.textEditor.deleteBackward(nil)
        XCTAssertEqual(b.model.pending?.text,"Hello 画板")
        b.canvas.textEditor.setSelectedRange(NSRange(location:0,length:6))
        b.canvas.textEditor.insertText("顺手",replacementRange:b.canvas.textEditor.selectedRange())
        XCTAssertEqual(b.model.pending?.text,"顺手画板")

        b.fontName="Menlo"
        b.fontSizeField.doubleValue=42
        b.settingsChanged(b.fontSizeField)
        XCTAssertEqual(b.model.pending?.fontName,"Menlo")
        XCTAssertEqual(b.model.pending?.fontSize,42)
        XCTAssertTrue(b.model.state.layers[0].raster.tiles.isEmpty)

        XCTAssertTrue(b.canvas.textView(b.canvas.textEditor,doCommandBy:#selector(NSResponder.insertNewline(_:))))
        XCTAssertFalse(b.canvas.isEditingText)
        XCTAssertNil(b.model.pending)
        XCTAssertFalse(b.model.state.layers[0].raster.tiles.isEmpty)
        XCTAssertEqual(b.model.undoStack.count,1)
        b.model.dirty=false
    }

    func testTextCopyPasteCopiesTransparentTextBoxWithoutBackground() throws {
        let b=board(tool:.text)
        let pb=NSPasteboard(name:NSPasteboard.Name("SimpleBoardTextTest-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        b.pasteboard=pb
        let red=RGBA(r:1,g:0,b:0,a:1), blue=RGBA(r:0,g:0,b:1,a:1)
        b.model.pending=EditableObject(tool:.rectangle,frame:CGRect(x:0,y:0,width:220,height:160),color:red,lineWidth:1,filled:true,layerID:b.model.state.activeID)
        try b.model.bake()

        b.foreground.color=blue.ns
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:20,y:20),clickCount:1))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:20,y:20),clickCount:1))
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:30,y:30),clickCount:2))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:30,y:30),clickCount:2))
        b.canvas.textEditor.insertText("透明拷贝",replacementRange:b.canvas.textEditor.selectedRange())
        b.canvas.endTextEditing()

        let copiedImage=try b.model.copyImage(currentOnly:false)
        let sampleCtx=try bitmapContext(1,1)
        drawImage(copiedImage.cropping(to:CGRect(x:0,y:0,width:1,height:1))!,in:CGRect(x:0,y:0,width:1,height:1),on:sampleCtx)
        let copiedAlpha=sampleCtx.data!.assumingMemoryBound(to:UInt8.self)[3]
        XCTAssertEqual(copiedAlpha,0,"Copied text image background must be transparent")

        b.copy(nil)
        XCTAssertNotNil(b.model.pending)
        b.paste(nil)
        XCTAssertEqual(b.model.pending?.tool,.text)
        XCTAssertEqual(b.model.pending?.text,"透明拷贝")
        XCTAssertNil(b.model.pending?.image)

        let delta=CGPoint(x:320-(b.model.pending?.frame.minX ?? 0),y:320-(b.model.pending?.frame.minY ?? 0))
        b.model.pending?.move(by:delta)
        try b.model.bake()
        let composite=try b.model.state.composite()
        let checkCtx=try bitmapContext(1,1)
        drawImage(composite.cropping(to:CGRect(x:320,y:320,width:1,height:1))!,in:CGRect(x:0,y:0,width:1,height:1),on:checkCtx)
        XCTAssertEqual(checkCtx.data!.assumingMemoryBound(to:UInt8.self)[3],0,"Pasted text box must remain transparent without red background")
        b.model.dirty=false
    }

    func testOutsideClickConfirmsGeometryAndTextBeforeStartingNextDrag() throws {
        let b=board(tool:.rectangle)
        drag(b,from:CGPoint(x:50,y:50),to:CGPoint(x:150,y:120))
        XCTAssertEqual(b.model.pending?.tool,.rectangle)
        XCTAssertTrue(b.model.state.layers[0].raster.tiles.isEmpty)

        drag(b,from:CGPoint(x:300,y:300),to:CGPoint(x:420,y:380))
        XCTAssertNil(b.model.pending)
        XCTAssertFalse(b.model.state.layers[0].raster.tiles.isEmpty)
        XCTAssertEqual(b.model.undoStack.count,1)

        drag(b,from:CGPoint(x:300,y:300),to:CGPoint(x:420,y:380))
        XCTAssertEqual(b.model.pending?.frame,CGRect(x:300,y:300,width:120,height:80))
        b.cancelObject()

        b.toolControl.selectedSegment=Tool.allCases.firstIndex(of:.text)!
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:80,y:200),clickCount:1))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:80,y:200),clickCount:1))
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:90,y:210),clickCount:2))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:90,y:210),clickCount:2))
        b.canvas.textEditor.insertText("点击烘焙",replacementRange:b.canvas.textEditor.selectedRange())
        XCTAssertTrue(b.canvas.isEditingText)

        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:500,y:500),clickCount:1))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:500,y:500),clickCount:1))
        XCTAssertFalse(b.canvas.isEditingText)
        XCTAssertNil(b.model.pending)
        XCTAssertEqual(b.model.undoStack.count,2)

        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:500,y:500),clickCount:1))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:500,y:500),clickCount:1))
        XCTAssertEqual(b.model.pending?.tool,.text)
        b.cancelObject()
        b.model.dirty=false
    }

    func testImageDropUsesChosenLayerAndRemainsEditable() throws {
        let b=board(tool:.brush)
        let first=b.model.state.activeID; b.addLayer(); let target=b.model.state.activeID
        try b.model.selectLayer(first)
        let c=try bitmapContext(24,16); c.setFillColor(RGBA.black.cg); c.fill(CGRect(x:0,y:0,width:24,height:16))
        let pasteboard=NSPasteboard(name:NSPasteboard.Name("SimpleBoardTest-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.setData(try imageData(c.makeImage()!),forType:.png)
        XCTAssertTrue(b.receiveDrop(pasteboard,layerID:target,point:CGPoint(x:50,y:60)))
        XCTAssertEqual(b.model.state.activeID,target); XCTAssertEqual(b.model.pending?.layerID,target)
        XCTAssertEqual(b.model.pending?.frame,CGRect(x:50,y:60,width:24,height:16))
        XCTAssertTrue(b.model.state.layers.allSatisfy({$0.raster.tiles.isEmpty}))
        b.cancelObject(); XCTAssertNil(b.model.pending); b.model.dirty=false
    }

    func testCrosshairRulersAndPixelStroke() throws {
        let b=board(tool:.brush)
        b.toggleCrosshair(); XCTAssertTrue(b.canvas.crosshair)
        b.canvas.mouseMoved(with:mouse(b,.mouseMoved,CGPoint(x:80,y:90)))
        b.freezeCrosshair(); XCTAssertFalse(b.canvas.trackingCrosshair)
        let horizontal=b.crosshairOverlay.horizontal.frame, vertical=b.crosshairOverlay.vertical.frame
        b.canvas.mouseMoved(with:mouse(b,.mouseMoved,CGPoint(x:120,y:130)))
        XCTAssertEqual(b.canvas.frozenPoint,CGPoint(x:80,y:90))
        XCTAssertEqual(b.crosshairOverlay.horizontal.frame,horizontal); XCTAssertEqual(b.crosshairOverlay.vertical.frame,vertical)
        b.scroll.magnification=2; b.scroll.contentView.scroll(to:CGPoint(x:20,y:30)); b.rulersChanged()
        let frozen=b.crosshairOverlay.convert(b.canvas.frozenPoint,from:b.canvas)
        XCTAssertEqual(b.crosshairOverlay.horizontal.frame.minY,frozen.y)
        XCTAssertEqual(b.crosshairOverlay.vertical.frame.minX,frozen.x)
        XCTAssertEqual(b.crosshairOverlay.horizontal.frame.height,1)
        XCTAssertNil(b.crosshairOverlay.hitTest(frozen))
        b.toggleRulers(); b.window?.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(b.topRuler.isHidden); XCTAssertEqual(b.topRuler.frame.height,0)
        b.toggleRulers(); b.window?.contentView?.layoutSubtreeIfNeeded()
        XCTAssertFalse(b.topRuler.isHidden); XCTAssertEqual(b.topRuler.frame.height,24)
        b.scroll.magnification=16; b.rulersChanged(); XCTAssertTrue(b.canvas.pixelEditing)
        drag(b,from:CGPoint(x:100,y:100),to:CGPoint(x:110,y:100))
        XCTAssertEqual(b.model.state.layers.count,1); XCTAssertEqual(b.model.undoStack.count,1)
        b.undo(nil); XCTAssertEqual(b.model.state.layers.count,1)
        b.model.dirty=false
    }

    func testCanvasEdgeExpansionAndInwardDragUndoGranularity() throws {
        let b=board(tool:.select)
        drag(b,from:CGPoint(x:1280,y:400),to:CGPoint(x:1400,y:400))
        XCTAssertEqual(b.model.state.size,CGSize(width:1400,height:800)); XCTAssertEqual(b.model.undoStack.count,1)
        drag(b,from:CGPoint(x:700,y:800),to:CGPoint(x:700,y:880))
        XCTAssertEqual(b.model.state.size,CGSize(width:1400,height:880)); XCTAssertEqual(b.model.undoStack.count,2)
        b.undo(nil); XCTAssertEqual(b.model.state.size,CGSize(width:1400,height:800))
        drag(b,from:CGPoint(x:1400,y:400),to:CGPoint(x:1300,y:400))
        XCTAssertEqual(b.model.state.size,CGSize(width:1300,height:800)); XCTAssertEqual(b.model.undoStack.count,2)
        b.model.dirty=false
    }

    func testSeparatePixelClicksNeverAddLayers() throws {
        let b=board(tool:.brush); b.scroll.magnification=16; b.rulersChanged()
        let original=b.model.state.layers[0].revision
        for i in 0..<20 {
            let point=CGPoint(x:100+i,y:100)
            b.canvas.mouseDown(with:mouse(b,.leftMouseDown,point))
            b.canvas.mouseUp(with:mouse(b,.leftMouseUp,point))
        }
        XCTAssertEqual(b.model.state.layers.count,1)
        XCTAssertNotEqual(b.model.state.layers[0].revision,original)
        XCTAssertEqual(b.model.undoStack.count,20)
        b.undo(nil); XCTAssertEqual(b.model.state.layers.count,1)
        b.model.dirty=false
    }

    func testUnrecognizedBrushGeometryStrokeConfirmsOnOutsideClick() throws {
        let b=board(tool:.brush)
        b.geometry.state = .on
        let scribble=[CGPoint(x:100,y:100),CGPoint(x:140,y:170),CGPoint(x:180,y:110),CGPoint(x:120,y:130),CGPoint(x:160,y:190),CGPoint(x:110,y:190),CGPoint(x:190,y:150)]
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,scribble[0]))
        for point in scribble.dropFirst() {
            b.canvas.mouseDragged(with:mouse(b,.leftMouseDragged,point))
        }
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,scribble.last!))
        XCTAssertEqual(b.model.pending?.tool,.brush)
        XCTAssertTrue(b.model.state.layers[0].raster.tiles.isEmpty)

        // Clicking/dragging outside on canvas confirms and bakes without starting a new stroke.
        drag(b,from:CGPoint(x:360,y:360),to:CGPoint(x:420,y:420))
        XCTAssertNil(b.model.pending)
        XCTAssertFalse(b.model.state.layers[0].raster.tiles.isEmpty)
        XCTAssertEqual(b.model.undoStack.count,1)

        // Next drag starts a new stroke.
        drag(b,from:CGPoint(x:360,y:360),to:CGPoint(x:420,y:420))
        XCTAssertNotNil(b.model.pending)
        b.cancelObject()
        b.model.dirty=false
    }

    func testCloseAndTerminatePromptOnlyOnce() throws {
        // 1. Closing window via close button then triggering applicationShouldTerminate prompts only once.
        let b1=board(tool:.rectangle)
        let appDelegate1=AppDelegate(); appDelegate1.board=b1
        b1.showWindow(nil)
        drag(b1,from:CGPoint(x:40,y:40),to:CGPoint(x:120,y:100))
        try b1.model.bake()
        XCTAssertTrue(b1.hasUnsavedChanges)
        var prompts1=0
        b1.confirmDiscardPrompt={ _ in prompts1 += 1; return true }
        let window1=try XCTUnwrap(b1.window)
        XCTAssertTrue(b1.windowShouldClose(window1))
        window1.orderOut(nil)
        XCTAssertEqual(appDelegate1.applicationShouldTerminate(NSApp),.terminateNow)
        XCTAssertEqual(prompts1,1)

        // 2. Quitting directly via Cmd+Q (applicationShouldTerminate) followed by window close check prompts only once.
        let b2=board(tool:.rectangle)
        let appDelegate2=AppDelegate(); appDelegate2.board=b2
        b2.showWindow(nil)
        drag(b2,from:CGPoint(x:40,y:40),to:CGPoint(x:120,y:100))
        var prompts2=0
        b2.confirmDiscardPrompt={ _ in prompts2 += 1; return true }
        let window2=try XCTUnwrap(b2.window)
        XCTAssertEqual(appDelegate2.applicationShouldTerminate(NSApp),.terminateNow)
        XCTAssertTrue(b2.windowShouldClose(window2))
        window2.orderOut(nil)
        XCTAssertEqual(prompts2,1)
    }

    func testOversizedImagePasteExpandsCanvasBy100PxAndCentersViewport() throws {
        let b=board(tool:.select)
        let pb=NSPasteboard(name:NSPasteboard.Name("SimpleBoardOversizePaste-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        b.pasteboard=pb

        let imgW=1800, imgH=1200
        let c=try bitmapContext(imgW,imgH)
        c.setFillColor(RGBA(r:0.2,g:0.5,b:0.9,a:1).cg)
        c.fill(CGRect(x:0,y:0,width:imgW,height:imgH))
        pb.clearContents()
        pb.setData(try imageData(XCTUnwrap(c.makeImage())),forType:.png)

        b.paste(nil)
        XCTAssertEqual(b.model.state.size,CGSize(width:CGFloat(imgW+100),height:CGFloat(imgH+100)))
        let pasted=try XCTUnwrap(b.model.pending)
        XCTAssertEqual(pasted.frame.size,CGSize(width:imgW,height:imgH))

        let visible=b.scroll.contentView.bounds
        XCTAssertEqual(visible.midX,pasted.frame.midX,accuracy:2.0)
        XCTAssertEqual(visible.midY,pasted.frame.midY,accuracy:2.0)
        b.cancelObject()
        b.model.dirty=false
    }

    func testCanvasStretchPreservesPendingFocusClampsToObjectAndObjectExpandsCanvas() throws {
        let b=board(tool:.rectangle)
        drag(b,from:CGPoint(x:200,y:150),to:CGPoint(x:500,y:350))
        XCTAssertEqual(b.model.pending?.frame,CGRect(x:200,y:150,width:300,height:200))

        // Dragging canvas right edge inward to x=300 must clamp at object's maxX (500) and keep pending focused!
        drag(b,from:CGPoint(x:1280,y:400),to:CGPoint(x:300,y:400))
        XCTAssertEqual(b.model.state.size.width,500)
        XCTAssertNotNil(b.model.pending,"Manual canvas stretch must preserve pending object focus")
        XCTAssertTrue(b.model.state.layers[0].raster.tiles.isEmpty,"Pending object must not be baked by canvas stretch")

        // Dragging canvas bottom edge inward to y=100 must clamp at object's maxY (350) and keep pending focused!
        drag(b,from:CGPoint(x:250,y:800),to:CGPoint(x:250,y:100))
        XCTAssertEqual(b.model.state.size.height,350)
        XCTAssertNotNil(b.model.pending)

        // Moving the pending object beyond the right/bottom canvas boundary expands the canvas simultaneously!
        drag(b,from:CGPoint(x:300,y:250),to:CGPoint(x:450,y:350))
        XCTAssertEqual(b.model.pending?.frame.maxX,650)
        XCTAssertEqual(b.model.pending?.frame.maxY,450)
        XCTAssertEqual(b.model.state.size,CGSize(width:650,height:450))
        b.cancelObject()
        b.model.dirty=false
    }

    func testObjectScaleButtonsMirrorFlipTrianglesAndCornerRotationArc() throws {
        let b=board(tool:.triangle)
        b.fill.state = .on
        drag(b,from:CGPoint(x:100,y:40),to:CGPoint(x:200,y:120))
        XCTAssertEqual(b.model.pending?.frame,CGRect(x:100,y:40,width:100,height:80))
        b.crosshairOverlay.updateGuides()
        XCTAssertNotNil(b.crosshairOverlay.flipHandles.path)
        XCTAssertNotNil(b.crosshairOverlay.rotateHandle.path)

        // +/- 0.1 proportional scale buttons around object W/H
        b.scaleObjectUp()
        XCTAssertEqual(try XCTUnwrap(b.model.pending?.frame.width),110,accuracy:0.01)
        XCTAssertEqual(try XCTUnwrap(b.model.pending?.frame.height),88,accuracy:0.01)
        b.scaleObjectDown()
        XCTAssertEqual(try XCTUnwrap(b.model.pending?.frame.width),99,accuracy:0.01)
        XCTAssertEqual(try XCTUnwrap(b.model.pending?.frame.height),79.2,accuracy:0.01)

        // Click bottom mirror-flip triangle: flips vertically in place without moving frame or canvas
        let beforeFlip=try XCTUnwrap(b.model.pending?.frame)
        let canvasSizeBefore=b.model.state.size
        let bottomButton=CGPoint(x:beforeFlip.midX,y:beforeFlip.maxY+11)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,bottomButton))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,bottomButton))
        let afterBottom=try XCTUnwrap(b.model.pending)
        XCTAssertTrue(afterBottom.flippedY)
        XCTAssertEqual(afterBottom.frame,beforeFlip)
        XCTAssertEqual(b.model.state.size,canvasSizeBefore)

        // Click top mirror-flip triangle: toggles vertical flip back in place
        let topButton=CGPoint(x:afterBottom.frame.midX,y:afterBottom.frame.minY-11)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,topButton))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,topButton))
        let afterTop=try XCTUnwrap(b.model.pending)
        XCTAssertFalse(afterTop.flippedY)
        XCTAssertEqual(afterTop.frame,beforeFlip)

        // Click right mirror-flip triangle: flips horizontally in place
        let rightButton=CGPoint(x:afterTop.frame.maxX+11,y:afterTop.frame.midY)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,rightButton))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,rightButton))
        let afterRight=try XCTUnwrap(b.model.pending)
        XCTAssertTrue(afterRight.flippedX)
        XCTAssertEqual(afterRight.frame,beforeFlip)

        // Click left mirror-flip triangle: toggles horizontal flip back in place
        let leftButton=CGPoint(x:afterRight.frame.minX-11,y:afterRight.frame.midY)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,leftButton))
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,leftButton))
        let afterLeft=try XCTUnwrap(b.model.pending)
        XCTAssertFalse(afterLeft.flippedX)
        XCTAssertEqual(afterLeft.frame,beforeFlip)
        XCTAssertEqual(b.model.state.size,canvasSizeBefore)

        // Drag bottom-right outer curved arrow rotation arc with Shift to snap rotation around center
        b.model.pending?.move(by:CGPoint(x:40,y:40))
        let readyToRotate=try XCTUnwrap(b.model.pending)
        let center=readyToRotate.center
        let arcGrab=CGPoint(x:readyToRotate.frame.maxX+10,y:readyToRotate.frame.maxY+10)
        let targetPoint=CGPoint(x:center.x-80,y:center.y+80)
        drag(b,from:arcGrab,to:targetPoint,flags:.shift)
        let rotated=try XCTUnwrap(b.model.pending)
        XCTAssertEqual(rotated.center.x,center.x,accuracy:0.01)
        XCTAssertEqual(rotated.center.y,center.y,accuracy:0.01)
        XCTAssertNotEqual(rotated.rotation,0)
        try b.model.bake()
        XCTAssertNil(b.model.pending)
        b.model.dirty=false
    }

    func testLockedCrosshairSnapsBrushRulerGeometryStartAndPrioritizesCenterWithWiderRange() throws {
        let b=board(tool:.rectangle)
        b.actualSize()
        XCTAssertEqual(b.canvas.zoom,1,accuracy:0.001)
        b.toggleCrosshair()
        // Lock crosshair at a non-grid coordinate (303, 207) to verify center priority even over Shift grid snap!
        b.canvas.mouseMoved(with:mouse(b,.mouseMoved,CGPoint(x:303,y:207)))
        b.freezeCrosshair()
        XCTAssertTrue(b.canvas.crosshairSnapActive)
        XCTAssertEqual(b.canvas.frozenPoint,CGPoint(x:303,y:207))

        // 1. Center snap has wider range (14pt > 8pt line snap) and higher priority than Shift grid snap (20px at zoom=1):
        // At zoom=1, (312, 216) has |dx|=9 > 8 and |dy|=9 > 8 (outside single-axis line snap!), hypot(9, 9)=12.73 <= 14.
        drag(b,from:CGPoint(x:312,y:216),to:CGPoint(x:453,y:338),flags:.shift)
        let rectFromCenter=try XCTUnwrap(b.model.pending)
        XCTAssertEqual(rectFromCenter.frame.origin,CGPoint(x:303,y:207),"Geometry start within 14pt of center must snap to crosshair center with priority over Shift grid")
        XCTAssertEqual(rectFromCenter.frame.maxX,460)
        XCTAssertEqual(rectFromCenter.frame.maxY,340)
        b.cancelObject()

        // Beyond 14pt diagonally (|dx|=11 > 8, |dy|=11 > 8, hypot=15.56 > 14), it does not snap to center
        drag(b,from:CGPoint(x:314,y:218),to:CGPoint(x:450,y:340))
        XCTAssertEqual(b.model.pending?.frame.origin,CGPoint(x:314,y:218))
        b.cancelObject()

        // 2. Single-axis crosshair snap as geometry start point: (420, 213) is 6pt from horizontal line y=207, far from x=303
        drag(b,from:CGPoint(x:420,y:213),to:CGPoint(x:520,y:310))
        let rectFromLine=try XCTUnwrap(b.model.pending)
        XCTAssertEqual(rectFromLine.frame.origin,CGPoint(x:420,y:207))
        b.cancelObject()

        // 3. Brush ruler mode: starting near center (295, 201) snaps start to (303, 207) and wobbling within +-6pt along horizontal crosshair draws a dead-straight horizontal line at y=207!
        b.toolControl.selectedSegment=Tool.allCases.firstIndex(of:.brush)!
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:295,y:201)))
        for pt in [CGPoint(x:308,y:208),CGPoint(x:330,y:212),CGPoint(x:380,y:202),CGPoint(x:440,y:211)] {
            b.canvas.mouseDragged(with:mouse(b,.leftMouseDragged,pt))
        }
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:440,y:211)))
        let hStroke=try XCTUnwrap(b.model.pending)
        XCTAssertEqual(hStroke.points.first,CGPoint(x:303,y:207))
        XCTAssertGreaterThanOrEqual(hStroke.points.count,4)
        for pt in hStroke.points {
            XCTAssertEqual(pt.y,207,accuracy:0.001,"All brush ruler points along horizontal crosshair must stay locked on y=207")
        }
        XCTAssertEqual(hStroke.points.last?.x,440)
        b.cancelObject()

        // 4. Vertical brush ruler: wobbling within +-6pt of x=303 draws a dead-straight vertical stroke at x=303
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,CGPoint(x:308,y:100)))
        for pt in [CGPoint(x:298,y:150),CGPoint(x:306,y:260),CGPoint(x:301,y:330)] {
            b.canvas.mouseDragged(with:mouse(b,.leftMouseDragged,pt))
        }
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:301,y:330)))
        let vStroke=try XCTUnwrap(b.model.pending)
        for pt in vStroke.points {
            XCTAssertEqual(pt.x,303,accuracy:0.001,"All brush ruler points along vertical crosshair must stay locked on x=303")
        }
        b.cancelObject()

        // 5. Hiding crosshair disables crosshair snapping immediately
        b.toggleCrosshair()
        XCTAssertFalse(b.canvas.crosshairSnapActive)
        b.toolControl.selectedSegment=Tool.allCases.firstIndex(of:.rectangle)!
        drag(b,from:CGPoint(x:312,y:216),to:CGPoint(x:400,y:300))
        XCTAssertEqual(b.model.pending?.frame.origin,CGPoint(x:312,y:216))
        b.cancelObject()
        b.model.dirty=false
    }

    func testObjectManipulationExtendsBlueDashedOutlineIntoHashGridWhilePressed() throws {
        let b=board(tool:.rectangle)
        drag(b,from:CGPoint(x:120,y:100),to:CGPoint(x:240,y:190))
        let object=try XCTUnwrap(b.model.pending)
        b.crosshairOverlay.updateGuides()
        let idleBox=try XCTUnwrap(b.crosshairOverlay.objectOutline.path?.boundingBoxOfPath)
        let clip=try XCTUnwrap(b.canvas.enclosingScrollView?.contentView)
        let visibleCanvas=b.crosshairOverlay.convert(clip.bounds,from:clip)
            .intersection(b.crosshairOverlay.bounds)
            .intersection(b.crosshairOverlay.convert(b.model.state.rect,from:b.canvas))
        XCTAssertLessThan(idleBox.width,visibleCanvas.width*0.5)
        XCTAssertLessThan(idleBox.height,visibleCanvas.height*0.5)

        // 1. Long-press / drag move on object body immediately extends dashed outline across full visible canvas (# grid)
        let bodyGrab=CGPoint(x:object.frame.midX,y:object.frame.midY)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,bodyGrab))
        XCTAssertTrue(b.canvas.isManipulatingObject)
        let moveHoldBox=try XCTUnwrap(b.crosshairOverlay.objectOutline.path?.boundingBoxOfPath)
        XCTAssertEqual(moveHoldBox.width,visibleCanvas.width,accuracy:1.0)
        XCTAssertEqual(moveHoldBox.height,visibleCanvas.height,accuracy:1.0)
        b.canvas.mouseDragged(with:mouse(b,.leftMouseDragged,CGPoint(x:bodyGrab.x+20,y:bodyGrab.y+15)))
        let moveDragBox=try XCTUnwrap(b.crosshairOverlay.objectOutline.path?.boundingBoxOfPath)
        XCTAssertEqual(moveDragBox.width,visibleCanvas.width,accuracy:1.0)
        XCTAssertEqual(moveDragBox.height,visibleCanvas.height,accuracy:1.0)
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:bodyGrab.x+20,y:bodyGrab.y+15)))
        XCTAssertFalse(b.canvas.isManipulatingObject)
        let afterMoveBox=try XCTUnwrap(b.crosshairOverlay.objectOutline.path?.boundingBoxOfPath)
        XCTAssertLessThan(afterMoveBox.width,visibleCanvas.width*0.5)

        // 2. Long-press / drag resize handle extends dashed outline into # grid
        let movedObj=try XCTUnwrap(b.model.pending)
        let resizeGrab=CGPoint(x:movedObj.frame.maxX,y:movedObj.frame.maxY)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,resizeGrab))
        XCTAssertTrue(b.canvas.isManipulatingObject)
        let resizeHoldBox=try XCTUnwrap(b.crosshairOverlay.objectOutline.path?.boundingBoxOfPath)
        XCTAssertEqual(resizeHoldBox.width,visibleCanvas.width,accuracy:1.0)
        XCTAssertEqual(resizeHoldBox.height,visibleCanvas.height,accuracy:1.0)
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,resizeGrab))
        XCTAssertFalse(b.canvas.isManipulatingObject)

        // 3. Long-press / drag rotation handle extends rotated dashed outline into # grid and restores on release
        let rotateGrab=CGPoint(x:movedObj.frame.maxX+10,y:movedObj.frame.maxY+10)
        b.canvas.mouseDown(with:mouse(b,.leftMouseDown,rotateGrab))
        XCTAssertTrue(b.canvas.isManipulatingObject)
        b.canvas.mouseDragged(with:mouse(b,.leftMouseDragged,CGPoint(x:movedObj.center.x-60,y:movedObj.center.y+80)))
        let rotateDragBox=try XCTUnwrap(b.crosshairOverlay.objectOutline.path?.boundingBoxOfPath)
        XCTAssertEqual(rotateDragBox.width,visibleCanvas.width,accuracy:1.0)
        XCTAssertEqual(rotateDragBox.height,visibleCanvas.height,accuracy:1.0)
        b.canvas.mouseUp(with:mouse(b,.leftMouseUp,CGPoint(x:movedObj.center.x-60,y:movedObj.center.y+80)))
        XCTAssertFalse(b.canvas.isManipulatingObject)
        let afterRotateBox=try XCTUnwrap(b.crosshairOverlay.objectOutline.path?.boundingBoxOfPath)
        XCTAssertLessThan(afterRotateBox.width,visibleCanvas.width*0.8)

        b.cancelObject()
        b.model.dirty=false
    }
}
