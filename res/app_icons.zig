//! Keep the Dock artwork and the Settings previews tied to the same allowlist.
const std = @import("std");

pub const Icon = enum {
    classic,
    koi,
    aurora,
    liquid,
    lotus,
    breaker,
    fuji,
    jade,
    moonrise,
    butterfly,

    /// Settings and the Dock share the same embedded artwork.
    pub fn embeddedAlternate(self: Icon) ?[]const u8 {
        return switch (self) {
            .classic => null,
            inline else => |icon| @embedFile("icons/" ++ @tagName(icon) ++ ".webp"),
        };
    }
};

// The signed app icon already contains a 128-point PNG (ic07).
fn classicPreview() []const u8 {
    const file = @embedFile("AppIcon.icns");
    var pos: usize = 8;
    while (pos + 8 <= file.len) {
        const size = std.mem.readInt(u32, file[pos + 4 ..][0..4], .big);
        if (size < 8 or size > file.len - pos) break;
        if (std.mem.eql(u8, file[pos..][0..4], "ic07")) return file[pos + 8 .. pos + size];
        pos += size;
    }
    @compileError("AppIcon.icns needs a 128-point PNG");
}

// Copy just the PNG so the executable doesn't embed the full ICNS.
const png = blk: {
    const bytes = classicPreview();
    break :blk bytes[0..bytes.len].*;
};

pub fn preview(key: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, key, "settings/icons/classic.png")) return &png;
    inline for (comptime std.enums.values(Icon)) |icon| {
        if (icon == .classic) continue;
        if (std.mem.eql(u8, key, "settings/icons/" ++ @tagName(icon) ++ ".webp")) return icon.embeddedAlternate();
    }
    return null;
}
