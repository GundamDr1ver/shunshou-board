import AppKit
import UniformTypeIdentifiers

extension NSPasteboard.PasteboardType {
    static let boardLayer=NSPasteboard.PasteboardType("com.vinasky.simpleboard.layer")
    static let boardText=NSPasteboard.PasteboardType("com.vinasky.simpleboard.text")
}

let toolbarControlHeight: CGFloat = 24

final class ToolSegmentedControl: NSSegmentedControl {
    var onBrushOptionsRequested: (() -> Void)?
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    func brushSegmentRect() -> CGRect {
        let x0 = width(forSegment: 0) + 2
        let w1 = width(forSegment: 1)
        return CGRect(x: x0, y: 0, width: w1, height: bounds.height)
    }

    override func mouseDown(with event: NSEvent) {
        let previous = selectedSegment
        let local = convert(event.locationInWindow, from: nil)
        let brushRect = brushSegmentRect()
        super.mouseDown(with: event)
        if selectedSegment == 1, brushRect.insetBy(dx: -4, dy: -4).contains(local) {
            if previous == 1 || local.x >= brushRect.maxX - 24 {
                onBrushOptionsRequested?()
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if brushSegmentRect().insetBy(dx: -2, dy: -2).contains(local) {
            selectedSegment = 1
            if let action { NSApp.sendAction(action, to: target, from: self) }
            onBrushOptionsRequested?()
            return
        }
        super.rightMouseDown(with: event)
    }
}

final class ToolbarButton: NSButton {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    override var intrinsicContentSize: NSSize {
        let f = font ?? .systemFont(ofSize: 12)
        let textWidth = title.isEmpty ? 0 : ceil((title as NSString).size(withAttributes: [.font: f]).width)
        let iconWidth: CGFloat = image != nil ? (title.isEmpty ? 14 : 18) : 0
        return NSSize(width: max(toolbarControlHeight, textWidth + iconWidth + 22), height: toolbarControlHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6.5, yRadius: 6.5)
        let fillAlpha: CGFloat = (isHighlighted && isEnabled) ? 0.14 : (isEnabled ? 0.065 : 0.03)
        NSColor.labelColor.withAlphaComponent(fillAlpha).setFill()
        path.fill()
        NSColor.labelColor.withAlphaComponent(isEnabled ? 0.11 : 0.05).setStroke()
        path.lineWidth = 1
        path.stroke()

        let f = font ?? .systemFont(ofSize: 12)
        let fg = isEnabled ? NSColor.labelColor : NSColor.disabledControlTextColor
        let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: fg]
        let textSize = title.isEmpty ? .zero : (title as NSString).size(withAttributes: attrs)
        let spacing: CGFloat = (image != nil && !title.isEmpty) ? 4 : 0
        let iconSide: CGFloat = image != nil ? 13 : 0
        let totalWidth = iconSide + spacing + textSize.width
        var cursorX = (bounds.width - totalWidth) / 2

        if let img = image {
            let tinted = img.copy() as? NSImage ?? img
            let iconRect = CGRect(x: cursorX, y: (bounds.height - iconSide) / 2, width: iconSide, height: iconSide)
            if tinted.isTemplate, let symbolConfig = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium).applying(.init(hierarchicalColor: fg)) as NSImage.SymbolConfiguration?,
               let configured = img.withSymbolConfiguration(symbolConfig) {
                configured.draw(in: iconRect)
            } else {
                tinted.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: isEnabled ? 0.9 : 0.4, respectFlipped: true, hints: nil)
            }
            cursorX += iconSide + spacing
        }
        if !title.isEmpty {
            let textY = (bounds.height - textSize.height) / 2
            (title as NSString).draw(at: CGPoint(x: cursorX, y: textY), withAttributes: attrs)
        }
    }
}

final class CenteredTextFieldCell: NSTextFieldCell {
    private func centeredRect(for bounds: NSRect) -> NSRect {
        let inset = bounds.insetBy(dx: 7, dy: 0)
        let f = font ?? .systemFont(ofSize: 12)
        let textHeight = ceil(f.ascender - f.descender + f.leading) + 2
        let y = inset.minY + floor((inset.height - textHeight) / 2)
        return NSRect(x: inset.minX, y: max(inset.minY, y), width: max(1, inset.width), height: min(inset.height, textHeight))
    }
    override func drawingRect(forBounds rect: NSRect) -> NSRect { centeredRect(for: rect) }
    override func titleRect(forBounds rect: NSRect) -> NSRect { centeredRect(for: rect) }
    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: centeredRect(for: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }
    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: centeredRect(for: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }
}

final class ToolbarTextField: NSTextField {
    override class var cellClass: AnyClass? {
        get { CenteredTextFieldCell.self }
        set {}
    }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    init(text: String) {
        super.init(frame: .zero)
        let centered = CenteredTextFieldCell(textCell: text)
        centered.isEditable = true
        centered.isSelectable = true
        centered.isScrollable = true
        centered.wraps = false
        centered.usesSingleLineMode = true
        centered.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        centered.textColor = .labelColor
        self.cell = centered
        self.stringValue = text
        self.isBordered = false
        self.isBezeled = false
        self.drawsBackground = false
        self.focusRingType = .none
        self.heightAnchor.constraint(equalToConstant: toolbarControlHeight).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6.5, yRadius: 6.5)
        (isEnabled ? NSColor.textBackgroundColor : NSColor.textBackgroundColor.withAlphaComponent(0.5)).setFill()
        path.fill()
        let focused = currentEditor() != nil
        (focused ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.15)).setStroke()
        path.lineWidth = focused ? 1.5 : 1
        path.stroke()
        super.draw(dirtyRect)
    }
}

final class ToolbarColorWell: NSColorWell {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
}

final class ToolbarDivider: NSView {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    override var intrinsicContentSize: NSSize { NSSize(width: 9, height: toolbarControlHeight) }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 9, height: toolbarControlHeight))
        widthAnchor.constraint(equalToConstant: 9).isActive = true
        heightAnchor.constraint(equalToConstant: toolbarControlHeight).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        CGRect(x: floor(bounds.midX), y: (bounds.height - 14) / 2, width: 1, height: 14).fill()
    }
}

final class BoardWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSMenuDelegate, NSMenuItemValidation {
    let model=BoardModel()
    lazy var canvas=CanvasView(model:model)
    let scroll=NSScrollView()
    let crosshairOverlay=CrosshairOverlay(frame:.zero)
    let table=NSTableView()
    let status=NSTextField(labelWithString:"")
    let crosshairHint=NSTextField(labelWithString:"")
    let topRuler=BoardRuler(), rightRuler=BoardRuler()
    let toolControl=ToolSegmentedControl()
    let foreground=ToolbarColorWell()
    let background=NSColorWell()
    let opacity=NSSlider(value:1,minValue:0,maxValue:1,target:nil,action:nil)
    let opacityValueLabel=NSTextField(labelWithString:"100%")
    let backgroundAlpha=NSSlider(value:0,minValue:0,maxValue:1,target:nil,action:nil)
    let backgroundAlphaValueLabel=NSTextField(labelWithString:"0%")
    let geometry=NSButton(checkboxWithTitle:"识别图形",target:nil,action:nil)
    private var brushPopover: NSPopover?
    let fill=NSButton(checkboxWithTitle:"填充",target:nil,action:nil)
    let colorHistory: ColorHistory
    let recentHistory: RecentHistory
    let recentMenu=NSMenu(title:"最近打开")
    let syncSystemRecents: Bool
    var missingRecentFileHandler: ((URL, String) -> Void)?
    let historyRow=NSStackView()
    var selectedLayerIDs: Set<UUID>=[]
    lazy var addLayerButton=button("新建",#selector(addLayer),symbol:"plus")
    lazy var deleteLayerButton=button("删除",#selector(deleteLayer),symbol:"minus")
    lazy var duplicateLayerButton=button("复制",#selector(duplicateLayer))
    lazy var renameLayerButton=button("重命名图层",#selector(renameLayer))
    lazy var mergeLayerButton=button("合并↓",#selector(mergeLayer))
    lazy var scaleObjectDownButton=toolbarButton("−",#selector(scaleObjectDown))
    lazy var scaleObjectUpButton=toolbarButton("+",#selector(scaleObjectUp))
    let widthField=ToolbarTextField(text:"4")
    let fontSizeField=ToolbarTextField(text:"28")
    let objectWidth=ToolbarTextField(text:""), objectHeight=ToolbarTextField(text:"")
    var fontName="Helvetica"
    var projectURL: URL?
    var busy=false
    private var magnificationObserver: NSObjectProtocol?
    private var scrollObserver: NSObjectProtocol?
    private var refreshing=false
    private var thumbnailCache: [UUID:(UUID,CGSize,NSImage)]=[:]
    private var layerRefreshPending=false
    private var storedTextBox: CopiedTextBox?
    private var storedPasteOrigin: CGPoint?
    private var storedPasteWasCut=false
    private var storedPasteChange = -1
    var pasteboard: NSPasteboard = .general
    var confirmDiscardPrompt: ((@escaping () -> Void) -> Bool)?
    var hasUnsavedChanges: Bool {
        if model.dirty { return true }
        guard let pending=model.pending else { return false }
        if pending.tool == .text && pending.image == nil {
            let currentText=canvas.isEditingText ? canvas.textEditor.string : pending.text
            return !currentText.isEmpty
        }
        return true
    }
    private var rulerHeight: NSLayoutConstraint?
    private var rulerWidth: NSLayoutConstraint?
    var tool: Tool { Tool.allCases[max(0,toolControl.selectedSegment)] }
    var color: RGBA { RGBA(foreground.color) }
    var lineWidth: CGFloat { CGFloat(max(0.25,min(1000,widthField.doubleValue))) }
    var fontSize: CGFloat { CGFloat(max(1,min(2000,fontSizeField.doubleValue))) }
    var geometryMode: Bool { geometry.state == .on }
    var filled: Bool { fill.state == .on }
    var snapStep: Int { BoardRuler.scaleSteps(forZoom:canvas.zoom).snapStep }

    init(defaults: UserDefaults = .standard, syncSystemRecents: Bool? = nil) {
        colorHistory=ColorHistory(defaults:defaults)
        recentHistory=RecentHistory(defaults:defaults)
        self.syncSystemRecents=syncSystemRecents ?? (defaults === UserDefaults.standard)
        let window=NSWindow(contentRect:CGRect(x:0,y:0,width:1320,height:900),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        super.init(window:window); window.delegate=self; window.minSize=CGSize(width:1180,height:640); window.title="顺手画板"; window.acceptsMouseMovedEvents=true; window.center()
        canvas.controller=self
        recentMenu.delegate=self
        model.syncPending={ [weak self] in self?.canvas.syncPendingTextFromEditor() }
        model.willBake={ [weak self] in self?.canvas.endTextEditing() }
        buildUI(); rebuildRecentMenu()
        if self.syncSystemRecents, NSDocumentController.shared.recentDocumentURLs.isEmpty, !recentHistory.urls.isEmpty {
            resyncSystemRecents()
        }
        model.changed={ [weak self] region in self?.refresh(region) }; refresh(nil)
        window.makeFirstResponder(canvas)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func button(_ title: String, _ action: Selector, symbol: String? = nil) -> NSButton {
        let b=NSButton(title:title,target:self,action:action); b.bezelStyle = .rounded
        if let symbol { b.image=NSImage(systemSymbolName:symbol,accessibilityDescription:title); b.imagePosition = .imageLeading }
        b.toolTip=title; return b
    }
    private func toolbarButton(_ title: String, _ action: Selector, symbol: String? = nil) -> ToolbarButton {
        let b=ToolbarButton(frame:.zero)
        b.title=title; b.target=self; b.action=action; b.isBordered=false
        b.font = .systemFont(ofSize:12,weight:.regular)
        if let symbol { b.image=NSImage(systemSymbolName:symbol,accessibilityDescription:title); b.imagePosition = .imageLeading }
        b.heightAnchor.constraint(equalToConstant:toolbarControlHeight).isActive=true
        b.toolTip=title; return b
    }
    private func toggleBrushPopover() {
        if let brushPopover, brushPopover.isShown {
            brushPopover.close()
            return
        }
        let popup = NSPopover()
        popup.behavior = .transient
        let vc = NSViewController()
        let box = NSView(frame: CGRect(x: 0, y: 0, width: 112, height: 36))
        geometry.removeFromSuperview()
        geometry.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(geometry)
        NSLayoutConstraint.activate([
            geometry.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
            geometry.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -12),
            geometry.centerYAnchor.constraint(equalTo: box.centerYAnchor)
        ])
        vc.view = box
        popup.contentSize = box.frame.size
        popup.contentViewController = vc
        brushPopover = popup
        popup.show(relativeTo: toolControl.brushSegmentRect(), of: toolControl, preferredEdge: .maxY)
    }
    private func row(_ items: [NSView], spacing: CGFloat=8) -> NSStackView {
        let stack=NSStackView(views:items); stack.orientation = .horizontal; stack.alignment = .centerY; stack.spacing=spacing; return stack
    }
    private func fixed(_ view: NSView, width: CGFloat) -> NSView { view.widthAnchor.constraint(equalToConstant:width).isActive=true; return view }
    private func buildUI() {
        guard let content=window?.contentView else { return }
        let root=NSStackView(); root.orientation = .vertical; root.spacing=0; root.alignment = .leading; root.edgeInsets.top=10
        root.translatesAutoresizingMaskIntoConstraints=false; content.addSubview(root)
        NSLayoutConstraint.activate([root.leadingAnchor.constraint(equalTo:content.leadingAnchor),root.trailingAnchor.constraint(equalTo:content.trailingAnchor),root.topAnchor.constraint(equalTo:content.topAnchor),root.bottomAnchor.constraint(equalTo:content.bottomAnchor)])

        toolControl.segmentCount=Tool.allCases.count; toolControl.trackingMode = .selectOne; toolControl.segmentStyle = .rounded; toolControl.controlSize = .regular
        for (i,tool) in Tool.allCases.enumerated() {
            toolControl.setImage(NSImage(systemSymbolName:tool.symbol,accessibilityDescription:tool.title),forSegment:i)
            let label = tool == .brush ? "画笔 ▾" : tool.title
            let segWidth: CGFloat = tool == .brush ? 82 : 69
            toolControl.setLabel(label,forSegment:i); toolControl.setWidth(segWidth,forSegment:i)
            toolControl.setToolTip(tool == .brush ? "画笔（点击箭头展开识别图形选项）" : tool.title,forSegment:i)
        }
        toolControl.selectedSegment=1; toolControl.target=self; toolControl.action=#selector(toolChanged)
        toolControl.onBrushOptionsRequested={ [weak self] in self?.toggleBrushPopover() }
        geometry.target=self; geometry.action=#selector(settingsChanged)
        let tools=row([toolControl]); tools.edgeInsets=NSEdgeInsets(top:0,left:12,bottom:0,right:12)
        root.addArrangedSubview(tools)

        foreground.color=RGBA.black.ns; foreground.supportsAlpha=true; foreground.target=self; foreground.action=#selector(settingsChanged)
        foreground.heightAnchor.constraint(equalToConstant:toolbarControlHeight).isActive=true
        foreground.setAccessibilityLabel("前景颜色"); foreground.toolTip="绘制颜色；颜色面板支持系统取色"
        fill.target=self; fill.action=#selector(settingsChanged)
        for field in [widthField,fontSizeField,objectWidth,objectHeight] { field.target=self; field.action=#selector(settingsChanged); field.delegate=self }
        widthField.toolTip="笔宽（图像像素）"; fontSizeField.toolTip="字号"
        widthField.setAccessibilityLabel("画笔宽度"); fontSizeField.setAccessibilityLabel("文字字号")
        objectWidth.setAccessibilityLabel("当前对象宽度"); objectHeight.setAccessibilityLabel("当前对象高度")
        scaleObjectDownButton.toolTip="对象宽高缩小 10%"; scaleObjectUpButton.toolTip="对象宽高放大 10%"
        scaleObjectDownButton.setAccessibilityLabel("缩小对象尺寸"); scaleObjectUpButton.setAccessibilityLabel("放大对象尺寸")
        historyRow.orientation = .horizontal; historyRow.spacing=4; refreshColorHistory()
        let settings=row([
            NSTextField(labelWithString:"笔宽"),fixed(widthField,width:48),fill,
            ToolbarDivider(),toolbarButton("字体",#selector(chooseFont)),fixed(fontSizeField,width:48),
            ToolbarDivider(),toolbarButton("取色",#selector(sampleColor),symbol:"eyedropper"),NSTextField(labelWithString:"颜色"),fixed(foreground,width:44),historyRow
        ])
        settings.edgeInsets=NSEdgeInsets(top:0,left:12,bottom:0,right:12); root.addArrangedSubview(settings)

        let operations=row([
            toolbarButton("撤销",#selector(undo(_:)),symbol:"arrow.uturn.backward"),
            toolbarButton("重做",#selector(redo(_:)),symbol:"arrow.uturn.forward"),
            ToolbarDivider(),
            toolbarButton("确认 ↩",#selector(confirmObject)),
            toolbarButton("取消 Esc",#selector(cancelObject)),
            toolbarButton("裁剪选区",#selector(cropSelection)),
            ToolbarDivider(),
            toolbarButton("−",#selector(zoomOut)),
            toolbarButton("适合窗口",#selector(fitCanvas)),
            toolbarButton("+",#selector(zoomIn)),
            ToolbarDivider(),
            NSTextField(labelWithString:"对象 W/H"),
            fixed(scaleObjectDownButton,width:28),
            fixed(objectWidth,width:56),
            fixed(objectHeight,width:56),
            fixed(scaleObjectUpButton,width:28)
        ])
        operations.edgeInsets=NSEdgeInsets(top:0,left:12,bottom:0,right:12); root.addArrangedSubview(operations)
        for line in [tools,settings,operations] { line.heightAnchor.constraint(equalToConstant:toolbarControlHeight).isActive=true }
        toolControl.heightAnchor.constraint(equalToConstant:toolbarControlHeight).isActive=true
        root.setCustomSpacing(8,after:tools); root.setCustomSpacing(8,after:settings); root.setCustomSpacing(12,after:operations)
        root.addArrangedSubview(separator())

        scroll.documentView=canvas; scroll.hasVerticalScroller=true; scroll.hasHorizontalScroller=true; scroll.allowsMagnification=true; scroll.minMagnification=0.05; scroll.maxMagnification=64
        scroll.backgroundColor = .underPageBackgroundColor; scroll.drawsBackground=true; scroll.contentView.postsBoundsChangedNotifications=true
        topRuler.canvas=canvas; rightRuler.canvas=canvas; rightRuler.vertical=true; crosshairOverlay.canvas=canvas
        topRuler.clipsToBounds=true; rightRuler.clipsToBounds=true
        let drawing=NSView(); drawing.translatesAutoresizingMaskIntoConstraints=false
        status.font = .monospacedDigitSystemFont(ofSize:11,weight:.regular); status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail; status.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        crosshairHint.font = .systemFont(ofSize:11,weight:.regular); crosshairHint.textColor = .secondaryLabelColor
        crosshairHint.alignment = .right; crosshairHint.setContentCompressionResistancePriority(.required,for:.horizontal)
        let bottomSeparator=separator()
        let bottomSpacer=NSView(); bottomSpacer.setContentHuggingPriority(.defaultLow,for:.horizontal)
        let bottom=row([status,bottomSpacer,crosshairHint]); bottom.edgeInsets=NSEdgeInsets(top:6,left:12,bottom:6,right:8)
        for view in [scroll,topRuler,rightRuler,crosshairOverlay,bottomSeparator,bottom] { view.translatesAutoresizingMaskIntoConstraints=false; drawing.addSubview(view) }
        rulerHeight=topRuler.heightAnchor.constraint(equalToConstant:24); rulerWidth=rightRuler.widthAnchor.constraint(equalToConstant:46)
        NSLayoutConstraint.activate([
            topRuler.leadingAnchor.constraint(equalTo:drawing.leadingAnchor),topRuler.topAnchor.constraint(equalTo:drawing.topAnchor),topRuler.trailingAnchor.constraint(equalTo:rightRuler.leadingAnchor),rulerHeight!,
            scroll.leadingAnchor.constraint(equalTo:drawing.leadingAnchor),scroll.topAnchor.constraint(equalTo:topRuler.bottomAnchor),scroll.bottomAnchor.constraint(equalTo:bottomSeparator.topAnchor),scroll.trailingAnchor.constraint(equalTo:rightRuler.leadingAnchor),
            crosshairOverlay.leadingAnchor.constraint(equalTo:scroll.leadingAnchor),crosshairOverlay.topAnchor.constraint(equalTo:scroll.topAnchor),crosshairOverlay.trailingAnchor.constraint(equalTo:scroll.trailingAnchor),crosshairOverlay.bottomAnchor.constraint(equalTo:scroll.bottomAnchor),
            rightRuler.topAnchor.constraint(equalTo:scroll.topAnchor),rightRuler.trailingAnchor.constraint(equalTo:drawing.trailingAnchor),rightRuler.bottomAnchor.constraint(equalTo:bottomSeparator.topAnchor),rulerWidth!,
            bottomSeparator.leadingAnchor.constraint(equalTo:drawing.leadingAnchor),bottomSeparator.trailingAnchor.constraint(equalTo:drawing.trailingAnchor),bottomSeparator.bottomAnchor.constraint(equalTo:bottom.topAnchor),
            bottom.leadingAnchor.constraint(equalTo:drawing.leadingAnchor),bottom.trailingAnchor.constraint(equalTo:rightRuler.leadingAnchor),bottom.bottomAnchor.constraint(equalTo:drawing.bottomAnchor)])

        let sidebar=buildSidebar()
        let split=NSSplitView(); split.isVertical=true; split.dividerStyle = .thin; split.addArrangedSubview(drawing); split.addArrangedSubview(sidebar)
        sidebar.widthAnchor.constraint(greaterThanOrEqualToConstant:240).isActive=true; sidebar.widthAnchor.constraint(lessThanOrEqualToConstant:300).isActive=true
        split.setHoldingPriority(.defaultLow,forSubviewAt:0); split.setHoldingPriority(.defaultHigh,forSubviewAt:1)
        root.addArrangedSubview(split); split.widthAnchor.constraint(equalTo:root.widthAnchor).isActive=true; split.setContentHuggingPriority(.defaultLow,for:.vertical)
        updateCrosshairHint()
        scrollObserver=NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:scroll.contentView,queue:.main) { [weak self] _ in self?.rulersChanged() }
        magnificationObserver=NotificationCenter.default.addObserver(forName:NSScrollView.didEndLiveMagnifyNotification,object:scroll,queue:.main) { [weak self] _ in self?.rulersChanged() }
    }
    private func separator() -> NSView { let box=NSBox(); box.boxType = .separator; return box }
    private func buildSidebar() -> NSView {
        let heading=NSTextField(labelWithString:"图层"); heading.font = .systemFont(ofSize:13,weight:.semibold)
        let help=NSTextField(wrappingLabelWithString:"拖拽调整层序 · ⌘点击多选\n拖入图片时悬停选层，松开切换到该层"); help.font = .systemFont(ofSize:11); help.textColor = .secondaryLabelColor
        let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("layer")); column.minWidth=0; column.width=216; column.resizingMask = .autoresizingMask
        table.style = .plain; table.intercellSpacing=CGSize(width:0,height:2)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle; table.autoresizingMask = .width
        table.addTableColumn(column); table.headerView=nil; table.rowHeight=48; table.delegate=self; table.dataSource=self; table.allowsEmptySelection=false; table.allowsMultipleSelection=true
        table.registerForDraggedTypes([.boardLayer,.fileURL,.png,.tiff]); table.setDraggingSourceOperationMask(.move,forLocal:true)
        table.setAccessibilityLabel("图层列表：拖拽排序，Command 点击多选，拖入图片悬停选层")
        let list=NSScrollView(); list.documentView=table; list.hasVerticalScroller=true; list.hasHorizontalScroller=false; list.borderType = .noBorder
        list.wantsLayer=true; list.layer?.cornerRadius=6; list.layer?.borderWidth=1; list.layer?.borderColor=NSColor.separatorColor.withAlphaComponent(0.6).cgColor; list.layer?.masksToBounds=true
        let add=row([addLayerButton,deleteLayerButton,duplicateLayerButton],spacing:6); add.distribution = .fillEqually
        let below=row([renameLayerButton,mergeLayerButton],spacing:6); below.distribution = .fillEqually
        for b in [addLayerButton,deleteLayerButton,duplicateLayerButton,renameLayerButton,mergeLayerButton] {
            b.heightAnchor.constraint(equalToConstant:toolbarControlHeight).isActive=true
        }
        background.supportsAlpha=false; background.target=self; background.action=#selector(layerBackgroundChanged); background.setAccessibilityLabel("图层背景颜色")
        background.heightAnchor.constraint(equalToConstant:toolbarControlHeight).isActive=true
        backgroundAlpha.target=self; backgroundAlpha.action=#selector(layerBackgroundChanged); backgroundAlpha.isContinuous=false; backgroundAlpha.setAccessibilityLabel("背景透明度")
        opacity.target=self; opacity.action=#selector(layerOpacityChanged); opacity.isContinuous=false; opacity.setAccessibilityLabel("整层透明度")
        for valueLabel in [backgroundAlphaValueLabel,opacityValueLabel] {
            valueLabel.font = .monospacedDigitSystemFont(ofSize:11,weight:.regular)
            valueLabel.textColor = .secondaryLabelColor
            valueLabel.alignment = .right
        }
        func inspectorRow(_ title: String, _ trailing: NSView) -> NSStackView {
            let label=NSTextField(labelWithString:title); label.font = .systemFont(ofSize:12); label.textColor = .labelColor
            let spacer=NSView(); spacer.setContentHuggingPriority(.defaultLow,for:.horizontal)
            let r=row([label,spacer,trailing],spacing:6)
            return r
        }
        let bgRow=inspectorRow("背景色",fixed(background,width:44))
        let bgAlphaHeader=inspectorRow("背景不透明度",backgroundAlphaValueLabel)
        let opacityHeader=inspectorRow("整层不透明度",opacityValueLabel)
        let stack=NSStackView(views:[heading,help,list,add,below,separator(),bgRow,bgAlphaHeader,backgroundAlpha,opacityHeader,opacity])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing=8; stack.edgeInsets=NSEdgeInsets(top:12,left:12,bottom:16,right:12)
        stack.setCustomSpacing(4,after:heading)
        stack.setCustomSpacing(10,after:help)
        stack.setCustomSpacing(10,after:list)
        stack.setCustomSpacing(6,after:add)
        stack.setCustomSpacing(12,after:below)
        stack.setCustomSpacing(12,after:stack.arrangedSubviews[5])
        stack.setCustomSpacing(10,after:bgRow)
        stack.setCustomSpacing(4,after:bgAlphaHeader)
        stack.setCustomSpacing(10,after:backgroundAlpha)
        stack.setCustomSpacing(4,after:opacityHeader)
        for v in [help,list,add,below,bgRow,bgAlphaHeader,backgroundAlpha,opacityHeader,opacity] { v.widthAnchor.constraint(equalTo:stack.widthAnchor,constant:-24).isActive=true }
        stack.arrangedSubviews[5].widthAnchor.constraint(equalTo:stack.widthAnchor,constant:-24).isActive=true
        list.heightAnchor.constraint(greaterThanOrEqualToConstant:120).isActive=true
        stack.wantsLayer=true
        stack.layer?.backgroundColor=NSColor.controlBackgroundColor.cgColor
        return stack
    }
    func layerAt(_ row: Int) -> Layer { model.state.layers[model.state.layers.count-1-row] }
    func numberOfRows(in tableView: NSTableView) -> Int { model.state.layers.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let layer=layerAt(row), view=NSTableCellView()
        let eye=NSButton(image:NSImage(systemSymbolName:layer.visible ? "eye":"eye.slash",accessibilityDescription:"显示或隐藏图层")!,target:self,action:#selector(toggleVisible(_:)))
        let lock=NSButton(image:NSImage(systemSymbolName:layer.locked ? "lock.fill":"lock.open",accessibilityDescription:"锁定或解锁图层")!,target:self,action:#selector(toggleLocked(_:)))
        for b in [eye,lock] { b.bezelStyle = .inline; b.tag=row; b.isBordered=false; b.isEnabled=selectedLayerIDs.count == 1; b.widthAnchor.constraint(equalToConstant:20).isActive=true; b.setContentCompressionResistancePriority(.required,for:.horizontal) }
        let thumb=NSImageView(); thumb.imageScaling = .scaleProportionallyUpOrDown; thumb.image=thumbnail(layer)
        thumb.wantsLayer=true; thumb.layer?.cornerRadius=4; thumb.layer?.borderWidth=0.75; thumb.layer?.borderColor=NSColor.separatorColor.cgColor; thumb.layer?.backgroundColor=NSColor.white.cgColor; thumb.layer?.masksToBounds=true
        let name=LayerNameField(labelWithString:layer.name); name.font = .systemFont(ofSize:12); name.usesSingleLineMode=true
        name.cell?.isScrollable=false; name.cell?.wraps=false; name.lineBreakMode = .byTruncatingTail; name.maximumNumberOfLines=1
        name.setContentCompressionResistancePriority(.defaultLow,for:.horizontal); name.setContentHuggingPriority(.defaultLow,for:.horizontal)
        name.widthAnchor.constraint(greaterThanOrEqualToConstant:0).isActive=true
        for control in [eye,thumb,name,lock] {
            control.translatesAutoresizingMaskIntoConstraints=false; view.addSubview(control)
            control.centerYAnchor.constraint(equalTo:view.centerYAnchor).isActive=true
        }
        NSLayoutConstraint.activate([
            eye.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:3),
            thumb.leadingAnchor.constraint(equalTo:eye.trailingAnchor,constant:6),thumb.widthAnchor.constraint(equalToConstant:38),thumb.heightAnchor.constraint(equalToConstant:34),
            name.leadingAnchor.constraint(equalTo:thumb.trailingAnchor,constant:6),name.trailingAnchor.constraint(equalTo:lock.leadingAnchor,constant:-6),
            lock.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-3)])
        return view
    }
    private func thumbnail(_ layer: Layer) -> NSImage? {
        let pending=model.pending?.layerID == layer.id ? model.pending:nil
        if pending == nil, let cache=thumbnailCache[layer.id], cache.0 == layer.revision, cache.1 == model.state.size { return cache.2 }
        if !layer.visible && layer.raster.source != nil { return NSImage(systemSymbolName:"photo",accessibilityDescription:"隐藏图层") }
        do {
            let scale=min(38/model.state.size.width,34/model.state.size.height), c=try bitmapContext(38,34)
            c.scaleBy(x:scale,y:scale); try layer.draw(on:c,size:model.state.size,region:model.state.rect,pending:pending)
            guard let image=c.makeImage() else { return nil }
            let result=NSImage(cgImage:image,size:CGSize(width:38,height:34)); if pending == nil { thumbnailCache[layer.id]=(layer.revision,model.state.size,result) }; return result
        } catch { return NSImage(systemSymbolName:"exclamationmark.triangle",accessibilityDescription:error.localizedDescription) }
    }
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !refreshing, !table.selectedRowIndexes.isEmpty else { return }
        selectedLayerIDs=Set(table.selectedRowIndexes.map { layerAt($0).id })
        perform {
            if selectedLayerIDs.count == 1 { try model.selectLayer(layerAt(table.selectedRow).id) }
            else {
                try model.bake()
                if !selectedLayerIDs.contains(model.state.activeID) { model.state.activeID=layerAt(table.selectedRow).id }
                refreshLayerPanel()
            }
        }
    }
    func selectionShouldChange(in tableView: NSTableView) -> Bool { !busy }
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        let item=NSPasteboardItem(); item.setString(layerAt(row).id.uuidString,forType:.boardLayer); return item
    }
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard !busy else { return [] }
        if info.draggingSource as? NSTableView === table {
            table.setDropRow(row,dropOperation:.above); return .move
        }
        guard row >= 0, row < model.state.layers.count else { return [] }
        let layer=layerAt(row)
        guard layer.visible, !layer.locked else { status.stringValue="该图层已隐藏或锁定，请拖到其他图层"; return [] }
        table.setDropRow(row,dropOperation:.on); return .copy
    }
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation operation: NSTableView.DropOperation) -> Bool {
        if info.draggingSource as? NSTableView === table {
            let ids=Set((info.draggingPasteboard.pasteboardItems ?? []).compactMap { $0.string(forType:.boardLayer).flatMap(UUID.init(uuidString:)) })
            do { selectedLayerIDs=ids; try model.reorderLayers(ids,toDisplayRow:row); return true } catch { show(error); return false }
        }
        guard row >= 0, row < model.state.layers.count else { return false }
        return receiveDrop(info.draggingPasteboard,layerID:layerAt(row).id,point:.zero)
    }
    func refresh(_ region: CGRect?) {
        if canvas.isEditingText, model.pending?.tool != .text { canvas.dismissTextEditor() }
        canvas.syncSize()
        if let region { canvas.setNeedsDisplay(region.insetBy(dx:-10/canvas.zoom,dy:-10/canvas.zoom)) }
        else {
            canvas.needsDisplay=true; refreshLayerPanel()
        }
        if let object=model.pending {
            objectWidth.stringValue="\(Int(object.frame.width.rounded()))"
            objectHeight.stringValue="\(Int(object.frame.height.rounded()))"
            scaleObjectDownButton.isEnabled=true
            scaleObjectUpButton.isEnabled=true
        } else {
            objectWidth.stringValue=""; objectHeight.stringValue=""
            scaleObjectDownButton.isEnabled=false
            scaleObjectUpButton.isEnabled=false
        }
        window?.isDocumentEdited=hasUnsavedChanges
        window?.representedURL=projectURL
        window?.title="\(projectURL?.deletingPathExtension().lastPathComponent ?? "未命名") — 顺手画板"
        if region == nil { rulersChanged() }
        else { crosshairOverlay.updateGuides(); updateStatus(); scheduleLayerRefresh() }
    }
    func refreshLayerPanel() {
        let ids=Set(model.state.layers.map(\.id)); selectedLayerIDs.formIntersection(ids)
        if selectedLayerIDs.isEmpty || !selectedLayerIDs.contains(model.state.activeID) { selectedLayerIDs=[model.state.activeID] }
        thumbnailCache=thumbnailCache.filter { ids.contains($0.key) }
        refreshing=true; table.reloadData()
        let selected=IndexSet(model.state.layers.indices.filter { selectedLayerIDs.contains(model.state.layers[$0].id) }.map { model.state.layers.count-1-$0 })
        table.selectRowIndexes(selected,byExtendingSelection:false)
        let layer=model.state.layers[model.state.activeIndex]
        background.color=RGBA(r:layer.background.r,g:layer.background.g,b:layer.background.b,a:1).ns
        backgroundAlpha.doubleValue=layer.background.a; opacity.doubleValue=layer.opacity
        backgroundAlphaValueLabel.stringValue="\(Int((layer.background.a*100).rounded()))%"
        opacityValueLabel.stringValue="\(Int((layer.opacity*100).rounded()))%"
        let single=selectedLayerIDs.count == 1
        duplicateLayerButton.isEnabled=single; renameLayerButton.isEnabled=single; mergeLayerButton.isEnabled=single && model.state.activeIndex > 0
        addLayerButton.isEnabled=true; deleteLayerButton.isEnabled = !selectedLayerIDs.isEmpty
        background.isEnabled = single && !layer.locked; backgroundAlpha.isEnabled=background.isEnabled; opacity.isEnabled=background.isEnabled
        refreshing=false
    }
    private func scheduleLayerRefresh() {
        guard !layerRefreshPending else { return }; layerRefreshPending=true
        DispatchQueue.main.async { [weak self] in guard let self else { return }; self.layerRefreshPending=false; self.refreshLayerPanel() }
    }
    func rulersChanged() {
        canvas.snapSpacingChanged()
        topRuler.needsDisplay=true; rightRuler.needsDisplay=true
        crosshairOverlay.update(); crosshairOverlay.updateGuides(); updateStatus()
    }
    func updateCrosshairHint() {
        let regular=NSFont.systemFont(ofSize:11,weight:.regular)
        let keyFont=NSFont.systemFont(ofSize:11,weight:.medium)
        let baseColor=NSColor.secondaryLabelColor
        let keyColor=NSColor.labelColor.withAlphaComponent(0.78)
        let result=NSMutableAttributedString()
        func appendKey(_ s: String) {
            result.append(NSAttributedString(string:s,attributes:[.font:keyFont,.foregroundColor:keyColor]))
        }
        func appendText(_ s: String) {
            result.append(NSAttributedString(string:s,attributes:[.font:regular,.foregroundColor:baseColor]))
        }
        if canvas.crosshair {
            appendKey("⌘R")
            appendText(" 关闭十字线 · 按住 ")
            appendKey("⇧")
            appendText(" 移动 · ")
            appendKey("⇧⌘R")
            appendText(" 锁定 · ")
        } else {
            appendKey("⌘R")
            appendText(" 开启十字线 · ")
        }
        if !canvas.snapping { appendKey("⇧") }
        appendText("吸附 \(snapStep) px")
        if crosshairHint.attributedStringValue != result {
            crosshairHint.attributedStringValue=result
        }
    }
    func updateStatus() {
        let s=model.state.size,p=canvas.pointer
        let selection=model.selection.map { " · 选区 \(Int($0.width))×\(Int($0.height))" } ?? ""
        let text="\(Int(s.width)) × \(Int(s.height)) px · \(model.state.layers.count) 层 · \(Int(canvas.zoom*100))%\(canvas.pixelEditing ? " · 像素网格/编辑":"") · x \(Int(p.x)) y \(Int(p.y))\(selection)\(busy ? " · 正在处理文件…":"")"
        if status.stringValue != text { status.stringValue=text }
        updateCrosshairHint()
    }
    func show(_ error: Error) { let alert=NSAlert(error:error); if let window { alert.beginSheetModal(for:window) }; status.stringValue=error.localizedDescription }
    func perform(_ body: () throws -> Void) { guard !busy else { NSSound.beep(); return }; do { try body() } catch { show(error) } }
    @objc func toolChanged() {
        window?.makeFirstResponder(canvas)
    }
    @objc func scaleObjectDown() { scalePendingObject(by:0.9) }
    @objc func scaleObjectUp() { scalePendingObject(by:1.1) }
    private func scalePendingObject(by factor: CGFloat) {
        guard !busy else { return }
        canvas.syncPendingTextFromEditor()
        guard var object=model.pending else { return }
        let old=object.bounds
        object.scaleProportionally(by:factor)
        if object.tool == .text {
            fontSizeField.doubleValue=Double((object.fontSize*10).rounded()/10)
        }
        model.pending=object
        if canvas.isEditingText { canvas.syncTextEditorStyle() }
        let prevSize=model.state.size
        _ = try? model.expandCanvasToFitPending(recordUndo:false)
        if model.state.size != prevSize {
            canvas.syncSize(); canvas.needsDisplay=true; rulersChanged()
        } else {
            model.notify(old.union(object.bounds))
        }
    }
    @objc func settingsChanged(_ sender: Any?) {
        if let well=sender as? NSColorWell { rememberColor(RGBA(well.color)) }
        canvas.syncPendingTextFromEditor()
        guard var object=model.pending else { return }
        let old=object.bounds
        if (sender as? NSTextField) === objectWidth || (sender as? NSTextField) === objectHeight {
            let w=objectWidth.doubleValue, h=objectHeight.doubleValue
            guard w.isFinite, h.isFinite, w > 0, h > 0, w < Double(Int.max)/256, h < Double(Int.max)/256 else {
                show(BoardError.invalid("对象宽高必须是有效的正像素数。")); refresh(old); return
            }
            object.resize(to:CGRect(origin:object.frame.origin,size:CGSize(width:w,height:h)))
        } else if (sender as? NSColorWell) === foreground {
            object.color=color
        } else if (sender as? NSTextField) === widthField {
            object.lineWidth=lineWidth
        } else if (sender as? NSButton) === fill {
            object.filled=filled
        } else if (sender as? NSTextField) === fontSizeField || sender is NSFontManager {
            if object.tool == .text {
                object.fontName=fontName; object.fontSize=fontSize
                object.fitText(maxWidth:max(240,model.state.size.width-object.frame.minX))
            }
        } else {
            object.color=color; object.lineWidth=lineWidth; object.filled=filled
            if object.tool == .text {
                object.fontName=fontName; object.fontSize=fontSize
                object.fitText(maxWidth:max(240,model.state.size.width-object.frame.minX))
            }
        }
        model.pending=object
        if canvas.isEditingText { canvas.syncTextEditorStyle() }
        let prevSize=model.state.size
        _ = try? model.expandCanvasToFitPending(recordUndo:false)
        if model.state.size != prevSize {
            canvas.syncSize(); canvas.needsDisplay=true; rulersChanged()
        } else {
            model.notify(old.union(object.bounds))
        }
    }
    func rememberCurrentColor() { rememberColor(color) }
    private func rememberColor(_ color: RGBA) { if colorHistory.record(color) { refreshColorHistory() } }
    private func refreshColorHistory() {
        for view in historyRow.arrangedSubviews { historyRow.removeArrangedSubview(view); view.removeFromSuperview() }
        let label=NSTextField(labelWithString:"最近颜色"); label.font = .systemFont(ofSize:11); label.textColor = .secondaryLabelColor; historyRow.addArrangedSubview(label)
        for (index,color) in colorHistory.colors.enumerated() {
            let swatch=ColorSwatch(frame:.zero); swatch.color=color; swatch.tag=index; swatch.target=self; swatch.action=#selector(chooseRecentColor(_:)); swatch.isBordered=false
            let hex=String(format:"#%02X%02X%02X",Int(color.r*255),Int(color.g*255),Int(color.b*255))
            swatch.toolTip=hex; swatch.setAccessibilityLabel("最近颜色 \(hex)")
            swatch.widthAnchor.constraint(equalToConstant:20).isActive=true; swatch.heightAnchor.constraint(equalToConstant:20).isActive=true; historyRow.addArrangedSubview(swatch)
        }
    }
    @objc func chooseRecentColor(_ sender: NSButton) { guard colorHistory.colors.indices.contains(sender.tag) else { return }; foreground.color=colorHistory.colors[sender.tag].ns; settingsChanged(foreground) }
    func controlTextDidChange(_ obj: Notification) { if let field=obj.object as? NSTextField, field !== objectWidth && field !== objectHeight { settingsChanged(field) } }
    @objc func sampleColor() { NSColorSampler().show { [weak self] color in guard let color, let self else { return }; self.foreground.color=color; self.settingsChanged(self.foreground) } }
    @objc func chooseFont() { NSFontManager.shared.target=self; NSFontManager.shared.setSelectedFont(NSFont(name:fontName,size:fontSize) ?? .systemFont(ofSize:fontSize),isMultiple:false); NSFontManager.shared.orderFrontFontPanel(self) }
    @objc func changeFont(_ sender: NSFontManager) { let f=sender.convert(NSFont(name:fontName,size:fontSize) ?? .systemFont(ofSize:fontSize)); fontName=f.fontName; fontSizeField.doubleValue=f.pointSize; settingsChanged(sender) }
    @objc func confirmObject() { perform { try model.bake() }; window?.makeFirstResponder(canvas) }
    @objc func cancelObject() { canvas.dismissTextEditor(); model.cancel(); window?.makeFirstResponder(canvas) }
    private var activeTextEditor: NSTextView? {
        guard let text=window?.firstResponder as? NSTextView, text.isFieldEditor || text === canvas.textEditor else { return nil }
        return text
    }
    @objc func undo(_ sender: Any?) { if !busy { if let text=activeTextEditor { text.undoManager?.undo() } else { canvas.endTextEditing(); model.undo() } } }
    @objc func redo(_ sender: Any?) { if !busy { if let text=activeTextEditor { text.undoManager?.redo() } else { canvas.endTextEditing(); model.redo() } } }
    func handleShortcut(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), !event.modifierFlags.contains(.option), !event.modifierFlags.contains(.control) else { return false }
        if event.keyCode == 6 || event.charactersIgnoringModifiers?.lowercased() == "z" {
            if event.modifierFlags.contains(.shift) { redo(nil) } else { undo(nil) }; return true
        }
        if event.keyCode == 15 || event.charactersIgnoringModifiers?.lowercased() == "r" {
            if event.modifierFlags.contains(.shift) { freezeCrosshair() } else { toggleCrosshair() }; return true
        }
        return false
    }
    @objc func cropSelection() { perform { try model.crop() } }
    @objc func toggleCrosshair() { canvas.crosshair.toggle(); canvas.snapSpacingChanged(); updateCrosshairHint(); updateStatus() }
    @objc func freezeCrosshair() {
        canvas.trackingCrosshair.toggle()
        if !canvas.trackingCrosshair { canvas.frozenPoint=canvas.pointer }
        else { canvas.snapSpacingChanged() }
        crosshairOverlay.update(); updateCrosshairHint(); updateStatus()
    }
    @objc func toggleRulers() { topRuler.isHidden.toggle(); rightRuler.isHidden=topRuler.isHidden; rulerHeight?.constant=topRuler.isHidden ? 0:24; rulerWidth?.constant=topRuler.isHidden ? 0:46 }
    @objc func zoomIn() { scroll.setMagnification(min(64,canvas.zoom*1.5),centeredAt:canvas.pointer); canvas.needsDisplay=true; rulersChanged() }
    @objc func zoomOut() { scroll.setMagnification(max(0.05,canvas.zoom/1.5),centeredAt:canvas.pointer); canvas.needsDisplay=true; rulersChanged() }
    @objc func fitCanvas() { scroll.magnification=max(0.05,min(1,min(scroll.contentSize.width/model.state.size.width,scroll.contentSize.height/model.state.size.height))); scroll.contentView.scroll(to:.zero); canvas.needsDisplay=true; rulersChanged() }
    @objc func actualSize() { scroll.magnification=1; canvas.needsDisplay=true; rulersChanged() }

    @objc func addLayer() { perform { try model.addLayer() } }
    @objc func deleteLayer() { perform { try model.deleteLayers(selectedLayerIDs) } }
    @objc func duplicateLayer() { guard selectedLayerIDs.count == 1 else { return }; perform { try model.duplicateLayer() } }
    @objc func mergeLayer() { guard selectedLayerIDs.count == 1 else { return }; perform { try model.mergeDown() } }
    @objc func toggleVisible(_ sender: NSButton) { changeLayer(sender.tag,name:"图层显隐") { $0.visible.toggle() } }
    @objc func toggleLocked(_ sender: NSButton) { changeLayer(sender.tag,name:"图层锁定") { $0.locked.toggle() } }
    private func changeLayer(_ row: Int,name: String,_ body: (inout Layer)->Void) {
        perform {
            try model.bake(); let i=model.state.layers.count-1-row
            try model.transaction(name) { s in body(&s.layers[i]); s.layers[i].touch() }
        }
    }
    @objc func renameLayer() {
        guard selectedLayerIDs.count == 1 else { return }
        let alert=NSAlert(); alert.messageText="重命名图层"; alert.addButton(withTitle:"确定"); alert.addButton(withTitle:"取消")
        let input=NSTextField(string:model.state.layers[model.state.activeIndex].name); input.frame=CGRect(x:0,y:0,width:240,height:24); alert.accessoryView=input
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        perform { try model.transaction("重命名") { $0.layers[$0.activeIndex].name=input.stringValue; $0.layers[$0.activeIndex].touch() } }
    }
    @objc func layerBackgroundChanged() {
        guard !refreshing, selectedLayerIDs.count == 1 else { return }
        var remembered=RGBA(background.color); remembered.a=backgroundAlpha.doubleValue; rememberColor(remembered)
        perform { guard !model.state.layers[model.state.activeIndex].locked else { throw BoardError.invalid("请先解锁图层。") }; var color=RGBA(background.color); color.a=backgroundAlpha.doubleValue; try model.transaction("图层背景") { s in s.layers[s.activeIndex].background=color; s.layers[s.activeIndex].touch() } }
    }
    @objc func layerOpacityChanged() {
        guard !refreshing, selectedLayerIDs.count == 1 else { return }
        perform { guard !model.state.layers[model.state.activeIndex].locked else { throw BoardError.invalid("请先解锁图层。") }; try model.transaction("图层透明度") { s in s.layers[s.activeIndex].opacity=opacity.doubleValue; s.layers[s.activeIndex].touch() } }
    }

    @objc func copy(_ sender: Any?) { copyOrCut(cut:false,currentOnly:false) }
    @objc func cut(_ sender: Any?) { copyOrCut(cut:true,currentOnly:false) }
    @objc func copyCurrent(_ sender: Any?) { copyOrCut(cut:false,currentOnly:true) }
    @objc func cutCurrent(_ sender: Any?) { copyOrCut(cut:true,currentOnly:true) }
    private func copyOrCut(cut: Bool,currentOnly: Bool) {
        perform {
            canvas.syncPendingTextFromEditor()
            let pasteboard=self.pasteboard
            if model.selection == nil, let object=model.pending, object.tool == .text {
                let box=CopiedTextBox(text:object.text,fontName:object.fontName,fontSize:object.fontSize,color:object.color,frame:object.frame,lineWidth:object.lineWidth,cutouts:object.cutouts,customWidth:object.customWidth,rotation:object.rotation,flippedX:object.flippedX,flippedY:object.flippedY)
                let boxData=try JSONEncoder().encode(box)
                let pngData=object.text.isEmpty ? nil : try imageData(object.renderedImage())
                if cut { _=try model.cut(currentOnly:currentOnly) }
                pasteboard.clearContents()
                pasteboard.setData(boxData,forType:.boardText)
                if let pngData { pasteboard.setData(pngData,forType:.png) }
                if !box.text.isEmpty { pasteboard.setString(box.text,forType:.string) }
                storedTextBox=box; storedPasteOrigin=box.frame.origin; storedPasteWasCut=cut; storedPasteChange=pasteboard.changeCount
                return
            }
            let origin=(model.selection ?? model.pending?.bounds ?? model.state.rect).origin
            let image=try model.copyImage(currentOnly:currentOnly)
            let data=try imageData(image)
            if cut { _=try model.cut(currentOnly:currentOnly) }
            pasteboard.clearContents(); pasteboard.setData(data,forType:.png)
            storedTextBox=nil; storedPasteOrigin=origin; storedPasteWasCut=cut; storedPasteChange=pasteboard.changeCount
        }
    }
    @objc func paste(_ sender: Any?) {
        perform {
            let pasteboard=self.pasteboard
            let decodedBox=pasteboard.data(forType:.boardText).flatMap { try? JSONDecoder().decode(CopiedTextBox.self,from:$0) }
                ?? (storedPasteChange == pasteboard.changeCount ? storedTextBox : nil)
            if let box=decodedBox {
                let origin: CGPoint
                if let sel=model.selection?.origin {
                    origin=sel
                } else if storedPasteChange == pasteboard.changeCount, let saved=storedPasteOrigin {
                    if storedPasteWasCut {
                        storedPasteWasCut=false
                        origin=saved
                    } else {
                        let next=CGPoint(
                            x:min(max(0,saved.x+16),max(0,model.state.size.width-box.frame.width)),
                            y:min(max(0,saved.y+16),max(0,model.state.size.height-box.frame.height))
                        )
                        storedPasteOrigin=next
                        origin=next
                    }
                } else {
                    origin=model.state.rect.contains(canvas.pointer) ? canvas.pointer : .zero
                }
                try insertTextBox(box,layerID:model.state.activeID,at:origin)
                return
            }
            if let image=NSImage(pasteboard:pasteboard), let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) {
                let origin=model.selection?.origin ?? (storedPasteChange == pasteboard.changeCount ? storedPasteOrigin:nil) ?? (model.state.rect.contains(canvas.pointer) ? canvas.pointer:.zero)
                try insert(cg,layerID:model.state.activeID,at:origin,fromPaste:true)
                return
            }
            if let text=pasteboard.string(forType:.string), !text.isEmpty {
                let origin=model.selection?.origin ?? (model.state.rect.contains(canvas.pointer) ? canvas.pointer : .zero)
                var object=EditableObject(tool:.text,frame:CGRect(origin:origin,size:EditableObject.defaultTextSize(fontName:fontName,fontSize:fontSize)),color:color,lineWidth:lineWidth,text:text,fontName:fontName,fontSize:fontSize,layerID:model.state.activeID)
                object.fitText(maxWidth:model.state.size.width-origin.x)
                let box=CopiedTextBox(text:object.text,fontName:object.fontName,fontSize:object.fontSize,color:object.color,frame:object.frame,lineWidth:object.lineWidth,cutouts:[],customWidth:false)
                try insertTextBox(box,layerID:model.state.activeID,at:origin)
                return
            }
            throw BoardError.invalid("剪贴板中没有可粘贴的图片。")
        }
    }
    override func selectAll(_ sender: Any?) { model.selection=model.state.rect; model.notify() }
    private func insertTextBox(_ box: CopiedTextBox, layerID: UUID, at point: CGPoint) throws {
        _=try model.editable(layerID); try model.bake(); selectedLayerIDs=[layerID]; model.state.activeID=layerID
        model.selection=nil
        let shiftedCutouts=box.cutouts.map { $0.offsetBy(dx:point.x-box.frame.minX,dy:point.y-box.frame.minY) }
        var object=EditableObject(tool:.text,frame:CGRect(origin:point,size:box.frame.size),color:box.color,lineWidth:box.lineWidth,text:box.text,fontName:box.fontName,fontSize:box.fontSize,layerID:layerID,cutouts:shiftedCutouts,customWidth:box.customWidth,rotation:box.rotation,flippedX:box.flippedX,flippedY:box.flippedY)
        object.fitText(maxWidth:max(240,model.state.size.width-point.x))
        model.startObject(object)
        _ = try? model.expandCanvasToFitPending(recordUndo:false)
        canvas.syncSize()
        window?.makeFirstResponder(canvas)
    }
    func centerViewport(on point: CGPoint) {
        window?.contentView?.layoutSubtreeIfNeeded()
        canvas.syncSize()
        let clip=scroll.contentView
        let visibleSize=clip.bounds.size
        guard visibleSize.width > 0, visibleSize.height > 0 else { return }
        let targetOrigin=CGPoint(x:point.x-visibleSize.width/2,y:point.y-visibleSize.height/2)
        let constrained=clip.constrainBoundsRect(CGRect(origin:targetOrigin,size:visibleSize)).origin
        clip.scroll(to:constrained)
        scroll.reflectScrolledClipView(clip)
        rulersChanged()
    }
    private func insert(_ image: CGImage, layerID: UUID,at point: CGPoint,fromPaste: Bool = false) throws {
        _=try model.editable(layerID); try model.bake(); selectedLayerIDs=[layerID]; model.state.activeID=layerID
        let hadSelection = model.selection != nil
        model.selection=nil
        let imgW=CGFloat(image.width), imgH=CGFloat(image.height)
        var targetPoint=point
        let exceedsCanvas = imgW > model.state.size.width || imgH > model.state.size.height
        if fromPaste && exceedsCanvas {
            let expanded=CGSize(width:max(model.state.size.width,imgW+100),height:max(model.state.size.height,imgH+100))
            try model.resize(expanded)
            canvas.syncSize()
            if !hadSelection {
                targetPoint=CGPoint(x:floor((model.state.size.width-imgW)/2),y:floor((model.state.size.height-imgH)/2))
            }
        }
        model.startObject(EditableObject(tool:.select,frame:CGRect(origin:targetPoint,size:CGSize(width:imgW,height:imgH)),color:color,lineWidth:lineWidth,image:image,layerID:layerID))
        if fromPaste && exceedsCanvas {
            centerViewport(on:CGPoint(x:targetPoint.x+imgW/2,y:targetPoint.y+imgH/2))
        }
        window?.makeFirstResponder(canvas)
    }
    func receiveDrop(_ pasteboard: NSPasteboard,layerID: UUID,point: CGPoint) -> Bool {
        guard !busy else { return false }
        do {
            _=try model.editable(layerID)
            if let urls=pasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL], !urls.isEmpty {
                for url in urls { try insert(readImage(url),layerID:layerID,at:point) }; return true
            }
            if let image=NSImage(pasteboard:pasteboard), let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) { try insert(cg,layerID:layerID,at:point); return true }
            throw BoardError.invalid("拖入内容不是支持的图片。")
        } catch { show(error); return false }
    }
    @objc func importImage() {
        let panel=NSOpenPanel(); panel.allowedContentTypes=[.image]; panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK, let url=panel.url else { return }
        let alert=NSAlert(); alert.messageText="是否新建一层？"; alert.informativeText="图片添加后可以移动和调整尺寸。"; alert.addButton(withTitle:"并入当前层"); alert.addButton(withTitle:"新建一层"); alert.addButton(withTitle:"取消")
        let answer=alert.runModal(); guard answer != .alertThirdButtonReturn else { return }
        perform { let image=try readImage(url); if answer == .alertSecondButtonReturn { try model.addLayer() }; try insert(image,layerID:model.state.activeID,at:.zero) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentMenu { rebuildRecentMenu() }
    }
    func rebuildRecentMenu() {
        recentMenu.removeAllItems()
        if recentHistory.urls.isEmpty {
            let empty=NSMenuItem(title:"无最近打开的文件",action:nil,keyEquivalent:"")
            empty.isEnabled=false
            recentMenu.addItem(empty)
        } else {
            var counts: [String:Int]=[:]
            for url in recentHistory.urls { counts[url.lastPathComponent,default:0] += 1 }
            for url in recentHistory.urls {
                let name=url.lastPathComponent
                let parent=url.deletingLastPathComponent().lastPathComponent
                let title=(counts[name] ?? 0) > 1 && !parent.isEmpty ? "\(name) — \(parent)" : name
                let item=NSMenuItem(title:title,action:#selector(openRecentMenuItem(_:)),keyEquivalent:"")
                item.target=self
                item.representedObject=url
                item.toolTip=url.path
                let icon: NSImage
                if FileManager.default.fileExists(atPath:url.path) {
                    icon=NSWorkspace.shared.icon(forFile:url.path)
                } else {
                    icon=NSWorkspace.shared.icon(for:url.pathExtension.lowercased() == "sboard" ? .simpleBoard : .data)
                }
                icon.size=CGSize(width:16,height:16)
                item.image=icon
                recentMenu.addItem(item)
            }
        }
        recentMenu.addItem(.separator())
        let clear=NSMenuItem(title:"清除最近打开记录",action:#selector(clearRecentDocuments(_:)),keyEquivalent:"")
        clear.target=self
        recentMenu.addItem(clear)
    }
    func recordRecentFile(_ url: URL) {
        let normalized=url.standardizedFileURL
        recentHistory.record(normalized)
        rebuildRecentMenu()
        if syncSystemRecents {
            NSDocumentController.shared.noteNewRecentDocumentURL(normalized)
        }
    }
    @discardableResult
    func removeRecentFile(_ url: URL) -> Bool {
        let changed=recentHistory.remove(url)
        rebuildRecentMenu()
        if changed && syncSystemRecents {
            resyncSystemRecents()
        }
        return changed
    }
    private func resyncSystemRecents() {
        NSDocumentController.shared.clearRecentDocuments(nil)
        for url in recentHistory.urls.reversed() where FileManager.default.fileExists(atPath:url.path) {
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        }
    }
    @objc func clearRecentDocuments(_ sender: Any?) {
        recentHistory.clear()
        rebuildRecentMenu()
        if syncSystemRecents {
            NSDocumentController.shared.clearRecentDocuments(nil)
        }
    }
    @objc func openRecentMenuItem(_ sender: NSMenuItem) {
        guard let url=sender.representedObject as? URL else { return }
        openRecent(url)
    }
    func openRecent(_ url: URL) {
        open(url,fromRecent:true)
    }
    private func presentMissingRecentFileAlert(url: URL, message: String) {
        status.stringValue=message
        if let missingRecentFileHandler {
            missingRecentFileHandler(url,message)
            return
        }
        let alert=NSAlert()
        alert.alertStyle = .warning
        alert.messageText="文件不存在"
        alert.informativeText=message
        alert.addButton(withTitle:"好")
        if let window {
            if !window.isVisible { window.makeKeyAndOrderFront(nil) }
            alert.beginSheetModal(for:window)
        } else {
            alert.runModal()
        }
    }

    @objc func newDocument() {
        guard allowDiscard(afterSaving:{ [weak self] in self?.newDocument() }) else { return }
        projectURL=nil; thumbnailCache=[:]; model.reset(); scroll.magnification=1
    }
    @objc func openDocument() {
        let panel=NSOpenPanel(); panel.allowedContentTypes=[.simpleBoard,.image]; panel.treatsFilePackagesAsDirectories=false
        if panel.runModal() == .OK, let url=panel.url { open(url) }
    }
    func open(_ url: URL, fromRecent: Bool = false) {
        guard !busy else { return }
        let targetURL=url.standardizedFileURL
        guard FileManager.default.fileExists(atPath:targetURL.path) else {
            let removed=removeRecentFile(targetURL)
            let message=(fromRecent || removed)
                ? "找不到文件“\(targetURL.lastPathComponent)”，已从最近打开记录中删除。"
                : "找不到文件“\(targetURL.lastPathComponent)”。"
            presentMissingRecentFileAlert(url:targetURL,message:message)
            return
        }
        guard allowDiscard(afterSaving:{ [weak self] in self?.open(targetURL,fromRecent:fromRecent) }) else { return }
        busy=true; updateStatus()
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result=Result { () -> (BoardState,URL?) in
                if targetURL.pathExtension.lowercased() == "sboard" { return (try ProjectFile.load(targetURL),targetURL) }
                let image=try readImage(targetURL); var state=BoardState(); state.size=CGSize(width:image.width,height:image.height)
                let object=EditableObject(tool:.select,frame:state.rect,color:.black,lineWidth:1,image:image,layerID:state.activeID)
                try state.layers[0].raster.edit(in:state.rect,canvas:state.size) { object.draw(on:$0) }
                return (state,nil)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }; self.busy=false
                switch result {
                case .success(let value):
                    self.projectURL=value.1; self.thumbnailCache=[:]
                    self.recordRecentFile(targetURL)
                    self.model.reset(to:value.0); self.fitCanvas()
                case .failure(let error): self.show(error)
                }
                self.updateStatus()
            }
        }
    }
    @objc func saveDocument() { save(as:false) }
    @objc func saveAs() { save(as:true) }
    private func save(as saveAs: Bool,completion: (() -> Void)? = nil) {
        guard !busy else { return }
        do { try model.bake() } catch { show(error); return }
        var target=projectURL
        if saveAs || target == nil {
            let panel=NSSavePanel(); panel.allowedContentTypes=[.simpleBoard]; panel.nameFieldStringValue=projectURL?.lastPathComponent ?? "未命名.sboard"; panel.canCreateDirectories=true
            guard panel.runModal() == .OK, let url=panel.url else { return }; target=url
        }
        guard let target else { return }
        busy=true; updateStatus(); let snapshot=model.state
        window?.contentView?.isHidden=false
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result=Result { try ProjectFile.save(snapshot,to:target) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }; self.busy=false
                switch result {
                case .success:
                    self.projectURL=target; self.model.dirty=false
                    self.recordRecentFile(target)
                    self.refresh(nil); completion?()
                case .failure(let error): self.show(error)
                }
                self.updateStatus()
            }
        }
    }
    @objc func exportPNG() { export(type:.png) }
    @objc func exportJPEG() { export(type:.jpeg) }
    private func export(type: UTType) {
        guard !busy else { return }
        canvas.syncPendingTextFromEditor()
        let panel=NSSavePanel(); panel.allowedContentTypes=[type]; panel.nameFieldStringValue="画板.\(type.preferredFilenameExtension ?? "png")"
        guard panel.runModal() == .OK, let target=panel.url else { return }
        let snapshot=model.state, pending=model.pending; busy=true; updateStatus()
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result=Result { try imageData(snapshot.composite(pending:pending,white:type == .jpeg),type:type).write(to:target,options:.atomic) }
            DispatchQueue.main.async { [weak self] in self?.busy=false; self?.updateStatus(); if case .failure(let error)=result { self?.show(error) } }
        }
    }
    private func allowDiscard(afterSaving: (() -> Void)? = nil) -> Bool {
        guard !busy else { return false }
        canvas.syncPendingTextFromEditor()
        guard hasUnsavedChanges else { return true }
        if let confirmDiscardPrompt { return confirmDiscardPrompt { [weak self] in self?.save(as:false,completion:afterSaving) } }
        let alert=NSAlert(); alert.messageText="保存当前画板的更改？"; alert.informativeText="尚未保存的图层和内容会丢失。"; alert.addButton(withTitle:"保存…"); alert.addButton(withTitle:"取消"); alert.addButton(withTitle:"不保存")
        switch alert.runModal() {
        case .alertThirdButtonReturn: return true
        case .alertFirstButtonReturn: save(as:false,completion:afterSaving); return false
        default: return false
        }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let shouldClose=allowDiscard(afterSaving:{ sender.performClose(nil) })
        if shouldClose {
            canvas.dismissTextEditor()
            model.pending=nil
            model.dirty=false
            sender.isDocumentEdited=false
        }
        return shouldClose
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if busy { return false }
        switch menuItem.action {
        case #selector(duplicateLayer), #selector(mergeLayer), #selector(renameLayer): return selectedLayerIDs.count == 1
        case #selector(undo(_:)):
            if let text=activeTextEditor { menuItem.title="撤销"; return text.undoManager?.canUndo ?? false }
            menuItem.title=model.pending != nil ? "撤销当前对象":"撤销\(model.undoStack.last.map { " \($0.name)" } ?? "")"; return model.pending != nil || !model.undoStack.isEmpty
        case #selector(redo(_:)):
            if let text=activeTextEditor { return text.undoManager?.canRedo ?? false }
            return !model.redoStack.isEmpty
        case #selector(cropSelection): return model.selection != nil
        case #selector(clearRecentDocuments(_:)): return !recentHistory.urls.isEmpty
        default: return true
        }
    }
}
