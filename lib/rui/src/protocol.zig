//! Versioned binary command protocol shared by every rui backend.
//! `Command` is the only definition of the wire format: the encoder and the
//! decoder walk its fields, so a new op or field is added in one place.
const std = @import("std");

pub const version: u32 = 6;

pub const NodeId = enum(u64) { none = 0, _ };
pub const SignalId = enum(u64) { none = 0, _ };
pub const ActionId = enum(u64) { none = 0, _ };

pub const Bytes = struct {
    data: []const u8 = &.{},
};

pub const NodeKind = enum(u8) {
    column = 1,
    row = 2,
    stack = 3,
    scroll = 4,
    text = 5,
    icon = 6,
    label = 7,
    badge = 8,
    image = 9,
    progress = 10,
    divider = 11,
    spacer = 12,
    button = 13,
    link = 14,
    text_field = 15,
    toggle = 16,
    slider = 17,
    stepper = 18,
    picker = 19,
    picker_option = 20,
    context_menu = 21,
    menu_item = 22,
    if_node = 23,
    for_each = 24,
};

/// A prop has one name and one value type on every widget that accepts it.
pub const Prop = enum(u8) {
    text = 1,
    placeholder = 2,
    icon = 3,
    url = 4,
    tooltip = 5,
    accessibility_label = 6,
    bytes = 7,
    enabled = 8,
    checked = 9,
    condition = 10,
    visible = 11,
    monospaced = 12,
    selectable = 13,
    indeterminate = 14,
    shows_indicators = 15,
    hovered = 16,
    clip_circle = 17,
    animated = 18,
    content_shape_rect = 19,
    spacing = 20,
    padding = 21,
    padding_h = 22,
    padding_v = 23,
    size = 24,
    fraction = 25,
    value = 26,
    min = 27,
    max = 28,
    step = 29,
    corner_radius = 30,
    border_width = 31,
    opacity = 32,
    scale = 33,
    width = 34,
    height = 35,
    min_width = 36,
    max_width = 37,
    min_height = 38,
    max_height = 39,
    line_limit = 40,
    tag = 41,
    selection = 42,
    alignment = 43,
    weight = 44,
    axis = 45,
    style = 46,
    color = 47,
    background = 48,
    border_color = 49,
    /// On a `Scroll`: how many points of content fade out at an edge it continues past.
    edge_fade = 50,
    /// On a `Text` with a `line_limit`: what does not fit is cut from the
    /// start, so that the end of the text always shows.
    truncates_head = 51,

    pub fn Type(comptime prop: Prop) type {
        return switch (prop) {
            .text, .placeholder, .icon, .url, .tooltip, .accessibility_label => []const u8,
            .bytes => Bytes,
            .enabled, .checked, .condition, .visible, .monospaced, .selectable, .indeterminate, .shows_indicators, .hovered, .clip_circle, .animated, .content_shape_rect, .truncates_head => bool,
            .spacing, .padding, .padding_h, .padding_v, .size, .fraction, .value, .min, .max, .step, .corner_radius, .border_width, .opacity, .scale, .width, .height, .min_width, .max_width, .min_height, .max_height, .edge_fade => f64,
            .line_limit, .tag, .selection => i64,
            .alignment => Alignment,
            .weight => FontWeight,
            .axis => Axis,
            .style => ControlStyle,
            .color, .background, .border_color => Color,
        };
    }
};

pub const Event = enum(u8) {
    click = 1,
    submit = 2,
    hover = 3,
};

pub const Alignment = enum(i64) {
    leading = 0,
    center = 1,
    trailing = 2,
};

pub const FontWeight = enum(i64) {
    regular = 0,
    medium = 1,
    semibold = 2,
    bold = 3,
};

pub const Axis = enum(i64) {
    vertical = 0,
    horizontal = 1,
    both = 2,
};

pub const ControlStyle = enum(i64) {
    automatic = 0,
    bordered = 1,
    prominent = 2,
    plain = 3,
    segmented = 4,
    switch_style = 5,
    checkbox = 6,
    circular = 7,
    ring = 8,
};

/// A colour the platform defines and adapts to light and dark by itself.
pub const SystemColor = enum(u8) {
    custom = 0,
    primary = 1,
    secondary = 2,
    accent = 3,
    destructive = 4,
    success = 5,
    warning = 6,
    window = 7,
    control = 8,
};

/// Every colour is one of the system colours below or built from them and
/// `hex` with `opacity`, `mix` and `adaptive`. An application names its own
/// palette from these in its own code; nothing app-specific is defined here.
pub const Color = struct {
    light: Tone,
    dark: Tone,

    /// `base`, blended `mix` of the way toward `toward`, at `alpha`.
    const Tone = struct {
        base: Base,
        toward: Base = .{},
        mix: f64 = 0,
        alpha: f64 = 1,
    };

    const Base = struct {
        system: SystemColor = .custom,
        red: u8 = 0,
        green: u8 = 0,
        blue: u8 = 0,
    };

    pub const primary = plain(.{ .system = .primary });
    pub const secondary = plain(.{ .system = .secondary });
    pub const accent = plain(.{ .system = .accent });
    pub const destructive = plain(.{ .system = .destructive });
    pub const success = plain(.{ .system = .success });
    pub const warning = plain(.{ .system = .warning });
    /// The background of a window.
    pub const window = plain(.{ .system = .window });
    /// The background of content inside a window, such as a list or a text area.
    pub const control = plain(.{ .system = .control });
    pub const white = hex(0xFFFFFF);
    pub const black = hex(0x000000);
    pub const clear = black.opacity(0);

    fn plain(base: Base) Color {
        return .{ .light = .{ .base = base }, .dark = .{ .base = base } };
    }

    /// An sRGB colour written like `hex(0x1F66DB)`.
    pub fn hex(rgb: u24) Color {
        return plain(.{ .red = @truncate(rgb >> 16), .green = @truncate(rgb >> 8), .blue = @truncate(rgb) });
    }

    pub fn opacity(self: Color, alpha: f64) Color {
        var result = self;
        result.light.alpha *= alpha;
        result.dark.alpha *= alpha;
        return result;
    }

    /// Blends `fraction` of the way toward `other`, a system or `hex` colour.
    pub fn mix(self: Color, other: Color, fraction: f64) Color {
        var result = self;
        inline for (.{ "light", "dark" }) |appearance| {
            const target = @field(other, appearance);
            std.debug.assert(@field(self, appearance).mix == 0 and target.mix == 0 and target.alpha == 1);
            @field(result, appearance).toward = target.base;
            @field(result, appearance).mix = fraction;
        }
        return result;
    }

    /// `light` in the light appearance and `dark` in the dark one.
    pub fn adaptive(light: Color, dark: Color) Color {
        return .{ .light = light.light, .dark = dark.dark };
    }
};

pub const ValueType = enum(u8) {
    bool = 1,
    i64 = 2,
    f64 = 3,
    string = 4,
    bytes = 5,
    color = 6,
};

pub const Value = union(ValueType) {
    bool: bool,
    i64: i64,
    f64: f64,
    string: []const u8,
    bytes: []const u8,
    color: Color,

    pub fn eql(a: Value, b: Value) bool {
        if (std.meta.activeTag(a) != std.meta.activeTag(b)) return false;
        return switch (a) {
            .bool => |v| v == b.bool,
            .i64 => |v| v == b.i64,
            .f64 => |v| @as(u64, @bitCast(v)) == @as(u64, @bitCast(b.f64)),
            .string => |v| std.mem.eql(u8, v, b.string),
            .bytes => |v| std.mem.eql(u8, v, b.bytes),
            .color => |v| std.meta.eql(v, b.color),
        };
    }
};

pub const Op = enum(u8) {
    create_signal = 1,
    set_signal = 2,
    destroy_signal = 3,
    create_node = 4,
    destroy_node = 5,
    set_prop = 6,
    bind_prop = 7,
    set_action = 8,
    insert_child = 9,
    remove_child = 10,
    set_if_branches = 11,
    set_root = 12,
    reveal = 13,
};

/// Fields are written in declaration order: ids, integers and floats
/// little-endian, one-byte enums as their tag, and a `Value` as its type tag
/// then payload (strings and bytes carry a u32 length, a colour is its fields).
pub const Command = union(Op) {
    create_signal: struct { id: SignalId, value: Value },
    set_signal: struct { id: SignalId, value: Value },
    destroy_signal: SignalId,
    create_node: struct { id: NodeId, kind: NodeKind },
    destroy_node: NodeId,
    set_prop: struct { node: NodeId, prop: Prop, value: Value },
    bind_prop: struct { node: NodeId, prop: Prop, signal: SignalId },
    set_action: struct { node: NodeId, event: Event, action: ActionId },
    insert_child: struct { parent: NodeId, child: NodeId, index: u32 },
    remove_child: struct { parent: NodeId, child: NodeId },
    set_if_branches: struct { node: NodeId, then_branch: NodeId, else_branch: NodeId },
    set_root: NodeId,
    /// One-shot: scroll the nearest enclosing `scroll` node until this node is on screen.
    reveal: NodeId,
};

pub const Encoder = struct {
    allocator: std.mem.Allocator,
    buffer: std.ArrayList(u8) = .empty,
    taken: bool = false,

    pub fn deinit(self: *Encoder) void {
        self.buffer.deinit(self.allocator);
    }

    pub fn write(self: *Encoder, command: Command) void {
        if (self.taken) {
            self.buffer.clearRetainingCapacity();
            self.taken = false;
        }
        self.append(&.{@backingInt(std.meta.activeTag(command))});
        switch (command) {
            inline else => |payload| self.writeAny(payload),
        }
    }

    pub fn pending(self: *const Encoder) []const u8 {
        return if (self.taken) &.{} else self.buffer.items;
    }

    /// Hands over the pending bytes. They stay readable until the next write.
    pub fn take(self: *Encoder) []const u8 {
        const bytes = self.pending();
        self.taken = true;
        return bytes;
    }

    fn writeAny(self: *Encoder, value: anytype) void {
        const T = @TypeOf(value);
        if (T == Value) {
            self.append(&.{@backingInt(std.meta.activeTag(value))});
            switch (value) {
                .bool => |v| self.append(&.{@intFromBool(v)}),
                inline .i64, .f64, .color => |v| self.writeAny(v),
                .string, .bytes => |v| {
                    self.writeInt(u32, @intCast(v.len));
                    self.append(v);
                },
            }
            return;
        }
        switch (@typeInfo(T)) {
            .@"struct" => inline for (comptime std.meta.fieldNames(T)) |name| self.writeAny(@field(value, name)),
            .@"enum" => |info| self.writeInt(info.tag_type, @backingInt(value)),
            .int => self.writeInt(T, value),
            .float => self.writeInt(u64, @bitCast(@as(f64, value))),
            else => @compileError("unsupported command field type " ++ @typeName(T)),
        }
    }

    fn writeInt(self: *Encoder, comptime T: type, value: T) void {
        var bytes: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &bytes, value, .little);
        self.append(&bytes);
    }

    fn append(self: *Encoder, bytes: []const u8) void {
        self.buffer.appendSlice(self.allocator, bytes) catch @panic("rui: out of memory");
    }
};

pub const DecodeError = error{ UnexpectedEndOfStream, InvalidCommand };

pub const Decoder = struct {
    data: []const u8,
    pos: usize = 0,

    pub fn init(data: []const u8) Decoder {
        return .{ .data = data };
    }

    pub fn next(self: *Decoder) DecodeError!?Command {
        if (self.pos == self.data.len) return null;
        switch (try self.readAny(Op)) {
            inline else => |op| return @unionInit(Command, @tagName(op), try self.readAny(@FieldType(Command, @tagName(op)))),
        }
    }

    fn readAny(self: *Decoder, comptime T: type) DecodeError!T {
        if (T == Value) {
            return switch (try self.readAny(ValueType)) {
                .bool => .{ .bool = try self.readAny(u8) != 0 },
                .i64 => .{ .i64 = try self.readAny(i64) },
                .f64 => .{ .f64 = try self.readAny(f64) },
                .string => .{ .string = try self.take(try self.readAny(u32)) },
                .bytes => .{ .bytes = try self.take(try self.readAny(u32)) },
                .color => .{ .color = try self.readAny(Color) },
            };
        }
        switch (@typeInfo(T)) {
            .@"struct" => {
                var result: T = undefined;
                inline for (comptime std.meta.fieldNames(T)) |name| @field(result, name) = try self.readAny(@FieldType(T, name));
                return result;
            },
            .@"enum" => |info| {
                const raw = try self.readAny(info.tag_type);
                if (info.mode == .nonexhaustive) return @fromBackingInt(raw);
                return std.enums.fromInt(T, raw) orelse error.InvalidCommand;
            },
            .int => return std.mem.readInt(T, (try self.take(@sizeOf(T)))[0..@sizeOf(T)], .little),
            .float => return @bitCast(try self.readAny(u64)),
            else => @compileError("unsupported command field type " ++ @typeName(T)),
        }
    }

    fn take(self: *Decoder, len: usize) DecodeError![]const u8 {
        if (self.data.len - self.pos < len) return error.UnexpectedEndOfStream;
        defer self.pos += len;
        return self.data[self.pos..][0..len];
    }
};
