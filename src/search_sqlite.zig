//! SQLite owns filtering/ordering; cached query state and Unicode matching are Zig.
const std = @import("std");
const address = @import("address.zig");
const Matcher = @import("search.zig").Matcher;
const allocator = if (@import("builtin").is_test) std.testing.allocator else std.heap.c_allocator;
const Context = opaque {};
const Value = opaque {};
extern "c" fn sqlite3_create_function_v2(*anyopaque, [*:0]const u8, c_int, c_int, ?*anyopaque, *const fn (?*Context, c_int, [*]?*Value) callconv(.c) void, ?*anyopaque, ?*anyopaque, ?*anyopaque) c_int;
extern "c" fn sqlite3_value_text(?*Value) ?[*]const u8;
extern "c" fn sqlite3_value_bytes(?*Value) c_int;
extern "c" fn sqlite3_result_int(?*Context, c_int) void;
extern "c" fn sqlite3_result_error_nomem(?*Context) void;
extern "c" fn sqlite3_result_error(?*Context, [*:0]const u8, c_int) void;
extern "c" fn sqlite3_get_auxdata(?*Context, c_int) ?*anyopaque;
extern "c" fn sqlite3_set_auxdata(?*Context, c_int, *anyopaque, *const fn (?*anyopaque) callconv(.c) void) void;
pub var test_creations: usize = 0;
pub var test_destructions: usize = 0;
pub var test_calls: usize = 0;
pub fn register(connection: *anyopaque) !void {
    if (sqlite3_create_function_v2(connection, "origami_matches", 3, 1 | 0x800, null, match, null, null, null) != 0) return error.SQLite;
    if (sqlite3_create_function_v2(connection, "origami_is_duck_ai_chat", 1, 1 | 0x800, null, isDuckAIChat, null, null, null) != 0) return error.SQLite;
}
/// Older profiles may already contain chat visits. Apply the same rule as
/// new visits before pagination, without deleting the user's saved data.
fn isDuckAIChat(context: ?*Context, _: c_int, args: [*]?*Value) callconv(.c) void {
    sqlite3_result_int(context, @intFromBool(address.isDuckAIChat(bytes(args[0]))));
}
fn bytes(value: ?*Value) []const u8 {
    const data = sqlite3_value_text(value) orelse return "";
    return data[0..@intCast(sqlite3_value_bytes(value))];
}
fn destroy(raw: ?*anyopaque) callconv(.c) void {
    const matcher: *Matcher = @ptrCast(@alignCast(raw.?));
    matcher.deinit();
    allocator.destroy(matcher);
    if (@import("builtin").is_test) test_destructions += 1;
}
fn fail(context: ?*Context, err: anyerror) void {
    if (err == error.OutOfMemory) sqlite3_result_error_nomem(context) else sqlite3_result_error(context, "Invalid UTF-8 in search data", -1);
}
fn match(context: ?*Context, _: c_int, args: [*]?*Value) callconv(.c) void {
    if (@import("builtin").is_test) test_calls += 1;
    const existing = sqlite3_get_auxdata(context, 0);
    const matcher: *Matcher = if (existing) |raw| @ptrCast(@alignCast(raw)) else blk: {
        const owned = allocator.create(Matcher) catch {
            sqlite3_result_error_nomem(context);
            return;
        };
        owned.* = Matcher.init(allocator, bytes(args[0])) catch |err| {
            allocator.destroy(owned);
            fail(context, err);
            return;
        };
        if (@import("builtin").is_test) test_creations += 1;
        break :blk owned;
    };
    const result = matcher.matches(bytes(args[1]), bytes(args[2])) catch |err| {
        if (existing == null) destroy(matcher);
        fail(context, err);
        return;
    };
    sqlite3_result_int(context, @intFromBool(result));
    // SQLite may destroy this immediately (e.g. OOM). Never access it after handing it over.
    if (existing == null) sqlite3_set_auxdata(context, 0, matcher, destroy);
}
