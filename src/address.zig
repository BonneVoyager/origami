//! URL helpers shared across the app: parsing, origins and loopback rewriting.
//! Interpreting typed omnibox text lives in omnibox/input.zig.
const std = @import("std");
const o = @import("objc.zig");
const Id = o.Id;

extern "c" fn inet_aton([*:0]const u8, *u32) c_int;

/// WebKit refuses every load of the unspecified address (0.0.0.0, [::]) so
/// pages cannot reach local services through it. Like Chrome, an address the
/// user typed or opened from another app still reaches the local server: the
/// OS would route it to loopback anyway. Page-initiated loads stay blocked.
pub fn loopback(value: Id) Id {
    const scheme = o.text(o.send(value, "scheme", Id, .{}));
    if (!std.ascii.eqlIgnoreCase(scheme, "http") and !std.ascii.eqlIgnoreCase(scheme, "https")) return value;
    const components = o.send(o.cls("NSURLComponents"), "componentsWithURL:resolvingAgainstBaseURL:", Id, .{ value, false });
    if (components == null) return value;
    const host = o.text(o.send(value, "host", Id, .{}));
    var buffer: [64]u8 = undefined;
    const replacement = if (std.Io.net.Ip6Address.parse(host, 0)) |ip6|
        (if (std.mem.allEqual(u8, &ip6.bytes, 0)) "[::1]" else return value)
    else |_| ipv4: {
        // WebKit's URL parser reads "0", "0x0" and "0.0" as 0.0.0.0, as inet_aton does.
        const name = std.mem.trimEnd(u8, host, ".");
        if (name.len == 0 or name.len >= buffer.len) return value;
        @memcpy(buffer[0..name.len], name);
        buffer[name.len] = 0;
        var address: u32 = undefined;
        if (inet_aton(buffer[0..name.len :0], &address) == 0 or address != 0) return value;
        break :ipv4 "127.0.0.1";
    };
    const string = o.send(components, "string", Id, .{});
    const range = o.send(components, "rangeOfHost", o.Range, .{});
    if (range.location == std.math.maxInt(isize)) return value;
    const rewritten = o.send(string, "stringByReplacingCharactersInRange:withString:", Id, .{ range, o.string(replacement) });
    return o.send(o.cls("NSURL"), "URLWithString:", Id, .{rewritten}) orelse value;
}
pub fn url(text: []const u8) Id {
    return o.send(o.cls("NSURL"), "URLWithString:", Id, .{o.string(text)});
}
pub fn absolute(value: Id) []const u8 {
    return o.text(o.send(value, "absoluteString", Id, .{}));
}
/// Duck.ai can replace a prompt URL with a conversation URL and put the
/// question in the title. Recognize the site even after that change, and
/// only the chat routes on DuckDuckGo's shared search host.
pub fn isDuckAIChat(raw: []const u8) bool {
    const uri = std.Uri.parse(raw) catch return false;
    if (!std.ascii.eqlIgnoreCase(uri.scheme, "https") and !std.ascii.eqlIgnoreCase(uri.scheme, "http")) return false;
    var buffer: [32]u8 = undefined;
    const host = (uri.host orelse return false).toRaw(&buffer) catch return false;
    const name = std.mem.trimEnd(u8, host, ".");
    if (std.ascii.eqlIgnoreCase(name, "duck.ai") or std.ascii.eqlIgnoreCase(name, "www.duck.ai")) return true;
    if (!std.ascii.eqlIgnoreCase(name, "duckduckgo.com") and !std.ascii.eqlIgnoreCase(name, "www.duckduckgo.com")) return false;
    const path = uri.path.percent_encoded;
    if (std.mem.eql(u8, path, "/chat") or std.mem.startsWith(u8, path, "/chat/")) return true;
    const query = uri.query orelse return false;
    var items = std.mem.splitScalar(u8, query.percent_encoded, '&');
    while (items.next()) |item| if (std.mem.eql(u8, item, "ia=chat")) return true;
    return false;
}
pub fn origin(value: Id) Id {
    const scheme = o.send(o.send(value, "scheme", Id, .{}), "lowercaseString", Id, .{});
    const s = o.text(scheme);
    if (!std.mem.eql(u8, s, "http") and !std.mem.eql(u8, s, "https")) return null;
    const host = o.text(o.send(o.send(value, "host", Id, .{}), "lowercaseString", Id, .{}));
    if (host.len == 0) return null;
    const port = o.send(o.send(value, "port", Id, .{}), "integerValue", isize, .{});
    const standard = port == 0 or (port == 80 and std.mem.eql(u8, s, "http")) or (port == 443 and std.mem.eql(u8, s, "https"));
    var buf: [4096]u8 = undefined;
    const ipv6 = std.mem.indexOfScalar(u8, host, ':') != null and !std.mem.startsWith(u8, host, "[");
    const base = std.fmt.bufPrint(&buf, "{s}://{s}{s}{s}", .{ s, if (ipv6) "[" else "", host, if (ipv6) "]" else "" }) catch return null;
    if (standard) return o.string(base);
    const suffix = std.fmt.bufPrint(buf[base.len..], ":{d}", .{port}) catch return null;
    return o.string(buf[0 .. base.len + suffix.len]);
}
pub fn secure(value: Id) bool {
    const scheme = o.text(o.send(value, "scheme", Id, .{}));
    const host = o.text(o.send(o.send(value, "host", Id, .{}), "lowercaseString", Id, .{}));
    return host.len > 0 and (std.ascii.eqlIgnoreCase(scheme, "https") or (std.ascii.eqlIgnoreCase(scheme, "http") and
        (std.mem.eql(u8, host, "localhost") or std.mem.endsWith(u8, host, ".localhost") or std.mem.eql(u8, host, "127.0.0.1") or std.mem.eql(u8, host, "::1"))));
}
/// The page travels without encryption between this Mac and another computer,
/// so anyone on the way can read or change it. A server on this Mac is not
/// marked, whichever of its own addresses it answers on.
pub fn unencrypted(value: Id) bool {
    if (!std.ascii.eqlIgnoreCase(o.text(o.send(value, "scheme", Id, .{})), "http") or secure(value)) return false;
    const ip = std.Io.net.Ip4Address.parse(o.text(o.send(value, "host", Id, .{})), 0) catch return true;
    return ip.bytes[0] != 127;
}

fn privateIp4(b: [4]u8) bool {
    return b[0] == 0 or b[0] == 10 or b[0] == 127 or (b[0] == 100 and b[1] & 0xc0 == 64) or (b[0] == 169 and b[1] == 254) or
        (b[0] == 172 and b[1] & 0xf0 == 16) or (b[0] == 192 and b[1] == 168);
}
/// Whether `value` names this Mac or a place on the network around it, rather
/// than one on the internet: a loopback, private or link-local address, or a
/// name only a local network resolves. What listens there often trusts
/// whatever reaches it, so Origami does not go there on a page's word.
/// A name that resolves to such an address is not recognised: the server it
/// reaches is told that name, which is not its own.
pub fn local(value: Id) bool {
    var host = std.mem.trimEnd(u8, o.text(o.send(o.send(value, "host", Id, .{}), "lowercaseString", Id, .{})), ".");
    if (host.len >= 2 and host[0] == '[' and host[host.len - 1] == ']') host = host[1 .. host.len - 1];
    if (host.len == 0) return true;
    if (std.Io.net.Ip6Address.parse(host, 0)) |ip| {
        const b = ip.bytes;
        if (std.mem.allEqual(u8, b[0..15], 0) and b[15] <= 1) return true;
        if (b[0] & 0xfe == 0xfc or (b[0] == 0xfe and b[1] & 0xc0 == 0x80)) return true;
        // An IPv4 address written as an IPv6 one.
        return std.mem.allEqual(u8, b[0..10], 0) and b[10] == 0xff and b[11] == 0xff and privateIp4(b[12..16].*);
    } else |_| {}
    if (std.Io.net.Ip4Address.parse(host, 0)) |ip| return privateIp4(ip.bytes) else |_| {}
    const label = host[if (std.mem.lastIndexOfScalar(u8, host, '.')) |dot| dot + 1 else 0..];
    // A last label that is a number makes the host an address, in one of the
    // spellings a URL parser reads as one ("127.1", "0x7f.1", "2130706433").
    if (std.ascii.isDigit(label[0])) return true;
    if (label.len == host.len) return true;
    inline for (.{ "localhost", "local", "internal", "lan", "home", "corp", "intranet" }) |suffix| if (std.mem.eql(u8, label, suffix)) return true;
    return std.mem.endsWith(u8, host, ".home.arpa");
}

test "local addresses are this Mac's, a private network's, and names only such a network resolves" {
    const p = o.pool();
    defer o.release(p);
    inline for (.{
        "http://127.0.0.1:8123/x",     "http://127.8.9.1/",          "http://localhost:3000/", "http://LOCALHOST./",         "http://app.localhost/",
        "http://10.1.2.3/",            "http://172.16.0.1/",         "http://172.31.255.1/",   "http://192.168.1.1/",        "http://169.254.169.254/",
        "http://100.64.0.1/",          "http://0.0.0.0/",            "http://[::1]:9/",        "http://[::]/",               "http://[fe80::1]/",
        "http://[fd12:3456::1]/",      "http://[::ffff:127.0.0.1]/", "http://printer.local/",  "http://nas.lan/",            "http://intranet/",
        "http://router.home.arpa/",    "http://127.1/",              "http://2130706433/",     "http://0x7f.0.0.1/",         "http://build.internal/",
    }) |text| try std.testing.expect(local(url(text)));
    inline for (.{
        "https://example.com/favicon.ico", "https://cdn.example.net:8443/i.png", "http://8.8.8.8/",      "http://172.32.0.1/", "http://192.169.1.1/",
        "http://100.128.0.1/",             "https://[2606:4700::1111]/",         "https://localhost.example.com/", "https://local.example/", "https://1password.com/",
    }) |text| try std.testing.expect(!local(url(text)));
}

test "Duck.ai chat history matches the site and DuckDuckGo chat routes only" {
    for ([_][]const u8{
        "https://duck.ai/chat?q=private&bang=true&prompt=1",
        "https://DUCK.AI.:443/chat#thread",
        "http://www.duck.ai/",
        "https://duck.ai/?q=private",
        "https://duckduckgo.com/?q=private&ia=chat&duckai=1",
        "https://www.duckduckgo.com/chat",
    }) |raw| try std.testing.expect(isDuckAIChat(raw));
    for ([_][]const u8{
        "https://duckduckgo.com/?q=duck.ai",
        "https://duckduckgo.com/?q=ia=chat&ia=web",
        "https://duckduckgo.com/chatting",
        "https://duck.ai.example.org/chat?q=private",
        "https://duck.ai@example.org/chat",
        "https://example.org/?next=https://duck.ai/chat",
        "file:///duck.ai/chat",
    }) |raw| try std.testing.expect(!isDuckAIChat(raw));
}

test "loopback rewrites only unspecified http hosts" {
    const p = o.pool();
    defer o.release(p);
    try std.testing.expectEqualStrings("http://127.0.0.1:4010/", absolute(loopback(url("http://0.0.0.0:4010/"))));
    try std.testing.expectEqualStrings("http://[::1]:80/a", absolute(loopback(url("http://[::]:80/a"))));
    for ([_][]const u8{ "http://0.0.0.1/", "http://10.0.0.0/", "http://[::2]/", "http://example.com/0.0.0.0", "file:///0.0.0.0", "http://0.example/" }) |text|
        try std.testing.expectEqualStrings(text, absolute(loopback(url(text))));
}

test "origins normalize ports case and IPv6; insecure origins stay denied" {
    const p = o.pool();
    defer o.release(p);
    try std.testing.expectEqualStrings("https://example.com", o.text(origin(url("https://Example.COM:443/a"))));
    try std.testing.expectEqualStrings("http://[::1]:8080", o.text(origin(url("http://[::1]:8080/a"))));
    try std.testing.expect(secure(url("https://example.com")));
    try std.testing.expect(secure(url("http://sub.localhost")));
    try std.testing.expect(!secure(url("http://example.com")));
    try std.testing.expect(origin(url("file:///tmp/a")) == null);
    // Only HTTP to another computer is marked: a file or this Mac's own server is not.
    for ([_][]const u8{ "http://example.com/a", "HTTP://Example.com", "http://192.168.1.1/", "http://nas.lan:8080/" }) |text| try std.testing.expect(unencrypted(url(text)));
    for ([_][]const u8{ "https://example.com/", "http://localhost:3000/", "http://app.localhost/", "http://127.0.0.1:8000/", "http://127.0.0.2/", "http://[::1]/", "file:///tmp/a", "about:blank", "data:text/html,a" }) |text| try std.testing.expect(!unencrypted(url(text)));
}
