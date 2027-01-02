//! Declarative view DSL over the reactive runtime. A widget is one line: its
//! node kind plus the props it accepts. A prop value is a constant, a `Signal`
//! or a `Computed` of the prop's type (`protocol.Prop.Type`).
const std = @import("std");
pub const protocol = @import("protocol.zig");
const rt = @import("runtime.zig");

comptime {
    _ = @import("c_abi.zig");
}

pub const Runtime = rt.Runtime;
pub const Scope = rt.Scope;
pub const Signal = rt.Signal;
pub const Computed = rt.Computed;
pub const Record = rt.Record;
pub const Action = rt.Action;
pub const Node = rt.Node;
pub const List = @import("list.zig").List;

pub const Bytes = protocol.Bytes;
pub const Alignment = protocol.Alignment;
pub const Color = protocol.Color;
pub const FontWeight = protocol.FontWeight;
pub const Axis = protocol.Axis;
pub const ControlStyle = protocol.ControlStyle;

/// A `max_width` or `max_height` that fills the available space.
pub const infinity = std.math.inf(f64);

const Prop = protocol.Prop;
const Event = protocol.Event;

const Spec = struct {
    props: []const Prop = &.{},
    /// Props the renderer writes back, so they must be bound to a `Signal`.
    inputs: []const Prop = &.{},
    /// An event `click` is the prop `on_click`, taking a `scope.action(...)`.
    events: []const Event = &.{},
};

const common: Spec = .{
    .props = &.{ .padding, .padding_h, .padding_v, .visible, .opacity, .scale, .clip_circle, .background, .corner_radius, .border_color, .border_width, .animated, .content_shape_rect, .width, .height, .min_width, .max_width, .min_height, .max_height, .tooltip, .accessibility_label },
    .inputs = &.{.hovered},
    .events = &.{.hover},
};

pub fn Column(scope: *Scope, props: anytype, children: anytype) Node {
    return build(scope, .column, .{ .props = &.{ .spacing, .alignment } }, props, children);
}

pub fn Row(scope: *Scope, props: anytype, children: anytype) Node {
    return build(scope, .row, .{ .props = &.{ .spacing, .alignment } }, props, children);
}

pub fn Stack(scope: *Scope, props: anytype, children: anytype) Node {
    return build(scope, .stack, .{ .props = &.{.alignment} }, props, children);
}

pub fn Scroll(scope: *Scope, props: anytype, children: anytype) Node {
    return build(scope, .scroll, .{ .props = &.{ .axis, .shows_indicators, .edge_fade, .style } }, props, children);
}

pub fn Divider(scope: *Scope) Node {
    return scope.node(.divider);
}

pub fn Spacer(scope: *Scope) Node {
    return scope.node(.spacer);
}

pub fn Text(scope: *Scope, props: anytype) Node {
    return build(scope, .text, .{ .props = &.{ .text, .size, .weight, .color, .monospaced, .selectable, .line_limit, .truncates_head, .alignment } }, props, .{});
}

pub fn Icon(scope: *Scope, props: anytype) Node {
    return build(scope, .icon, .{ .props = &.{ .icon, .size, .weight, .color } }, props, .{});
}

pub fn Label(scope: *Scope, props: anytype) Node {
    return build(scope, .label, .{ .props = &.{ .text, .icon, .size, .weight, .color } }, props, .{});
}

pub fn Badge(scope: *Scope, props: anytype) Node {
    return build(scope, .badge, .{ .props = &.{ .text, .color } }, props, .{});
}

/// Shows `bytes` as an image, or `icon` while there are none.
pub fn Image(scope: *Scope, props: anytype) Node {
    return build(scope, .image, .{ .props = &.{ .bytes, .icon, .size, .weight, .color } }, props, .{});
}

pub fn Progress(scope: *Scope, props: anytype) Node {
    return build(scope, .progress, .{ .props = &.{ .fraction, .indeterminate, .text, .style, .color } }, props, .{});
}

/// With children the button's label is those nodes; without, its `text` and `icon`.
pub fn Button(scope: *Scope, props: anytype, children: anytype) Node {
    return build(scope, .button, .{ .props = &.{ .text, .icon, .enabled, .color, .style, .spacing }, .events = &.{.click} }, props, children);
}

pub fn Link(scope: *Scope, props: anytype) Node {
    return build(scope, .link, .{ .props = &.{ .text, .url }, .events = &.{.click} }, props, .{});
}

pub fn TextField(scope: *Scope, props: anytype) Node {
    return build(scope, .text_field, .{ .props = &.{ .placeholder, .enabled }, .inputs = &.{.text}, .events = &.{.submit} }, props, .{});
}

pub fn Toggle(scope: *Scope, props: anytype) Node {
    return build(scope, .toggle, .{ .props = &.{ .text, .enabled, .style }, .inputs = &.{.checked} }, props, .{});
}

pub fn Slider(scope: *Scope, props: anytype) Node {
    return build(scope, .slider, .{ .props = &.{ .min, .max, .step, .enabled }, .inputs = &.{.value} }, props, .{});
}

pub fn Stepper(scope: *Scope, props: anytype) Node {
    return build(scope, .stepper, .{ .props = &.{ .text, .min, .max, .step, .enabled }, .inputs = &.{.value} }, props, .{});
}

/// `selection` holds the `tag` of the chosen `PickerOption`.
pub fn Picker(scope: *Scope, props: anytype, options: anytype) Node {
    return build(scope, .picker, .{ .props = &.{ .text, .style, .enabled }, .inputs = &.{.selection} }, props, options);
}

pub fn PickerOption(scope: *Scope, props: anytype) Node {
    return build(scope, .picker_option, .{ .props = &.{ .text, .tag, .icon } }, props, .{});
}

/// Shows `items` (`MenuItem` and `Divider` nodes) when `content` is secondary-clicked.
pub fn ContextMenu(scope: *Scope, props: anytype, content: Node, items: anytype) Node {
    const node = build(scope, .context_menu, .{}, props, items);
    scope.runtime.emit(.{ .set_if_branches = .{ .node = node.id, .then_branch = content.id, .else_branch = .none } });
    return node;
}

pub fn MenuItem(scope: *Scope, props: anytype) Node {
    return build(scope, .menu_item, .{ .props = &.{ .text, .icon, .enabled, .checked, .color }, .events = &.{.click} }, props, .{});
}

/// Both branches are built once and kept; `condition` picks the one on screen.
pub fn If(scope: *Scope, condition: anytype, branches: struct { then: ?Node = null, otherwise: ?Node = null }) Node {
    const node = scope.node(.if_node);
    setProp(scope.runtime, node, .condition, condition);
    scope.runtime.emit(.{ .set_if_branches = .{
        .node = node.id,
        .then_branch = if (branches.then) |then| then.id else .none,
        .else_branch = if (branches.otherwise) |otherwise| otherwise.id else .none,
    } });
    return node;
}

/// `render` is `fn (context, row_scope, key, record) Node`; see `List`.
pub fn ForEach(scope: *Scope, list: anytype, context: anytype, comptime render: anytype) Node {
    return list.attach(scope, context, render);
}

fn build(scope: *Scope, comptime kind: protocol.NodeKind, comptime spec: Spec, props: anytype, children: anytype) Node {
    const node = scope.node(kind);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime find(Event, spec.events ++ common.events, "on_", name)) |event| {
            if (@TypeOf(value) != rt.Action) @compileError(@tagName(kind) ++ "." ++ name ++ " takes a scope.action(...), got " ++ @typeName(@TypeOf(value)));
            scope.runtime.emit(.{ .set_action = .{ .node = node.id, .event = event, .action = value.id } });
        } else if (comptime find(Prop, spec.inputs ++ common.inputs, "", name)) |prop| {
            if (@TypeOf(value) != rt.Signal(prop.Type())) @compileError(@tagName(kind) ++ "." ++ name ++ " is written by the renderer and takes a Signal(" ++ @typeName(prop.Type()) ++ "), got " ++ @typeName(@TypeOf(value)));
            setProp(scope.runtime, node, prop, value);
        } else if (comptime find(Prop, spec.props ++ common.props, "", name)) |prop| {
            setProp(scope.runtime, node, prop, value);
        } else {
            @compileError("unknown " ++ @tagName(kind) ++ " prop '" ++ name ++ "'; it accepts:" ++ accepted(spec));
        }
    }
    appendChildren(scope.runtime, node, children);
    return node;
}

fn find(comptime E: type, comptime allowed: []const E, comptime prefix: []const u8, comptime name: []const u8) ?E {
    for (allowed) |candidate| {
        if (std.mem.eql(u8, prefix ++ @tagName(candidate), name)) return candidate;
    }
    return null;
}

fn accepted(comptime spec: Spec) []const u8 {
    var names: []const u8 = "";
    for (spec.props ++ spec.inputs ++ common.props ++ common.inputs) |prop| names = names ++ " " ++ @tagName(prop);
    for (spec.events ++ common.events) |event| names = names ++ " on_" ++ @tagName(event);
    return names;
}

fn setProp(runtime: *Runtime, node: Node, comptime prop: Prop, value: anytype) void {
    const T = prop.Type();
    if (@TypeOf(value) == rt.Signal(T) or @TypeOf(value) == rt.Computed(T)) {
        runtime.emit(.{ .bind_prop = .{ .node = node.id, .prop = prop, .signal = value.id } });
    } else {
        // An anonymous struct keeps `.name` as a bare literal, so name the enum tag or the declaration here.
        const constant: T = if (@TypeOf(value) == @TypeOf(.literal)) @field(T, @tagName(value)) else value;
        runtime.emit(.{ .set_prop = .{ .node = node.id, .prop = prop, .value = rt.wrap(T, constant) } });
    }
}

/// `children` is a tuple or a slice of `Node` or `?Node`; a null child is skipped.
fn appendChildren(runtime: *Runtime, parent: Node, children: anytype) void {
    var index: u32 = 0;
    const info = @typeInfo(@TypeOf(children));
    if (info == .@"struct" and info.@"struct".is_tuple) {
        inline for (children) |child| appendChild(runtime, parent, child, &index);
    } else {
        for (children) |child| appendChild(runtime, parent, child, &index);
    }
}

fn appendChild(runtime: *Runtime, parent: Node, child: ?Node, index: *u32) void {
    const node = child orelse return;
    runtime.emit(.{ .insert_child = .{ .parent = parent.id, .child = node.id, .index = index.* } });
    index.* += 1;
}
