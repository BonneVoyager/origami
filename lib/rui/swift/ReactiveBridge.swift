import Foundation
import Observation

private let expectedProtocolVersion: UInt32 = 6

@_extern(c, "rui_protocol_version")
private func rui_protocol_version() -> UInt32

@_extern(c, "rui_take_updates")
private func rui_take_updates(_ rt: OpaquePointer, _ len: UnsafeMutablePointer<Int>) -> UnsafePointer<UInt8>

@_extern(c, "rui_set_commit_callback")
private func rui_set_commit_callback(_ rt: OpaquePointer, _ context: UnsafeMutableRawPointer?, _ call: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?)

@_extern(c, "rui_dispatch")
private func rui_dispatch(_ rt: OpaquePointer, _ action: UInt64, _ data: UnsafePointer<UInt8>?, _ len: Int)

@_extern(c, "rui_set_signal_bool")
private func rui_set_signal_bool(_ rt: OpaquePointer, _ signal: UInt64, _ value: Bool)

@_extern(c, "rui_set_signal_i64")
private func rui_set_signal_i64(_ rt: OpaquePointer, _ signal: UInt64, _ value: Int64)

@_extern(c, "rui_set_signal_f64")
private func rui_set_signal_f64(_ rt: OpaquePointer, _ signal: UInt64, _ value: Double)

@_extern(c, "rui_set_signal_string")
private func rui_set_signal_string(_ rt: OpaquePointer, _ signal: UInt64, _ data: UnsafePointer<UInt8>?, _ len: Int)

@_extern(c, "rui_set_signal_bytes")
private func rui_set_signal_bytes(_ rt: OpaquePointer, _ signal: UInt64, _ data: UnsafePointer<UInt8>?, _ len: Int)

// The RUI tests check these enums against src/protocol.zig.

enum ReactiveOp: UInt8, CaseIterable {
    case createSignal = 1
    case setSignal = 2
    case destroySignal = 3
    case createNode = 4
    case destroyNode = 5
    case setProp = 6
    case bindProp = 7
    case setAction = 8
    case insertChild = 9
    case removeChild = 10
    case setIfBranches = 11
    case setRoot = 12
    case reveal = 13
}

enum ReactiveValueType: UInt8, CaseIterable {
    case bool = 1
    case i64 = 2
    case f64 = 3
    case string = 4
    case bytes = 5
    case color = 6
}

public enum ReactiveNodeKind: UInt8, CaseIterable, Sendable {
    case column = 1
    case row = 2
    case stack = 3
    case scroll = 4
    case text = 5
    case icon = 6
    case label = 7
    case badge = 8
    case image = 9
    case progress = 10
    case divider = 11
    case spacer = 12
    case button = 13
    case link = 14
    case textField = 15
    case toggle = 16
    case slider = 17
    case stepper = 18
    case picker = 19
    case pickerOption = 20
    case contextMenu = 21
    case menuItem = 22
    case ifNode = 23
    case forEach = 24
}

public enum ReactiveProp: UInt8, CaseIterable, Hashable, Sendable {
    case text = 1
    case placeholder = 2
    case icon = 3
    case url = 4
    case tooltip = 5
    case accessibilityLabel = 6
    case bytes = 7
    case enabled = 8
    case checked = 9
    case condition = 10
    case visible = 11
    case monospaced = 12
    case selectable = 13
    case indeterminate = 14
    case showsIndicators = 15
    case hovered = 16
    case clipCircle = 17
    case animated = 18
    case contentShapeRect = 19
    case spacing = 20
    case padding = 21
    case paddingH = 22
    case paddingV = 23
    case size = 24
    case fraction = 25
    case value = 26
    case min = 27
    case max = 28
    case step = 29
    case cornerRadius = 30
    case borderWidth = 31
    case opacity = 32
    case scale = 33
    case width = 34
    case height = 35
    case minWidth = 36
    case maxWidth = 37
    case minHeight = 38
    case maxHeight = 39
    case lineLimit = 40
    case tag = 41
    case selection = 42
    case alignment = 43
    case weight = 44
    case axis = 45
    case style = 46
    case color = 47
    case background = 48
    case borderColor = 49
    case edgeFade = 50
    case truncatesHead = 51
}

public enum ReactiveEvent: UInt8, CaseIterable, Hashable, Sendable {
    case click = 1
    case submit = 2
    case hover = 3
}

public enum ReactiveAlignment: Int64, CaseIterable, Sendable {
    case leading = 0
    case center = 1
    case trailing = 2
}

public enum ReactiveFontWeight: Int64, CaseIterable, Sendable {
    case regular = 0
    case medium = 1
    case semibold = 2
    case bold = 3
}

public enum ReactiveAxis: Int64, CaseIterable, Sendable {
    case vertical = 0
    case horizontal = 1
    case both = 2
}

public enum ReactiveControlStyle: Int64, CaseIterable, Sendable {
    case automatic = 0
    case bordered = 1
    case prominent = 2
    case plain = 3
    case segmented = 4
    case switchStyle = 5
    case checkbox = 6
    case circular = 7
    case ring = 8
}

public enum ReactiveSystemColor: UInt8, CaseIterable, Sendable {
    case custom = 0
    case primary = 1
    case secondary = 2
    case accent = 3
    case destructive = 4
    case success = 5
    case warning = 6
    case window = 7
    case control = 8
}

/// `protocol.Color`: one tone per appearance, each a base colour blended
/// `mix` of the way toward another and shown at `alpha`.
public struct ReactiveColor: Equatable, Sendable {
    public struct Base: Equatable, Sendable {
        public var system: ReactiveSystemColor
        public var red: UInt8 = 0
        public var green: UInt8 = 0
        public var blue: UInt8 = 0
    }

    public struct Tone: Equatable, Sendable {
        public var base: Base
        public var toward = Base(system: .custom)
        public var mix: Double = 0
        public var alpha: Double = 1
    }

    public var light: Tone
    public var dark: Tone

    public static func system(_ color: ReactiveSystemColor) -> ReactiveColor {
        let tone = Tone(base: Base(system: color))
        return ReactiveColor(light: tone, dark: tone)
    }
}

public enum ReactiveValue: Sendable, Equatable {
    case bool(Bool)
    case int64(Int64)
    case double(Double)
    case string(String)
    case bytes(Data)
    case color(ReactiveColor)
}

@MainActor
@Observable
final class ReactiveSignal {
    var value: ReactiveValue

    init(_ value: ReactiveValue) {
        self.value = value
    }
}

public struct ReactiveOverflow: Equatable, Sendable {
    public var top = 0.0
    public var leading = 0.0
    public var bottom = 0.0
    public var trailing = 0.0
}

@MainActor
@Observable
public final class ReactiveNode: Identifiable {
    public let id: UInt64
    public let kind: ReactiveNodeKind
    public var children: [UInt64] = []
    public var staticProps: [ReactiveProp: ReactiveValue] = [:]
    public var boundProps: [ReactiveProp: UInt64] = [:]
    public var actions: [ReactiveEvent: UInt64] = [:]
    public var thenBranch: UInt64 = 0
    public var elseBranch: UInt64 = 0
    /// On a scroll node: the node to bring on screen, and a count that changes with every request.
    public var revealTarget: UInt64 = 0
    public var revealCount: UInt64 = 0
    /// On a scroll node with an edge fade or slim thumbs: how far its content reaches past each edge of what is visible.
    public var overflow = ReactiveOverflow()
    @ObservationIgnored
    var parent: UInt64 = 0

    public init(id: UInt64, kind: ReactiveNodeKind) {
        self.id = id
        self.kind = kind
    }

    public func hasProp(_ prop: ReactiveProp) -> Bool {
        boundProps[prop] != nil || staticProps[prop] != nil
    }
}

/// Mirror of one Zig runtime's graph. The runtime calls back after every
/// transaction, so the store is current as soon as a Zig call returns.
@MainActor
@Observable
public final class ReactiveStore {
    public var rootId: UInt64 = 0

    @ObservationIgnored
    nonisolated(unsafe) private var runtime: OpaquePointer?
    @ObservationIgnored
    private var signals: [UInt64: ReactiveSignal] = [:]
    @ObservationIgnored
    private var nodes: [UInt64: ReactiveNode] = [:]

    /// The caller keeps owning `runtime` and must call `detach()` before destroying it.
    public init(runtime: OpaquePointer) {
        precondition(rui_protocol_version() == expectedProtocolVersion, "rui protocol version mismatch")
        self.runtime = runtime
        rui_set_commit_callback(runtime, Unmanaged.passUnretained(self).toOpaque()) { context in
            MainActor.assumeIsolated {
                Unmanaged<ReactiveStore>.fromOpaque(context!).takeUnretainedValue().drainUpdates()
            }
        }
        drainUpdates()
    }

    deinit {
        if let runtime { rui_set_commit_callback(runtime, nil, nil) }
    }

    public func detach() {
        if let runtime { rui_set_commit_callback(runtime, nil, nil) }
        runtime = nil
    }

    public func node(for id: UInt64) -> ReactiveNode? {
        nodes[id]
    }

    public func allNodes() -> [ReactiveNode] {
        Array(nodes.values)
    }

    public func value(for node: ReactiveNode, prop: ReactiveProp) -> ReactiveValue? {
        if let signalId = node.boundProps[prop] { return signals[signalId]?.value }
        return node.staticProps[prop]
    }

    public func stringValue(for node: ReactiveNode, prop: ReactiveProp, default fallback: String = "") -> String {
        if case let .string(value) = value(for: node, prop: prop) { return value }
        return fallback
    }

    public func bytesValue(for node: ReactiveNode, prop: ReactiveProp) -> Data {
        if case let .bytes(value) = value(for: node, prop: prop) { return value }
        return Data()
    }

    public func boolValue(for node: ReactiveNode, prop: ReactiveProp, default fallback: Bool = false) -> Bool {
        if case let .bool(value) = value(for: node, prop: prop) { return value }
        return fallback
    }

    public func colorValue(for node: ReactiveNode, prop: ReactiveProp) -> ReactiveColor? {
        if case let .color(value) = value(for: node, prop: prop) { return value }
        return nil
    }

    public func optionalDouble(for node: ReactiveNode, prop: ReactiveProp) -> Double? {
        if case let .double(value) = value(for: node, prop: prop) { return value }
        return nil
    }

    public func doubleValue(for node: ReactiveNode, prop: ReactiveProp, default fallback: Double = 0) -> Double {
        optionalDouble(for: node, prop: prop) ?? fallback
    }

    public func optionalInt(for node: ReactiveNode, prop: ReactiveProp) -> Int64? {
        if case let .int64(value) = value(for: node, prop: prop) { return value }
        return nil
    }

    public func intValue(for node: ReactiveNode, prop: ReactiveProp, default fallback: Int64 = 0) -> Int64 {
        optionalInt(for: node, prop: prop) ?? fallback
    }

    public func dispatch(_ actionId: UInt64, payload: [UInt8] = []) {
        guard let runtime, actionId != 0 else { return }
        payload.withUnsafeBufferPointer { rui_dispatch(runtime, actionId, $0.baseAddress, $0.count) }
    }

    /// Writes the signal bound to `prop`; a prop with a constant value is left alone.
    public func set(_ node: ReactiveNode, _ prop: ReactiveProp, _ value: ReactiveValue) {
        guard let runtime, let signalId = node.boundProps[prop] else { return }
        switch value {
        case let .bool(v): rui_set_signal_bool(runtime, signalId, v)
        case let .int64(v): rui_set_signal_i64(runtime, signalId, v)
        case let .double(v): rui_set_signal_f64(runtime, signalId, v)
        case let .string(v): Array(v.utf8).withUnsafeBufferPointer { rui_set_signal_string(runtime, signalId, $0.baseAddress, $0.count) }
        case let .bytes(v): Array(v).withUnsafeBufferPointer { rui_set_signal_bytes(runtime, signalId, $0.baseAddress, $0.count) }
        case .color: preconditionFailure("rui: a renderer never writes a colour")
        }
    }

    /// Clicks the first enabled control on screen whose text or accessibility
    /// label is `label`, the way a person would. Returns false when there is none.
    public func click(_ label: String) -> Bool {
        let target = rendered(rootId).first { node in
            node.actions[.click] != nil
                && boolValue(for: node, prop: .enabled, default: true)
                && (stringValue(for: node, prop: .text) == label || stringValue(for: node, prop: .accessibilityLabel) == label)
        }
        guard let target else { return false }
        dispatch(target.actions[.click]!)
        return true
    }

    private func rendered(_ id: UInt64) -> [ReactiveNode] {
        guard let node = nodes[id], boolValue(for: node, prop: .visible, default: true) else { return [] }
        let next: [UInt64] = switch node.kind {
        case .ifNode: [boolValue(for: node, prop: .condition) ? node.thenBranch : node.elseBranch]
        case .contextMenu: [node.thenBranch] + node.children
        default: node.children
        }
        return [node] + next.flatMap(rendered)
    }

    private func drainUpdates() {
        guard let runtime else { return }
        var count = 0
        let bytes = rui_take_updates(runtime, &count)
        var reader = CommandReader(bytes: UnsafeRawBufferPointer(start: bytes, count: count))
        while !reader.isAtEnd {
            let op: ReactiveOp = reader.tag()
            switch op {
            case .createSignal:
                let id = reader.u64()
                signals[id] = ReactiveSignal(reader.value())
            case .setSignal:
                let id = reader.u64()
                let value = reader.value()
                signals[id]?.value = value
            case .destroySignal:
                signals.removeValue(forKey: reader.u64())
            case .createNode:
                let id = reader.u64()
                nodes[id] = ReactiveNode(id: id, kind: reader.tag())
            case .destroyNode:
                let id = reader.u64()
                nodes.removeValue(forKey: id)
                if rootId == id { rootId = 0 }
            case .setProp:
                let node = nodes[reader.u64()]
                let prop: ReactiveProp = reader.tag()
                node?.staticProps[prop] = reader.value()
            case .bindProp:
                let node = nodes[reader.u64()]
                let prop: ReactiveProp = reader.tag()
                node?.boundProps[prop] = reader.u64()
            case .setAction:
                let node = nodes[reader.u64()]
                let event: ReactiveEvent = reader.tag()
                node?.actions[event] = reader.u64()
            case .insertChild:
                let parent = nodes[reader.u64()]
                let child = reader.u64()
                let index = Int(reader.u32())
                if let parent {
                    parent.children.insert(child, at: min(index, parent.children.count))
                    nodes[child]?.parent = parent.id
                }
            case .removeChild:
                let parent = nodes[reader.u64()]
                let child = reader.u64()
                parent?.children.removeAll { $0 == child }
            case .setIfBranches:
                let node = nodes[reader.u64()]
                let thenBranch = reader.u64()
                let elseBranch = reader.u64()
                node?.thenBranch = thenBranch
                node?.elseBranch = elseBranch
                if let node {
                    nodes[thenBranch]?.parent = node.id
                    nodes[elseBranch]?.parent = node.id
                }
            case .setRoot:
                rootId = reader.u64()
            case .reveal:
                let target = reader.u64()
                var scroll = nodes[target]
                while let node = scroll, node.kind != .scroll { scroll = nodes[node.parent] }
                scroll?.revealTarget = target
                scroll?.revealCount += 1
            }
        }
    }
}

/// Reads the little-endian stream `protocol.zig` writes. A stream the reader
/// cannot follow means the two sides disagree on the protocol, so it traps.
private struct CommandReader {
    let bytes: UnsafeRawBufferPointer
    var index = 0

    var isAtEnd: Bool { index >= bytes.count }

    mutating func take(_ count: Int) -> UnsafeRawBufferPointer {
        precondition(index + count <= bytes.count, "rui: truncated command stream")
        defer { index += count }
        return UnsafeRawBufferPointer(rebasing: bytes[index..<(index + count)])
    }

    mutating func u8() -> UInt8 { take(1)[0] }

    mutating func u32() -> UInt32 { UInt32(littleEndian: take(4).loadUnaligned(as: UInt32.self)) }

    mutating func u64() -> UInt64 { UInt64(littleEndian: take(8).loadUnaligned(as: UInt64.self)) }

    mutating func tag<E: RawRepresentable>() -> E where E.RawValue == UInt8 {
        let raw = u8()
        guard let value = E(rawValue: raw) else { preconditionFailure("rui: unknown \(E.self) \(raw)") }
        return value
    }

    mutating func value() -> ReactiveValue {
        let type: ReactiveValueType = tag()
        switch type {
        case .bool: return .bool(u8() != 0)
        case .i64: return .int64(Int64(bitPattern: u64()))
        case .f64: return .double(Double(bitPattern: u64()))
        case .string: return .string(String(decoding: take(Int(u32())), as: UTF8.self))
        case .bytes: return .bytes(Data(take(Int(u32()))))
        case .color: return .color(ReactiveColor(light: tone(), dark: tone()))
        }
    }

    private mutating func tone() -> ReactiveColor.Tone {
        let base = colorBase()
        let toward = colorBase()
        let mix = Double(bitPattern: u64())
        return ReactiveColor.Tone(base: base, toward: toward, mix: mix, alpha: Double(bitPattern: u64()))
    }

    private mutating func colorBase() -> ReactiveColor.Base {
        let system: ReactiveSystemColor = tag()
        let red = u8()
        let green = u8()
        return ReactiveColor.Base(system: system, red: red, green: green, blue: u8())
    }
}
