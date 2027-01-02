//! Main-thread history service for the internal page. The caller supplies the
//! session database; no web parameter can choose a profile or a destination URL.
const std = @import("std");
const o = @import("objc.zig");
const address = @import("address.zig");
const Database = @import("database.zig").Database;
const j = @import("internal_json.zig");

const page_size = 100;
const max_query_bytes = 4096;
const cursor_length = 98;
const Position = struct { at: f64, id: i64 };

fn is(value: o.Id, class: [*:0]const u8) bool {
    return value != null and o.send(value, "isKindOfClass:", bool, .{o.cls(class)});
}
fn get(value: o.Id, key: []const u8) o.Id {
    return o.send(value, "objectForKey:", o.Id, .{o.string(key)});
}
fn put(value: o.Id, key: []const u8, item: o.Id) void {
    o.send(value, "setObject:forKey:", void, .{ item, o.string(key) });
}
fn dictionary() o.Id {
    return o.send(o.cls("NSMutableDictionary"), "dictionary", o.Id, .{});
}
fn nullValue() o.Id {
    return o.send(o.cls("NSNull"), "null", o.Id, .{});
}
fn stringBytes(value: o.Id, maximum: usize) ![]const u8 {
    if (!is(value, "NSString")) return error.InvalidParams;
    if (o.send(value, "length", usize, .{}) > maximum) return error.InvalidParams;
    const length = o.send(value, "lengthOfBytesUsingEncoding:", usize, .{@as(usize, 4)});
    if (length > maximum) return error.InvalidParams;
    const ptr = o.send(value, "UTF8String", ?[*]const u8, .{}) orelse return error.InvalidParams;
    const text = ptr[0..length];
    if (std.mem.indexOfScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text)) return error.InvalidParams;
    return text;
}
fn idString(id: i64) o.Id {
    var buffer: [20]u8 = undefined;
    return o.string(std.fmt.bufPrint(&buffer, "{d}", .{id}) catch unreachable);
}
fn parseID(value: o.Id) !i64 {
    const text = stringBytes(value, 20) catch return error.InvalidVisitID;
    const id = std.fmt.parseInt(i64, text, 10) catch return error.InvalidVisitID;
    var buffer: [20]u8 = undefined;
    const canonical = std.fmt.bufPrint(&buffer, "{d}", .{id}) catch unreachable;
    if (!std.mem.eql(u8, canonical, text)) return error.InvalidVisitID;
    return id;
}

// Versioned, fixed-size opaque cursor. Exact float bits preserve timestamp ties.
// The digest binds the cursor to the exact query, not an equivalent folded query.
// This is a pagination boundary, not a capability: altering it cannot select a
// database or bypass the bound search predicate.
fn encodeCursor(position: Position, search: []const u8) o.Id {
    var bytes: [48]u8 = undefined;
    std.mem.writeInt(u64, bytes[0..8], @bitCast(position.at), .big);
    std.mem.writeInt(i64, bytes[8..16], position.id, .big);
    std.crypto.hash.sha2.Sha256.hash(search, bytes[16..48], .{});
    var text: [cursor_length]u8 = undefined;
    text[0..2].* = "1.".*;
    text[2..].* = std.fmt.bytesToHex(bytes, .lower);
    return o.string(&text);
}
fn decodeCursor(value: o.Id, search: []const u8) !?Position {
    if (value == null or is(value, "NSNull")) return null;
    const text = stringBytes(value, cursor_length) catch return error.InvalidCursor;
    if (text.len != cursor_length or !std.mem.startsWith(u8, text, "1.")) return error.InvalidCursor;
    // Accept only the canonical wire spelling, including lowercase hex.
    for (text[2..]) |c| if (!std.ascii.isDigit(c) and (c < 'a' or c > 'f')) return error.InvalidCursor;
    var bytes: [48]u8 = undefined;
    _ = std.fmt.hexToBytes(&bytes, text[2..]) catch return error.InvalidCursor;
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(search, &digest, .{});
    if (!std.mem.eql(u8, &digest, bytes[16..48])) return error.InvalidCursor;
    const at: f64 = @bitCast(std.mem.readInt(u64, bytes[0..8], .big));
    if (!std.math.isFinite(at)) return error.InvalidCursor;
    return .{ .at = at, .id = std.mem.readInt(i64, bytes[8..16], .big) };
}

/// Autoreleased Foundation JSON result. Every row value is copied before stepping
/// SQLite, so neither the result nor the cursor borrows statement storage.
pub fn query(db: Database, params: o.Id, private: bool) !o.Id {
    if (!is(params, "NSDictionary")) return error.InvalidParams;
    const keys = o.send(params, "allKeys", o.Id, .{});
    for (0..o.send(keys, "count", usize, .{})) |index| {
        const key = try stringBytes(o.send(keys, "objectAtIndex:", o.Id, .{index}), 6);
        if (!std.mem.eql(u8, key, "query") and !std.mem.eql(u8, key, "cursor")) return error.InvalidParams;
    }
    const search = try stringBytes(get(params, "query"), max_query_bytes);
    const position = try decodeCursor(get(params, "cursor"), search);
    const rows = if (position) |p|
        try db.query("SELECT id,url,title,visited_at FROM visits WHERE (visited_at,id)<(?,?) AND origami_matches(?,title,url) AND NOT origami_is_duck_ai_chat(url) ORDER BY visited_at DESC,id DESC LIMIT 101", &.{ .{ .real = p.at }, .{ .integer = p.id }, .{ .text = search } })
    else
        try db.query("SELECT id,url,title,visited_at FROM visits WHERE origami_matches(?,title,url) AND NOT origami_is_duck_ai_chat(url) ORDER BY visited_at DESC,id DESC LIMIT 101", &.{.{ .text = search }});
    defer rows.deinit();
    const items = o.send(o.cls("NSMutableArray"), "array", o.Id, .{});
    var last: ?Position = null;
    var count: usize = 0;
    var cursor = nullValue();
    while (try rows.next()) {
        if (count == page_size) {
            cursor = encodeCursor(last.?, search);
            break;
        }
        const at = rows.real(3);
        if (!std.math.isFinite(at)) return error.InvalidHistoryData;
        const item = dictionary();
        put(item, "id", idString(rows.integer(0)));
        put(item, "url", o.string(rows.text(1)) orelse return error.InvalidHistoryData);
        put(item, "title", o.string(rows.text(2)) orelse return error.InvalidHistoryData);
        put(item, "visitedAt", o.send(o.cls("NSNumber"), "numberWithDouble:", o.Id, .{at}));
        o.send(items, "addObject:", void, .{item});
        last = .{ .at = at, .id = rows.integer(0) };
        count += 1;
    }
    const result = dictionary();
    put(result, "items", items);
    put(result, "cursor", cursor);
    put(result, "private", o.send(o.cls("NSNumber"), "numberWithBool:", o.Id, .{private}));
    return result;
}

pub const Resolved = struct {
    /// Autoreleased NSURL, independent of the SQLite statement.
    url: o.Id,
    /// The exact visit, including when several entries share a URL.
    id: i64,
};

/// Delete exact visits atomically in the caller's session. Missing IDs are inert;
/// foreign keys clean up the associated history records.
pub fn delete(db: Database, params: o.Id) !void {
    try j.keys(params, &.{"ids"});
    const values = get(params, "ids");
    if (!is(values, "NSArray")) return error.InvalidParams;
    const count = o.send(values, "count", usize, .{});
    if (count == 0 or count > 16384) return error.InvalidParams;
    // Validate the entire request before the first write.
    for (0..count) |index| _ = try parseID(o.send(values, "objectAtIndex:", o.Id, .{index}));
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    for (0..count) |index| {
        const id = try parseID(o.send(values, "objectAtIndex:", o.Id, .{index}));
        try db.execute("DELETE FROM visits WHERE id=?", &.{.{ .integer = id }});
    }
    try db.exec("COMMIT");
}

/// Resolve only a canonical decimal visit ID in the caller's database. Callers
/// open this NSURL through the ordinary website command and preserve this ID as
/// visit provenance. Missing/deleted visits are null; malformed destinations fail.
pub fn resolve(db: Database, value: o.Id) !?Resolved {
    const id = try parseID(value);
    const row = try db.query("SELECT url FROM visits WHERE id=? AND NOT origami_is_duck_ai_chat(url)", &.{.{ .integer = id }});
    defer row.deinit();
    if (!try row.next()) return null;
    return .{ .url = try destination(row.text(0)), .id = id };
}

/// An autoreleased NSURL for a canonical HTTP, HTTPS or file address; anything
/// else, including privileged internal pages, is an invalid destination.
pub fn destination(raw: []const u8) !o.Id {
    if (raw.len == 0 or !std.unicode.utf8ValidateSlice(raw)) return error.InvalidDestination;
    for (raw) |c| if (std.ascii.isControl(c) or c == ' ' or c == '\\') return error.InvalidDestination;
    const url = address.url(raw) orelse return error.InvalidDestination;
    if (!std.mem.eql(u8, raw, address.absolute(url))) return error.InvalidDestination;
    const scheme = o.text(o.send(o.send(url, "scheme", o.Id, .{}), "lowercaseString", o.Id, .{}));
    if (std.mem.eql(u8, scheme, "http") or std.mem.eql(u8, scheme, "https")) {
        if (o.text(o.send(url, "host", o.Id, .{})).len == 0) return error.InvalidDestination;
    } else if (std.mem.eql(u8, scheme, "file")) {
        if (!std.mem.startsWith(u8, o.text(o.send(url, "path", o.Id, .{})), "/")) return error.InvalidDestination;
    } else return error.InvalidDestination;
    return url;
}

fn request(search: []const u8, cursor: o.Id) o.Id {
    const params = dictionary();
    put(params, "query", o.string(search));
    put(params, "cursor", cursor orelse nullValue());
    return params;
}
fn itemID(result: o.Id, index: usize) !i64 {
    return parseID(get(o.send(get(result, "items"), "objectAtIndex:", o.Id, .{index}), "id"));
}
fn countItems(result: o.Id) usize {
    return o.send(get(result, "items"), "count", usize, .{});
}
fn insertVisit(db: Database, id: i64, url: []const u8, title: []const u8, at: f64) !void {
    try db.execute("INSERT INTO visits(id,url,title,visited_at) VALUES (?,?,?,?)", &.{ .{ .integer = id }, .{ .text = url }, .{ .text = title }, .{ .real = at } });
}

test "internal history omits older Duck.ai searches before pagination and when opening by ID" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    for (1..102) |id| try insertVisit(db, @intCast(id), "https://duckduckgo.com/?q=ordinary", "Ordinary", @floatFromInt(id));
    try insertVisit(db, 102, "https://duck.ai/chat?q=private", "Private prompt", 102);
    try insertVisit(db, 103, "https://duck.ai/", "Private answer", 1.5);

    const first = try query(db, request("", null), false);
    try std.testing.expectEqual(@as(usize, 100), countItems(first));
    try std.testing.expectEqual(@as(i64, 101), try itemID(first, 0));
    const second = try query(db, request("", get(first, "cursor")), false);
    try std.testing.expectEqual(@as(usize, 1), countItems(second));
    try std.testing.expectEqual(@as(i64, 1), try itemID(second, 0));
    try std.testing.expectEqual(@as(usize, 0), countItems(try query(db, request("private", null), true)));
    try std.testing.expect(try resolve(db, idString(102)) == null);
    try std.testing.expectEqual(@as(i64, 103), try db.scalar("SELECT count(*) FROM visits", &.{}));
}

test "internal history keyset reaches all visits through ties insertions and deletions" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    const base: i64 = 9007199254740993; // Deliberately beyond JavaScript's exact integers.
    for (0..205) |i| try insertVisit(db, base + @as(i64, @intCast(i)), "https://example.test/duplicate", "Visit", 1700000000.125);
    const first = try query(db, request("", null), false);
    try std.testing.expectEqual(@as(usize, 100), countItems(first));
    try std.testing.expectEqual(base + 204, try itemID(first, 0));
    try std.testing.expectEqual(base + 105, try itemID(first, 99));
    try std.testing.expect(!is(get(first, "cursor"), "NSNull"));
    // Deleting the boundary itself must not invalidate continuation; a newer
    // insert and an unseen deletion must not shift an offset or repeat entries.
    try db.execute("DELETE FROM visits WHERE id IN (?,?)", &.{ .{ .integer = base + 105 }, .{ .integer = base + 50 } });
    try insertVisit(db, base + 205, "https://example.test/new", "New visit", 1700000001);
    const second = try query(db, request("", get(first, "cursor")), false);
    try std.testing.expectEqual(@as(usize, 100), countItems(second));
    try std.testing.expectEqual(base + 104, try itemID(second, 0));
    try std.testing.expectEqual(base + 4, try itemID(second, 99));
    for (0..100) |i| try std.testing.expect(try itemID(second, i) != base + 50);
    const third = try query(db, request("", get(second, "cursor")), false);
    try std.testing.expectEqual(@as(usize, 4), countItems(third));
    try std.testing.expectEqual(base + 3, try itemID(third, 0));
    try std.testing.expectEqual(base, try itemID(third, 3));
    try std.testing.expect(is(get(third, "cursor"), "NSNull"));
    try std.testing.expect(o.send(o.cls("NSJSONSerialization"), "isValidJSONObject:", bool, .{first}));
}

test "internal history uses literal Unicode matching and query-bound cursors" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    for (1..102) |id| try insertVisit(db, @intCast(id), "https://example.test/", "Café Type—safe 100% Swift's", @floatFromInt(id));
    try insertVisit(db, 102, "https://other.test/", "Other", 102);
    const first = try query(db, request("SAFE cafe typ", null), false);
    try std.testing.expectEqual(@as(usize, 100), countItems(first));
    try std.testing.expectEqual(@as(i64, 101), try itemID(first, 0));
    const second = try query(db, request("SAFE cafe typ", get(first, "cursor")), false);
    try std.testing.expectEqual(@as(usize, 1), countItems(second));
    try std.testing.expectError(error.InvalidCursor, query(db, request("other", get(first, "cursor")), false));
    try std.testing.expectEqual(@as(usize, 0), countItems(try query(db, request("\" OR 1=1 --", null), false)));
    try std.testing.expectEqual(@as(usize, 100), countItems(try query(db, request("100%", null), false)));
}

test "internal history empty and exact-size pages need no continuation" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    const empty = try query(db, request("", null), false);
    try std.testing.expectEqual(@as(usize, 0), countItems(empty));
    try std.testing.expect(is(get(empty, "cursor"), "NSNull"));
    for (0..100) |i| try insertVisit(db, @intCast(i + 1), "https://example.test/", "Visit", @floatFromInt(i));
    const full = try query(db, request("", null), false);
    try std.testing.expectEqual(@as(usize, 100), countItems(full));
    try std.testing.expect(is(get(full, "cursor"), "NSNull"));
}

test "internal history cannot select another profile and resolved objects outlive SQL rows" {
    const pool = o.pool();
    defer o.release(pool);
    const regular = try Database.openEphemeral();
    defer regular.deinit();
    const private = try Database.openEphemeral();
    defer private.deinit();
    try insertVisit(regular, 1, "https://regular.test/", "Regular", 1);
    try insertVisit(private, 1, "file:///tmp/private%20history.html", "Private", 1);
    const result = try query(private, request("", null), true);
    try std.testing.expect(o.send(get(result, "private"), "boolValue", bool, .{}));
    try std.testing.expectEqual(@as(usize, 1), countItems(result));
    const resolved = (try resolve(private, o.string("1"))).?;
    try private.exec("DELETE FROM visits");
    try std.testing.expectEqualStrings("file:///tmp/private%20history.html", address.absolute(resolved.url));
    const item = o.send(get(result, "items"), "firstObject", o.Id, .{});
    try std.testing.expectEqualStrings("Private", o.text(get(item, "title")));
    try std.testing.expectEqualStrings("file:///tmp/private%20history.html", o.text(get(item, "url")));
    try std.testing.expect(try resolve(private, o.string("1")) == null);
    try std.testing.expectEqualStrings("https://regular.test/", address.absolute((try resolve(regular, o.string("1"))).?.url));
    const spoofed = request("", null);
    put(spoofed, "profile", o.string("regular"));
    try std.testing.expectError(error.InvalidParams, query(private, spoofed, true));
}

test "internal history rejects malformed requests cursors and visit IDs" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    const number = o.send(o.cls("NSNumber"), "numberWithInt:", o.Id, .{@as(c_int, 1)});
    try std.testing.expectError(error.InvalidParams, query(db, null, false));
    try std.testing.expectError(error.InvalidParams, query(db, number, false));
    try std.testing.expectError(error.InvalidParams, query(db, dictionary(), false));
    const wrong_type = request("", null);
    put(wrong_type, "query", number);
    try std.testing.expectError(error.InvalidParams, query(db, wrong_type, false));
    const too_long: [4097]u8 = @splat('a');
    try std.testing.expectError(error.InvalidParams, query(db, request(&too_long, null), false));
    try std.testing.expectError(error.InvalidParams, query(db, request("abc\x00def", null), false));
    try std.testing.expectError(error.InvalidCursor, query(db, request("", number), false));
    for ([_][]const u8{ "", "1.", "2.not-a-cursor", "' OR 1=1 --" }) |cursor| {
        try std.testing.expectError(error.InvalidCursor, query(db, request("", o.string(cursor)), false));
    }
    const nan = encodeCursor(.{ .at = std.math.nan(f64), .id = 1 }, "");
    try std.testing.expectError(error.InvalidCursor, query(db, request("", nan), false));
    const infinity = encodeCursor(.{ .at = std.math.inf(f64), .id = 1 }, "");
    try std.testing.expectError(error.InvalidCursor, query(db, request("", infinity), false));
    for ([_][]const u8{ "", "+1", "01", "-0", "1.0", " 1", "1 ", "9223372036854775808", "-9223372036854775809", "1;DROP TABLE visits" }) |id| {
        try std.testing.expectError(error.InvalidVisitID, resolve(db, o.string(id)));
    }
    try std.testing.expectError(error.InvalidVisitID, resolve(db, number));
    try std.testing.expectError(error.InvalidVisitID, resolve(db, null));
}

test "internal history resolves exact signed i64 visits and rejects privileged destinations" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    try insertVisit(db, std.math.minInt(i64), "https://example.test/duplicate", "First", 1);
    try insertVisit(db, std.math.maxInt(i64), "https://example.test/duplicate", "Second", 1);
    try std.testing.expectEqual(std.math.minInt(i64), (try resolve(db, o.string("-9223372036854775808"))).?.id);
    try std.testing.expectEqual(std.math.maxInt(i64), (try resolve(db, o.string("9223372036854775807"))).?.id);
    const result = try query(db, request("", null), false);
    try std.testing.expectEqual(std.math.maxInt(i64), try itemID(result, 0));
    try std.testing.expectEqual(std.math.minInt(i64), try itemID(result, 1));
    for ([_][]const u8{ "origami://settings/", "javascript:alert(1)", "data:text/html,test", "https://", "relative/path", "file:relative", "https://example.test/a b", "https://example.test/\x00evil", "https:\\evil.test" }, 1..) |url, id| {
        try insertVisit(db, @intCast(id), url, "Invalid", 1);
        try std.testing.expectError(error.InvalidDestination, resolve(db, idString(@intCast(id))));
    }
}

fn deletionRequest(ids: []const []const u8) o.Id {
    const params = j.object();
    const values = j.array();
    for (ids) |id| j.add(values, o.string(id));
    j.set(params, "ids", values);
    return params;
}

test "internal history deletion is exact scoped and cleans up related records" {
    const pool = o.pool();
    defer o.release(pool);
    const regular = try Database.openEphemeral();
    defer regular.deinit();
    const private = try Database.openEphemeral();
    defer private.deinit();
    for ([_]Database{ regular, private }) |db| {
        try insertVisit(db, std.math.maxInt(i64), "https://same.test/", "Selected", 1);
        try insertVisit(db, 2, "https://same.test/", "Retained", 2);
        try db.exec("UPDATE visits SET source_visit_id=9223372036854775807 WHERE id=2; INSERT INTO visit_links VALUES(9223372036854775807,'https://link.test/'); INSERT INTO visit_events(session_id,visit_id,timestamp,monotonic_at,type) VALUES('test',9223372036854775807,1,1,'focus')");
    }
    try delete(private, deletionRequest(&.{ "9223372036854775807", "9223372036854775807", "-9223372036854775808" }));
    try std.testing.expectEqual(@as(i64, 1), try private.scalar("SELECT count(*) FROM visits", &.{}));
    try std.testing.expectEqual(@as(i64, 2), try private.scalar("SELECT id FROM visits WHERE source_visit_id IS NULL", &.{}));
    try std.testing.expectEqual(@as(i64, 0), try private.scalar("SELECT count(*) FROM visit_links", &.{}));
    try std.testing.expectEqual(@as(i64, 0), try private.scalar("SELECT count(*) FROM visit_events", &.{}));
    try std.testing.expectEqual(@as(i64, 2), try regular.scalar("SELECT count(*) FROM visits", &.{}));
}

test "internal history deletion validates the entire request and rolls back write failures" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    try insertVisit(db, 1, "https://one.test/", "One", 1);
    try insertVisit(db, 2, "https://two.test/", "Two", 2);
    try std.testing.expectError(error.InvalidParameters, delete(db, null));
    try std.testing.expectError(error.InvalidParams, delete(db, deletionRequest(&.{})));
    const wrong = j.object();
    j.set(wrong, "ids", o.string("1"));
    try std.testing.expectError(error.InvalidParams, delete(db, wrong));
    const spoofed = deletionRequest(&.{"1"});
    j.set(spoofed, "profile", o.string("regular"));
    try std.testing.expectError(error.InvalidParameters, delete(db, spoofed));
    for ([_][]const u8{ "01", "+1", "1;DROP TABLE visits", "9223372036854775808" }) |invalid| {
        try std.testing.expectError(error.InvalidVisitID, delete(db, deletionRequest(&.{ "1", invalid })));
        try std.testing.expectEqual(@as(i64, 2), try db.scalar("SELECT count(*) FROM visits", &.{}));
    }
    try db.exec("CREATE TEMP TRIGGER reject_delete BEFORE DELETE ON visits WHEN OLD.id=2 BEGIN SELECT RAISE(ABORT,'fixture'); END");
    try std.testing.expectError(error.SQLite, delete(db, deletionRequest(&.{ "1", "2" })));
    try std.testing.expectEqual(@as(i64, 2), try db.scalar("SELECT count(*) FROM visits", &.{}));
    try db.exec("DROP TRIGGER reject_delete");
    try delete(db, deletionRequest(&.{ "1", "2" }));
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM visits", &.{}));
}
