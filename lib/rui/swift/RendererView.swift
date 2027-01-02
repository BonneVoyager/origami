import AppKit
import SwiftUI

public struct ReactiveRootView: View {
    public let store: ReactiveStore

    public init(store: ReactiveStore) {
        self.store = store
    }

    public var body: some View {
        if store.rootId != 0 {
            ReactiveNodeView(store: store, nodeId: store.rootId)
        } else {
            EmptyView()
        }
    }
}

private struct ReactiveNodeView: View {
    let store: ReactiveStore
    let nodeId: UInt64

    var body: some View {
        if let node = store.node(for: nodeId) {
            if store.boolValue(for: node, prop: .visible, default: true) {
                // A stack gives a bare Spacer only the space its other children
                // leave. Inside the style modifier it is an ordinary flexible
                // view and takes an equal share, squeezing the views beside it.
                if node.kind == .spacer {
                    content(for: node)
                } else {
                    content(for: node)
                        .modifier(NodeStyleModifier(store: store, node: node))
                }
            }
        }
    }

    @ViewBuilder
    private func content(for node: ReactiveNode) -> some View {
        switch node.kind {
        case .column:
            ColumnNodeView(store: store, node: node)
        case .row:
            RowNodeView(store: store, node: node)
        case .stack:
            StackNodeView(store: store, node: node)
        case .scroll:
            ScrollNodeView(store: store, node: node)
        case .divider:
            Divider()
        case .spacer:
            Spacer()
        case .text:
            TextNodeView(store: store, node: node)
        case .icon:
            IconNodeView(store: store, node: node)
        case .image:
            ImageNodeView(store: store, node: node)
        case .label:
            LabelNodeView(store: store, node: node)
        case .badge:
            BadgeNodeView(store: store, node: node)
        case .progress:
            ProgressNodeView(store: store, node: node)
        case .button:
            ButtonNodeView(store: store, node: node)
        case .link:
            LinkNodeView(store: store, node: node)
        case .textField:
            TextFieldNodeView(store: store, node: node)
        case .toggle:
            ToggleNodeView(store: store, node: node)
        case .slider:
            SliderNodeView(store: store, node: node)
        case .stepper:
            StepperNodeView(store: store, node: node)
        case .picker:
            PickerNodeView(store: store, node: node)
        case .pickerOption:
            EmptyView()
        case .contextMenu:
            ContextMenuNodeView(store: store, node: node)
        case .menuItem:
            MenuItemNodeView(store: store, node: node)
        case .ifNode:
            IfNodeView(store: store, node: node)
        case .forEach:
            ChildrenView(store: store, node: node)
        }
    }
}

private struct NodeStyleModifier: ViewModifier {
    let store: ReactiveStore
    let node: ReactiveNode

    func body(content: Content) -> some View {
        let padding = CGFloat(store.doubleValue(for: node, prop: .padding, default: 0))
        let paddingH = CGFloat(store.doubleValue(for: node, prop: .paddingH, default: 0))
        let paddingV = CGFloat(store.doubleValue(for: node, prop: .paddingV, default: 0))
        let background = store.colorValue(for: node, prop: .background)
        let cornerRadius = CGFloat(store.doubleValue(for: node, prop: .cornerRadius, default: 0))
        let borderColor = store.colorValue(for: node, prop: .borderColor)
        let borderWidth = CGFloat(store.doubleValue(for: node, prop: .borderWidth, default: 1))
        let clipCircle = store.boolValue(for: node, prop: .clipCircle, default: false)
        let contentShapeRect = store.boolValue(for: node, prop: .contentShapeRect, default: false)
        let scale = CGFloat(store.doubleValue(for: node, prop: .scale, default: 1))
        let opacity = store.doubleValue(for: node, prop: .opacity, default: 1)
        let animated = store.boolValue(for: node, prop: .animated, default: false)
        let tooltip = store.stringValue(for: node, prop: .tooltip)
        let a11yLabel = store.stringValue(for: node, prop: .accessibilityLabel)
        let trackHover = node.hasProp(.hovered) || node.actions[.hover] != nil

        let width = resolveDimension(store.optionalDouble(for: node, prop: .width))
        let height = resolveDimension(store.optionalDouble(for: node, prop: .height))
        let minWidth = resolveDimension(store.optionalDouble(for: node, prop: .minWidth))
        let maxWidth = resolveDimension(store.optionalDouble(for: node, prop: .maxWidth))
        let minHeight = resolveDimension(store.optionalDouble(for: node, prop: .minHeight))
        let maxHeight = resolveDimension(store.optionalDouble(for: node, prop: .maxHeight))
        let frameAlign = resolveBoxAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.center.rawValue))

        let insets = EdgeInsets(
            top: padding + paddingV,
            leading: padding + paddingH,
            bottom: padding + paddingV,
            trailing: padding + paddingH
        )
        let padded = content.padding(insets)
        let sized = applyFrame(
            padded,
            width: width,
            height: height,
            minWidth: minWidth,
            maxWidth: maxWidth,
            minHeight: minHeight,
            maxHeight: maxHeight,
            alignment: node.hasProp(.alignment) ? frameAlign : .center
        )
        let decorated = sized
            .background {
                if let background, !background.isClear {
                    if clipCircle {
                        Circle().fill(background.resolved)
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(background.resolved)
                    }
                }
            }
            .overlay {
                if let borderColor, !borderColor.isClear {
                    if clipCircle {
                        Circle().strokeBorder(borderColor.resolved, lineWidth: borderWidth)
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(borderColor.resolved, lineWidth: borderWidth)
                    }
                }
            }
        let clipped = applyClipAndHitShape(decorated, clipCircle: clipCircle, contentShapeRect: contentShapeRect)
            .scaleEffect(scale)
            .opacity(opacity)
        let animatedView = applyAnimation(clipped, enabled: animated, background: background, scale: scale, opacity: opacity)
        let hoveredView = applyHover(animatedView, enabled: trackHover)

        if !tooltip.isEmpty && !a11yLabel.isEmpty {
            hoveredView.help(tooltip).accessibilityLabel(a11yLabel)
        } else if !tooltip.isEmpty {
            hoveredView.help(tooltip)
        } else if !a11yLabel.isEmpty {
            hoveredView.accessibilityLabel(a11yLabel)
        } else {
            hoveredView
        }
    }

    @ViewBuilder
    private func applyFrame<V: View>(
        _ view: V,
        width: CGFloat?,
        height: CGFloat?,
        minWidth: CGFloat?,
        maxWidth: CGFloat?,
        minHeight: CGFloat?,
        maxHeight: CGFloat?,
        alignment: Alignment
    ) -> some View {
        let flexApplied = (minWidth != nil || maxWidth != nil || minHeight != nil || maxHeight != nil)
        if flexApplied && (width != nil || height != nil) {
            view
                .frame(minWidth: minWidth, maxWidth: maxWidth, minHeight: minHeight, maxHeight: maxHeight, alignment: alignment)
                .frame(width: width, height: height, alignment: alignment)
        } else if width != nil || height != nil {
            view.frame(width: width, height: height, alignment: alignment)
        } else if flexApplied {
            view.frame(minWidth: minWidth, maxWidth: maxWidth, minHeight: minHeight, maxHeight: maxHeight, alignment: alignment)
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyClipAndHitShape<V: View>(_ view: V, clipCircle: Bool, contentShapeRect: Bool) -> some View {
        if clipCircle && contentShapeRect {
            view.clipShape(Circle()).contentShape(Circle())
        } else if clipCircle {
            view.clipShape(Circle())
        } else if contentShapeRect {
            view.contentShape(Rectangle())
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyAnimation<V: View>(_ view: V, enabled: Bool, background: ReactiveColor?, scale: CGFloat, opacity: Double) -> some View {
        if enabled {
            view
                .animation(.snappy(duration: 0.16), value: background)
                .animation(.snappy(duration: 0.16), value: scale)
                .animation(.snappy(duration: 0.16), value: opacity)
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyHover<V: View>(_ view: V, enabled: Bool) -> some View {
        if enabled {
            view.onHover { inside in
                store.set(node, .hovered, .bool(inside))
                if let actionId = node.actions[.hover], actionId != 0 {
                    store.dispatch(actionId, payload: [inside ? 1 : 0])
                }
            }
        } else {
            view
        }
    }
}

private struct ColumnNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 0))
        let alignment = resolveHorizontalAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.leading.rawValue))
        VStack(alignment: alignment, spacing: spacing) {
            ChildrenView(store: store, node: node)
        }
    }
}

private struct RowNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 0))
        let alignment = resolveVerticalAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.center.rawValue))
        HStack(alignment: alignment, spacing: spacing) {
            ChildrenView(store: store, node: node)
        }
    }
}

private struct StackNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let alignment = resolveBoxAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.center.rawValue))
        ZStack(alignment: alignment) {
            ChildrenView(store: store, node: node)
        }
    }
}

private struct ScrollNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let axis = ReactiveAxis(rawValue: store.intValue(for: node, prop: .axis, default: ReactiveAxis.vertical.rawValue)) ?? .vertical
        let showsIndicators = store.boolValue(for: node, prop: .showsIndicators, default: true)
        let slim = store.intValue(for: node, prop: .style, default: ReactiveControlStyle.automatic.rawValue) == ReactiveControlStyle.plain.rawValue
        let axes: Axis.Set = switch axis {
        case .vertical: .vertical
        case .horizontal: .horizontal
        case .both: [.vertical, .horizontal]
        }
        ScrollViewReader { proxy in
            ScrollView(axes, showsIndicators: showsIndicators && !slim) {
                if axis == .horizontal {
                    HStack(alignment: .center, spacing: 0) {
                        ChildrenView(store: store, node: node)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ChildrenView(store: store, node: node)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .modifier(ScrollEdges(
                node: node,
                fade: CGFloat(store.doubleValue(for: node, prop: .edgeFade, default: 0)),
                thumbs: slim && showsIndicators,
                axes: axes
            ))
            .onChange(of: node.revealCount) {
                proxy.scrollTo(node.revealTarget)
            }
            .onAppear {
                if node.revealCount != 0 { proxy.scrollTo(node.revealTarget) }
            }
        }
    }
}

/// What a scroll view draws at its edges, from how far its content reaches past
/// each one: a fade where the content continues, and slim thumbs in place of
/// the system scrollers.
private struct ScrollEdges: ViewModifier {
    let node: ReactiveNode
    let fade: CGFloat
    let thumbs: Bool
    let axes: Axis.Set

    func body(content: Content) -> some View {
        if fade > 0 || thumbs {
            faded(content.onScrollGeometryChange(for: ReactiveOverflow.self) { geometry in
                let visible = geometry.visibleRect
                return ReactiveOverflow(
                    top: max(0, visible.minY),
                    leading: max(0, visible.minX),
                    bottom: max(0, geometry.contentSize.height - visible.maxY),
                    trailing: max(0, geometry.contentSize.width - visible.maxX)
                )
            } action: { _, new in
                node.overflow = new
            })
            .overlay {
                if thumbs { SlimThumbs(node: node, axes: axes) }
            }
        } else {
            content
        }
    }

    /// The fade grows with the content hidden beyond an edge, up to `fade`, so
    /// content resting against an edge stays fully visible.
    @ViewBuilder
    private func faded(_ view: some View) -> some View {
        if fade > 0 {
            view.mask { EdgeFadeMask(node: node, length: fade, axes: axes) }
        } else {
            view
        }
    }
}

/// A 3-point thumb 2 points inside each scrolling edge. It only shows where the
/// content is and takes no clicks, so it fits in a margin the system scroller would overflow.
private struct SlimThumbs: View {
    let node: ReactiveNode
    let axes: Axis.Set

    var body: some View {
        let overflow = node.overflow
        GeometryReader { geometry in
            let size = geometry.size
            if axes.contains(.vertical), let span = span(size.height, overflow.top, overflow.bottom) {
                Capsule().fill(ReactiveColor.system(.primary).resolved.opacity(0.25))
                    .frame(width: 3, height: span.length)
                    .offset(x: size.width - 5, y: span.offset)
            }
            if axes.contains(.horizontal), let span = span(size.width, overflow.leading, overflow.trailing) {
                Capsule().fill(ReactiveColor.system(.primary).resolved.opacity(0.25))
                    .frame(width: span.length, height: 3)
                    .offset(x: span.offset, y: size.height - 5)
            }
        }
        .allowsHitTesting(false)
    }

    private func span(_ visible: CGFloat, _ before: Double, _ after: Double) -> (offset: CGFloat, length: CGFloat)? {
        let hidden = CGFloat(before + after)
        guard hidden >= 1, visible > 0 else { return nil }
        let length = max(18, visible * visible / (visible + hidden))
        return ((visible - length) * CGFloat(before) / hidden, length)
    }
}

/// Its own view, so that scrolling redraws the mask and not the content.
private struct EdgeFadeMask: View {
    let node: ReactiveNode
    let length: CGFloat
    let axes: Axis.Set

    var body: some View {
        let overflow = node.overflow
        let vertical = axes.contains(.vertical)
        let horizontal = axes.contains(.horizontal)
        fade(.vertical, vertical ? overflow.top : 0, vertical ? overflow.bottom : 0)
            .mask { fade(.horizontal, horizontal ? overflow.leading : 0, horizontal ? overflow.trailing : 0) }
    }

    private func fade(_ axis: Axis, _ start: Double, _ end: Double) -> some View {
        // A smoothstep curve hides where the fade begins and ends.
        let stops = (0...4).map { step in
            let t = Double(step) / 4
            return Gradient.Stop(color: .black.opacity(t * t * (3 - 2 * t)), location: t)
        }
        let (from, to): (UnitPoint, UnitPoint) = axis == .vertical ? (.top, .bottom) : (.leading, .trailing)
        let layout = axis == .vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let first = min(length, CGFloat(start))
        let last = min(length, CGFloat(end))
        return layout {
            LinearGradient(stops: stops, startPoint: from, endPoint: to)
                .frame(width: axis == .horizontal ? first : nil, height: axis == .vertical ? first : nil)
            Color.black
            LinearGradient(stops: stops, startPoint: to, endPoint: from)
                .frame(width: axis == .horizontal ? last : nil, height: axis == .vertical ? last : nil)
        }
    }
}

private struct TextNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let text = store.stringValue(for: node, prop: .text)
        let size = CGFloat(store.doubleValue(for: node, prop: .size, default: 13))
        let weight = resolveFontWeight(store.intValue(for: node, prop: .weight, default: ReactiveFontWeight.regular.rawValue))
        let color = (store.colorValue(for: node, prop: .color) ?? .system(.primary)).resolved
        let monospaced = store.boolValue(for: node, prop: .monospaced, default: false)
        let selectable = store.boolValue(for: node, prop: .selectable, default: false)
        let lineLimit = store.optionalInt(for: node, prop: .lineLimit).map { Int($0) }
        let truncatesHead = store.boolValue(for: node, prop: .truncatesHead, default: false)
        let alignment = resolveTextAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.leading.rawValue))

        let styled = Text(text)
            .font(.system(size: size, weight: weight, design: monospaced ? .monospaced : .default))
            .foregroundStyle(color)
            .multilineTextAlignment(alignment)
            .lineLimit(lineLimit)
            .truncationMode(truncatesHead ? .head : .tail)

        if selectable {
            styled.textSelection(.enabled)
        } else {
            styled
        }
    }
}

private struct IconNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let symbol = store.stringValue(for: node, prop: .icon)
        let size = CGFloat(store.doubleValue(for: node, prop: .size, default: 16))
        let weight = resolveFontWeight(store.intValue(for: node, prop: .weight, default: ReactiveFontWeight.regular.rawValue))
        let color = (store.colorValue(for: node, prop: .color) ?? .system(.primary)).resolved
        Image(systemName: symbol)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
    }
}

private struct ImageNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let data = store.bytesValue(for: node, prop: .bytes)
        let fallbackSymbol = store.stringValue(for: node, prop: .icon)
        let size = CGFloat(store.doubleValue(for: node, prop: .size, default: 16))
        let weight = resolveFontWeight(store.intValue(for: node, prop: .weight, default: ReactiveFontWeight.regular.rawValue))
        let color = (store.colorValue(for: node, prop: .color) ?? .system(.primary)).resolved

        if !data.isEmpty, let nsImage = NSImage(data: data) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else if !fallbackSymbol.isEmpty {
            Image(systemName: fallbackSymbol)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }
}

private struct LabelNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let text = store.stringValue(for: node, prop: .text)
        let symbol = store.stringValue(for: node, prop: .icon)
        let size = CGFloat(store.doubleValue(for: node, prop: .size, default: 13))
        let weight = resolveFontWeight(store.intValue(for: node, prop: .weight, default: ReactiveFontWeight.regular.rawValue))
        let color = (store.colorValue(for: node, prop: .color) ?? .system(.primary)).resolved
        Label(text, systemImage: symbol)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
    }
}

private struct BadgeNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let text = store.stringValue(for: node, prop: .text)
        let color = (store.colorValue(for: node, prop: .color) ?? .system(.accent)).resolved
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

private struct RingSpinnerView: View {
    let indeterminate: Bool
    let fraction: Double
    let color: Color

    var body: some View {
        let live = indeterminate && (NSApp?.isActive == true) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if live {
            TimelineView(.animation) { context in
                let angle = (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9) * 360.0 - 90.0
                ZStack {
                    Circle()
                        .stroke(ReactiveColor.system(.primary).resolved.opacity(0.16), lineWidth: 1.5)
                    Circle()
                        .trim(from: 0, to: 0.72)
                        .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .rotationEffect(.degrees(angle))
                }
                .padding(0.75)
            }
        } else {
            ZStack {
                Circle()
                    .stroke(ReactiveColor.system(.primary).resolved.opacity(0.16), lineWidth: 1.5)
                Circle()
                    .trim(from: 0, to: indeterminate ? 0.72 : CGFloat(fraction))
                    .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(0.75)
        }
    }
}

private struct ProgressNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let indeterminate = store.boolValue(for: node, prop: .indeterminate, default: false)
        let fraction = max(0, min(1, store.doubleValue(for: node, prop: .fraction, default: 0)))
        let text = store.stringValue(for: node, prop: .text)
        let style = ReactiveControlStyle(rawValue: store.intValue(for: node, prop: .style, default: ReactiveControlStyle.automatic.rawValue)) ?? .automatic
        let ringColor = (store.colorValue(for: node, prop: .color) ?? .system(.accent)).resolved

        if style == .ring {
            RingSpinnerView(indeterminate: indeterminate, fraction: fraction, color: ringColor)
        } else {
            applyProgressStyle(style) {
                if indeterminate {
                    if text.isEmpty {
                        ProgressView()
                    } else {
                        ProgressView(text)
                    }
                } else {
                    if text.isEmpty {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView(text, value: fraction)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func applyProgressStyle<V: View>(_ style: ReactiveControlStyle, @ViewBuilder content: () -> V) -> some View {
        if style == .circular {
            content().progressViewStyle(.circular)
        } else {
            content().progressViewStyle(.linear)
        }
    }
}

private struct ButtonNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let title = store.stringValue(for: node, prop: .text)
        let icon = store.stringValue(for: node, prop: .icon)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let color = store.colorValue(for: node, prop: .color) ?? .system(.primary)
        let style = ReactiveControlStyle(rawValue: store.intValue(for: node, prop: .style, default: ReactiveControlStyle.automatic.rawValue)) ?? .automatic
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 0))
        let actionId = node.actions[.click] ?? 0
        let role: ButtonRole? = (color == .system(.destructive)) ? .destructive : nil

        let button = Button(role: role) {
            store.dispatch(actionId)
        } label: {
            if !node.children.isEmpty {
                HStack(alignment: .center, spacing: spacing) {
                    ChildrenView(store: store, node: node)
                }
                .contentShape(Rectangle())
            } else if !icon.isEmpty && !title.isEmpty {
                Label(title, systemImage: icon)
            } else if !icon.isEmpty {
                Image(systemName: icon)
                    .foregroundStyle(color.resolved)
            } else {
                Text(title)
            }
        }
        .disabled(!enabled)
        .tint(color == .system(.accent) ? .accentColor : nil)

        applyButtonStyle(button, style: style)
    }

    @ViewBuilder
    private func applyButtonStyle<V: View>(_ view: V, style: ReactiveControlStyle) -> some View {
        switch style {
        case .prominent:
            view.buttonStyle(.borderedProminent)
        case .bordered:
            view.buttonStyle(.bordered)
        case .plain:
            view.buttonStyle(.plain)
        default:
            view
        }
    }
}

private struct LinkNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let text = store.stringValue(for: node, prop: .text)
        let urlString = store.stringValue(for: node, prop: .url)
        let actionId = node.actions[.click] ?? 0

        if actionId != 0 {
            Button(text) {
                store.dispatch(actionId)
            }
            .buttonStyle(.link)
        } else if let url = URL(string: urlString) {
            Link(text.isEmpty ? urlString : text, destination: url)
        } else {
            Text(text).foregroundStyle(.tint)
        }
    }
}

private struct TextFieldNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let placeholder = store.stringValue(for: node, prop: .placeholder)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let submitAction = node.actions[.submit] ?? 0
        let binding = Binding<String>(
            get: { store.stringValue(for: node, prop: .text) },
            set: { store.set(node, .text, .string($0)) }
        )

        TextField(placeholder, text: binding)
            .textFieldStyle(.roundedBorder)
            .disabled(!enabled)
            .onSubmit {
                if submitAction != 0 {
                    store.dispatch(submitAction)
                }
            }
    }
}

private struct ToggleNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let label = store.stringValue(for: node, prop: .text)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let style = ReactiveControlStyle(rawValue: store.intValue(for: node, prop: .style, default: ReactiveControlStyle.automatic.rawValue)) ?? .automatic
        let binding = Binding<Bool>(
            get: { store.boolValue(for: node, prop: .checked) },
            set: { store.set(node, .checked, .bool($0)) }
        )

        let toggle = Toggle(label, isOn: binding).disabled(!enabled)
        switch style {
        case .switchStyle:
            toggle.toggleStyle(.switch)
        case .checkbox:
            toggle.toggleStyle(.checkbox)
        default:
            toggle
        }
    }
}

private struct SliderNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let minVal = store.doubleValue(for: node, prop: .min, default: 0)
        let maxVal = max(minVal + 0.0001, store.doubleValue(for: node, prop: .max, default: 1))
        let step = store.doubleValue(for: node, prop: .step, default: 0)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let binding = Binding<Double>(
            get: { store.doubleValue(for: node, prop: .value, default: minVal) },
            set: { store.set(node, .value, .double($0)) }
        )

        if step > 0 {
            Slider(value: binding, in: minVal...maxVal, step: step).disabled(!enabled)
        } else {
            Slider(value: binding, in: minVal...maxVal).disabled(!enabled)
        }
    }
}

private struct StepperNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let label = store.stringValue(for: node, prop: .text)
        let minVal = store.doubleValue(for: node, prop: .min, default: -.greatestFiniteMagnitude)
        let maxVal = max(minVal, store.doubleValue(for: node, prop: .max, default: .greatestFiniteMagnitude))
        let step = store.doubleValue(for: node, prop: .step, default: 1)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let binding = Binding<Double>(
            get: { store.doubleValue(for: node, prop: .value, default: minVal) },
            set: { store.set(node, .value, .double($0)) }
        )

        Stepper(label, value: binding, in: minVal...maxVal, step: step)
            .disabled(!enabled)
    }
}

private struct PickerNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let label = store.stringValue(for: node, prop: .text)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let style = ReactiveControlStyle(rawValue: store.intValue(for: node, prop: .style, default: ReactiveControlStyle.automatic.rawValue)) ?? .automatic
        let binding = Binding<Int64>(
            get: { store.intValue(for: node, prop: .selection, default: 0) },
            set: { store.set(node, .selection, .int64($0)) }
        )

        let picker = Picker(label, selection: binding) {
            ForEach(node.children, id: \.self) { optionId in
                if let opt = store.node(for: optionId), opt.kind == .pickerOption {
                    let title = store.stringValue(for: opt, prop: .text)
                    let icon = store.stringValue(for: opt, prop: .icon)
                    let tagVal = store.intValue(for: opt, prop: .tag, default: 0)
                    if icon.isEmpty {
                        Text(title).tag(tagVal)
                    } else {
                        Label(title, systemImage: icon).tag(tagVal)
                    }
                }
            }
        }
        .disabled(!enabled)

        switch style {
        case .segmented:
            picker.pickerStyle(.segmented)
        case .plain:
            picker.pickerStyle(.radioGroup)
        default:
            picker.pickerStyle(.menu)
        }
    }
}

private struct ContextMenuNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        if node.thenBranch != 0 {
            ReactiveNodeView(store: store, nodeId: node.thenBranch)
                .contextMenu {
                    ForEach(node.children, id: \.self) { itemId in
                        if let item = store.node(for: itemId), store.boolValue(for: item, prop: .visible, default: true) {
                            if item.kind == .divider {
                                Divider()
                            } else if item.kind == .menuItem {
                                MenuItemNodeView(store: store, node: item)
                            }
                        }
                    }
                }
        }
    }
}

private struct MenuItemNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let title = store.stringValue(for: node, prop: .text)
        let icon = store.stringValue(for: node, prop: .icon)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let checked = store.boolValue(for: node, prop: .checked, default: false)
        let color = store.colorValue(for: node, prop: .color) ?? .system(.primary)
        let actionId = node.actions[.click] ?? 0
        let role: ButtonRole? = (color == .system(.destructive)) ? .destructive : nil
        let effectiveIcon = checked ? "checkmark" : icon

        Button(role: role) {
            store.dispatch(actionId)
        } label: {
            if !effectiveIcon.isEmpty {
                Label(title, systemImage: effectiveIcon)
            } else {
                Text(title)
            }
        }
        .disabled(!enabled)
    }
}

private struct IfNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        if store.boolValue(for: node, prop: .condition, default: false) {
            if node.thenBranch != 0 {
                ReactiveNodeView(store: store, nodeId: node.thenBranch)
            }
        } else {
            if node.elseBranch != 0 {
                ReactiveNodeView(store: store, nodeId: node.elseBranch)
            }
        }
    }
}

private struct ChildrenView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        ForEach(node.children, id: \.self) { childId in
            ReactiveNodeView(store: store, nodeId: childId)
        }
    }
}

private func resolveDimension(_ raw: Double?) -> CGFloat? {
    raw.map { CGFloat($0) }
}

private func resolveHorizontalAlignment(_ raw: Int64) -> HorizontalAlignment {
    switch ReactiveAlignment(rawValue: raw) ?? .leading {
    case .center: return .center
    case .trailing: return .trailing
    case .leading: return .leading
    }
}

private func resolveVerticalAlignment(_ raw: Int64) -> VerticalAlignment {
    switch ReactiveAlignment(rawValue: raw) ?? .center {
    case .leading: return .top
    case .trailing: return .bottom
    case .center: return .center
    }
}

private func resolveBoxAlignment(_ raw: Int64) -> Alignment {
    switch ReactiveAlignment(rawValue: raw) ?? .center {
    case .leading: return .leading
    case .trailing: return .trailing
    case .center: return .center
    }
}

private func resolveTextAlignment(_ raw: Int64) -> TextAlignment {
    switch ReactiveAlignment(rawValue: raw) ?? .leading {
    case .center: return .center
    case .trailing: return .trailing
    case .leading: return .leading
    }
}

private func resolveFontWeight(_ raw: Int64) -> Font.Weight {
    switch ReactiveFontWeight(rawValue: raw) ?? .regular {
    case .medium: return .medium
    case .semibold: return .semibold
    case .bold: return .bold
    case .regular: return .regular
    }
}

extension ReactiveColor {
    var isClear: Bool { light.alpha == 0 && dark.alpha == 0 }

    /// A colour that is the same in both appearances and not blended maps onto
    /// a SwiftUI colour; anything else is resolved by AppKit per appearance.
    var resolved: Color {
        if light == dark && light.mix == 0 {
            let base = light.base.color
            return light.alpha == 1 ? base : base.opacity(light.alpha)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            let tone = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            let base = tone.base.nsColor
            let blended = tone.mix == 0 ? base : base.blended(withFraction: tone.mix, of: tone.toward.nsColor) ?? base
            return tone.alpha == 1 ? blended : blended.withAlphaComponent(blended.alphaComponent * tone.alpha)
        })
    }
}

extension ReactiveColor.Base {
    var color: Color {
        switch system {
        case .custom: Color(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
        // AppKit's label colours, not SwiftUI's `.primary`/`.secondary`: on glass AppKit
        // blends them with what is behind (vibrancy), as it does for its own labels.
        // SwiftUI's are fixed black and grey there, harsh and washed out in light mode.
        case .primary, .secondary: Color(nsColor: nsColor)
        case .accent: .accentColor
        case .destructive: .red
        case .success: .green
        case .warning: .orange
        case .window: Color(nsColor: .windowBackgroundColor)
        case .control: Color(nsColor: .controlBackgroundColor)
        }
    }

    var nsColor: NSColor {
        switch system {
        case .custom: NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
        case .primary: .labelColor
        case .secondary: .secondaryLabelColor
        case .accent: .controlAccentColor
        case .destructive: .systemRed
        case .success: .systemGreen
        case .warning: .systemOrange
        case .window: .windowBackgroundColor
        case .control: .controlBackgroundColor
        }
    }
}
