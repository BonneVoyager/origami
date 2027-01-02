//! Links that leave the browser for another app, and the sites the user has
//! allowed to open them without asking.
const std = @import("std");
const o = @import("objc.zig");
const a = @import("address.zig");
const sql = @import("database.zig");
const Id = o.Id;

extern "c" fn origami_app_links_open(Id, Id, ?*anyopaque, *const fn (?*anyopaque, Id) callconv(.c) void) void;
extern "c" fn origami_app_links_set_default(Id, Id) void;
pub const open = origami_app_links_open;
pub const setDefault = origami_app_links_set_default;

fn workspace() Id {
    return o.send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{});
}
fn contains(list: Id, app: Id) bool {
    const standardized = o.send(app, "URLByStandardizingPath", Id, .{});
    for (0..o.send(list, "count", usize, .{})) |i| {
        if (o.send(o.send(o.send(list, "objectAtIndex:", Id, .{i}), "URLByStandardizingPath", Id, .{}), "isEqual:", bool, .{standardized})) return true;
    }
    return false;
}

/// Apps that can open url, the system default first. Origami never hands a link
/// back to itself, which would loop through the OS.
pub fn handlers(url: Id) Id {
    const result = o.send(o.cls("NSMutableArray"), "array", Id, .{});
    const own = o.send(o.cls("NSArray"), "arrayWithObject:", Id, .{o.send(o.send(o.cls("NSBundle"), "mainBundle", Id, .{}), "bundleURL", Id, .{})});
    const preferred = o.send(workspace(), "URLForApplicationToOpenURL:", Id, .{url});
    if (preferred != null and !contains(own, preferred)) o.send(result, "addObject:", void, .{preferred});
    const all = o.send(workspace(), "URLsForApplicationsToOpenURL:", Id, .{url});
    for (0..o.send(all, "count", usize, .{})) |i| {
        const app = o.send(all, "objectAtIndex:", Id, .{i});
        if (!contains(result, app) and !contains(own, app)) o.send(result, "addObject:", void, .{app});
    }
    return result;
}
pub fn identifier(app: Id) Id {
    return o.send(o.send(o.cls("NSBundle"), "bundleWithURL:", Id, .{app}), "bundleIdentifier", Id, .{});
}
pub fn name(app: Id) Id {
    const bundle = o.send(o.cls("NSBundle"), "bundleWithURL:", Id, .{app});
    inline for (.{ "CFBundleDisplayName", "CFBundleName" }) |key| {
        const value = o.send(bundle, "objectForInfoDictionaryKey:", Id, .{o.string(key)});
        if (value != null and o.send(value, "isKindOfClass:", bool, .{o.cls("NSString")}) and o.send(value, "length", usize, .{}) > 0) return value;
    }
    return o.send(o.send(app, "lastPathComponent", Id, .{}), "stringByDeletingPathExtension", Id, .{});
}
pub fn icon(app: Id) Id {
    return o.send(workspace(), "iconForFile:", Id, .{o.send(app, "path", Id, .{})});
}

/// The app a remembered site's links currently open in, or null when the site
/// is not remembered or no installed app can open them.
pub fn appName(scheme: []const u8, bundle: ?[]const u8) Id {
    if (bundle) |id| {
        const app = o.send(workspace(), "URLForApplicationWithBundleIdentifier:", Id, .{o.string(id)});
        return if (app != null) name(app) else null;
    }
    var buffer: [80]u8 = undefined;
    const sample = std.fmt.bufPrint(&buffer, "{s}:", .{scheme}) catch return null;
    const apps = handlers(o.send(o.cls("NSURL"), "URLWithString:", Id, .{o.string(sample)}));
    return if (o.send(apps, "count", usize, .{}) > 0) name(o.send(apps, "objectAtIndex:", Id, .{@as(usize, 0)})) else null;
}

/// Chrome opens these in their default apps without asking.
pub fn trusted(scheme: []const u8) bool {
    inline for (.{ "mailto", "news", "snews" }) |allowed| if (std.mem.eql(u8, scheme, allowed)) return true;
    return false;
}

/// RFC 3986 schemes, lowercase as NSURL reports them after canonicalization.
pub fn validScheme(scheme: []const u8) bool {
    if (scheme.len == 0 or scheme.len > 64 or !std.ascii.isLower(scheme[0])) return false;
    for (scheme) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '+' and c != '-' and c != '.') return false;
    return true;
}

/// Whether "Always allow" can be offered to, and used for, `origin`. Anyone
/// on the network can answer in the name of a site that is reached without
/// encryption, and would be given what the user allowed it.
pub fn rememberable(origin: Id) bool {
    return origin != null and a.secure(a.url(o.text(origin)));
}

pub const Remembered = struct { allowed: bool = false, app: Id = null, forgotten: bool = false };

/// Resolves an "always allow" decision against the apps that can open the link
/// now. A remembered app that was removed, or no longer opens these links, is
/// forgotten so the site asks again instead of opening a different app.
pub fn remembered(db: sql.Database, origin: ?[]const u8, scheme: []const u8, apps: Id) !Remembered {
    const site = origin orelse return .{};
    const bundle = blk: {
        const rows = try db.query("SELECT bundle_id FROM app_link_sites WHERE origin=? AND scheme=?", &.{ .{ .text = site }, .{ .text = scheme } });
        defer rows.deinit();
        if (!try rows.next()) return .{};
        break :blk if (rows.isNull(0)) null else o.string(rows.text(0));
    };
    const count = o.send(apps, "count", usize, .{});
    if (bundle == null) return .{ .allowed = true, .app = if (count > 0) o.send(apps, "objectAtIndex:", Id, .{@as(usize, 0)}) else null };
    for (0..count) |i| {
        const app = o.send(apps, "objectAtIndex:", Id, .{i});
        if (o.send(identifier(app), "isEqualToString:", bool, .{bundle})) return .{ .allowed = true, .app = app };
    }
    try forget(db, site, scheme);
    return .{ .forgotten = true };
}
pub fn remember(db: sql.Database, origin: []const u8, scheme: []const u8, bundle: ?[]const u8) !void {
    try db.execute("INSERT INTO app_link_sites(origin,scheme,bundle_id) VALUES (?,?,?) ON CONFLICT(origin,scheme) DO UPDATE SET bundle_id=excluded.bundle_id", &.{ .{ .text = origin }, .{ .text = scheme }, if (bundle) |id| .{ .text = id } else .null });
}
pub fn forget(db: sql.Database, origin: []const u8, scheme: ?[]const u8) !void {
    if (scheme) |s| {
        try db.execute("DELETE FROM app_link_sites WHERE origin=? AND scheme=?", &.{ .{ .text = origin }, .{ .text = s } });
    } else try db.execute("DELETE FROM app_link_sites WHERE origin=?", &.{.{ .text = origin }});
}

fn testApps(paths: []const []const u8) Id {
    const list = o.send(o.cls("NSMutableArray"), "array", Id, .{});
    for (paths) |path| o.send(list, "addObject:", void, .{o.send(o.cls("NSURL"), "fileURLWithPath:", Id, .{o.string(path)})});
    return list;
}

test "remembered sites follow the default app or keep the app the user chose until it is gone" {
    const p = o.pool();
    defer o.release(p);
    const db = try sql.Database.openEphemeral();
    defer db.deinit();
    const apps = testApps(&.{ "/System/Applications/TextEdit.app", "/System/Applications/Preview.app" });
    try std.testing.expect(!(try remembered(db, "https://example.test", "magnet", apps)).allowed);
    try std.testing.expect(!(try remembered(db, null, "magnet", apps)).allowed);

    try remember(db, "https://example.test", "magnet", null);
    const default = try remembered(db, "https://example.test", "magnet", apps);
    try std.testing.expect(default.allowed and !default.forgotten);
    try std.testing.expectEqualStrings("TextEdit", o.text(name(default.app)));
    const none = try remembered(db, "https://example.test", "magnet", testApps(&.{}));
    try std.testing.expect(none.allowed and none.app == null and !none.forgotten);
    try std.testing.expect(!(try remembered(db, "https://other.test", "magnet", apps)).allowed);
    try std.testing.expect(!(try remembered(db, "https://example.test", "mailto", apps)).allowed);

    try remember(db, "https://example.test", "magnet", "com.apple.Preview");
    const chosen = try remembered(db, "https://example.test", "magnet", apps);
    try std.testing.expect(chosen.allowed);
    try std.testing.expectEqualStrings("Preview", o.text(name(chosen.app)));

    const gone = try remembered(db, "https://example.test", "magnet", testApps(&.{"/System/Applications/TextEdit.app"}));
    try std.testing.expect(!gone.allowed and gone.forgotten and gone.app == null);
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM app_link_sites", &.{}));

    try remember(db, "https://example.test", "magnet", null);
    try remember(db, "https://example.test", "zoommtg", null);
    try forget(db, "https://example.test", "magnet");
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM app_link_sites", &.{}));
    try forget(db, "https://example.test", null);
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM app_link_sites", &.{}));
}

test "app link names, schemes and the trusted list" {
    const p = o.pool();
    defer o.release(p);
    try std.testing.expectEqualStrings("TextEdit", o.text(name(o.send(o.cls("NSURL"), "fileURLWithPath:", Id, .{o.string("/System/Applications/TextEdit.app")}))));
    try std.testing.expectEqualStrings("Missing Fixture", o.text(name(o.send(o.cls("NSURL"), "fileURLWithPath:", Id, .{o.string("/nonexistent/Missing Fixture.app")}))));
    try std.testing.expect(appName("magnet", "org.origami.missing-fixture") == null);
    try std.testing.expectEqualStrings("TextEdit", o.text(appName("magnet", "com.apple.TextEdit")));
    for ([_][]const u8{ "magnet", "zoommtg", "ms-word", "web+app", "x.y", "a1" }) |scheme| try std.testing.expect(validScheme(scheme));
    for ([_][]const u8{ "", "Magnet", "1magnet", "mag net", "magnet:", "m\x00", "-x" }) |scheme| try std.testing.expect(!validScheme(scheme));
    try std.testing.expect(trusted("mailto") and !trusted("magnet") and !trusted("MAILTO"));
}
