//! Route Tevm functions and events by name. Argument-based selection of
//! a single overload belongs to the caller's ABI encoder.
const std = @import("std");
pub const abitype = @import("abitype");
const Item = abitype.Item;
const Text = []const u8;
const Allocator = std.mem.Allocator;

/// Choose by the caller's lockfile. The registry release retains only the
/// last matching event and the final human-readable function signature.
pub const Reference = enum { npm_1_0_1, workspace_2_0_0 };
pub const Kind = enum { read, write, event };

/// ABI fields shared by Tevm actions before binding an address or arguments.
pub const Action = struct {
    functionName: ?Text = null,
    eventName: ?Text = null,
    abi: []const Item,
    humanReadableAbi: []const Text,
};

/// Owns the top-level arrays and display signatures. ABI names, input and
/// output types, and nested components borrow from the caller's ABI.
pub const Selection = abitype.Parsed(Action);

/// The result owns its slices and borrows strings and parameter lists from
/// the structured ABI. Keep items alive until after result.deinit().
/// Use abitype.parseAbi or pass an already validated ABI.
pub fn select(a: Allocator, reference: Reference, items: []const Item, kind: Kind, name: Text) !Selection {
    if (items.len > abitype.Limits.declarations) return error.LimitExceeded;
    if (name.len == 0) return error.InvalidIdentifier;
    var arena = std.heap.ArenaAllocator.init(a);
    errdefer arena.deinit();
    const inner = arena.allocator();
    var matches: std.ArrayList(Item) = .empty;
    const legacy = reference == .npm_1_0_1;
    for (items) |item| {
        if (!same(item.name orelse continue, name)) continue;
        if (kind == .event) {
            if (!same(item.type, "event")) continue;
            if (legacy) matches.clearRetainingCapacity();
        } else {
            if (!same(item.type, "function")) continue;
            const state = item.stateMutability orelse return error.InvalidModifier;
            const group: Kind = if (same(state, "view") or same(state, "pure"))
                .read
            else if (same(state, "nonpayable") or same(state, "payable"))
                .write
            else
                return error.InvalidModifier;
            if (kind != group) continue;
        }
        try matches.append(inner, item);
    }
    const count = matches.items.len;
    if (count == 0) return error.UnknownAction;

    // Errors follow the functions in declaration order, but are absent
    // from the displayed signatures and from event subscriptions.
    if (kind != .event) {
        for (items) |item| {
            if (same(item.type, "error")) try matches.append(inner, item);
        }
    }
    // Solidity signatures cannot express anonymous events. Tevm displays
    // the signature but keeps the actual flag on the structured event.
    // Project only the display copy so subscribers still have the flag.
    const display = if (kind == .event) try a.dupe(Item, matches.items) else matches.items;
    defer if (kind == .event) a.free(display);
    if (kind == .event) {
        for (display) |*event| event.anonymous = null;
    }
    var formatted = try abitype.formatAbi(a, display);
    defer formatted.deinit();
    const first = if (legacy) count - 1 else 0;
    const signatures = try inner.alloc(Text, count - first);
    for (formatted.value[first..count], signatures) |source, *dest| dest.* = try inner.dupe(u8, source);
    const matched_name = matches.items[0].name;
    return .{
        .arena = arena,
        .value = .{
            .functionName = if (kind == .event) null else matched_name,
            .eventName = if (kind == .event) matched_name else null,
            .abi = matches.items,
            .humanReadableAbi = signatures,
        },
    };
}

fn same(a: Text, b: Text) bool {
    return std.mem.eql(u8, a, b);
}

test {
    _ = @import("tests.zig");
}
