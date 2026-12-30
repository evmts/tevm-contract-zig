const std = @import("std");
const t = std.testing;
const contract = @import("root.zig");
const select = contract.select;
const abi = contract.abitype;
const a = t.allocator;

const sample: []const []const u8 = &.{
    "error Paused()",
    "function quote() view returns (uint256)",
    "event quote(address indexed owner)",
    "function quote(bytes memo) payable",
    "function unrelated() view",
    "function quote(uint256 n) pure returns (uint256)",
    "error Expired(uint256 time)",
    "event quote(bytes32 id)",
    "function quote(address owner)",
};

test "reads group overloads first and append custom errors in source order" {
    var input = try abi.parseAbi(a, sample);
    defer input.deinit();
    var selected = try select(a, .workspace_2_0_0, input.value, .read, "quote");
    defer selected.deinit();
    const result = selected.value;
    try t.expectEqualStrings("quote", result.functionName.?);
    try t.expect(result.eventName == null);
    try t.expectEqual(4, result.abi.len);
    try t.expectEqualStrings("view", result.abi[0].stateMutability.?);
    try t.expectEqualStrings("pure", result.abi[1].stateMutability.?);
    try t.expectEqualStrings("Paused", result.abi[2].name.?);
    try t.expectEqualStrings("Expired", result.abi[3].name.?);
    try t.expectEqual(2, result.humanReadableAbi.len);
    try t.expectEqualStrings(sample[1], result.humanReadableAbi[0]);
    try t.expectEqualStrings(sample[5], result.humanReadableAbi[1]);
}

test "both write groups keep every overload but the published display takes the last" {
    var input = try abi.parseAbi(a, sample);
    defer input.deinit();
    inline for (.{ .workspace_2_0_0, .npm_1_0_1 }) |ref| {
        var selected = try select(a, ref, input.value, .write, "quote");
        defer selected.deinit();
        const result = selected.value;
        try t.expectEqual(4, result.abi.len);
        try t.expectEqualStrings("payable", result.abi[0].stateMutability.?);
        try t.expectEqualStrings("nonpayable", result.abi[1].stateMutability.?);
        const sigs = result.humanReadableAbi;
        try t.expectEqual(if (ref == .npm_1_0_1) 1 else 2, sigs.len);
        try t.expectEqualStrings(sample[8], sigs[sigs.len - 1]);
    }
}

test "event subscriptions never include custom errors" {
    var input = try abi.parseAbi(a, sample);
    defer input.deinit();
    var old = try select(a, .npm_1_0_1, input.value, .event, "quote");
    defer old.deinit();
    var current = try select(a, .workspace_2_0_0, input.value, .event, "quote");
    defer current.deinit();
    try t.expectEqual(1, old.value.abi.len);
    try t.expectEqualStrings(sample[7], old.value.humanReadableAbi[0]);
    try t.expectEqual(2, current.value.abi.len);
    try t.expect(current.value.abi[0].inputs.?[0].indexed.?);
    try t.expect(current.value.functionName == null);
    try t.expectEqualStrings("quote", current.value.eventName.?);
}

test "unknown and wrong-group names do not create actions from errors alone" {
    var input = try abi.parseAbi(a, sample);
    defer input.deinit();
    for ([_][]const u8{ "Paused", "Quote", "unrelated", "toString" }) |name| {
        try t.expectError(error.UnknownAction, select(a, .npm_1_0_1, input.value, .write, name));
    }
    try t.expectError(error.InvalidIdentifier, select(a, .npm_1_0_1, input.value, .read, ""));
    try t.expectError(error.UnknownAction, select(a, .workspace_2_0_0, &.{}, .event, "Transfer"));
}

test "a structured function needs a known mutability" {
    const f: abi.Item = .{ .name = "run", .type = "function" };
    try t.expectError(error.InvalidModifier, select(a, .workspace_2_0_0, &.{f}, .write, "run"));
    var invalid = f;
    invalid.stateMutability = "other";
    try t.expectError(error.InvalidModifier, select(a, .workspace_2_0_0, &.{invalid}, .read, "run"));
}

test "oversized lists are rejected before selecting or allocating" {
    const many = try a.alloc(abi.Item, abi.Limits.declarations + 1);
    defer a.free(many);
    @memset(many, .{ .name = "Mint", .type = "event", .inputs = &.{} });
    try t.expectError(error.LimitExceeded, select(t.failing_allocator, .workspace_2_0_0, many, .event, "Mint"));
}

test "a malformed error cannot appear in an otherwise valid function action" {
    const items = [_]abi.Item{
        .{ .name = "run", .type = "function", .stateMutability = "payable", .inputs = &.{}, .outputs = &.{} },
        .{ .name = "Failure", .type = "error" },
    };
    try t.expectError(error.InvalidItem, select(a, .workspace_2_0_0, &items, .write, "run"));
}

test "function names can also be object property names" {
    var input = try abi.parseAbi(a, &.{
        "function __proto__(bytes32 id) view returns (bool)",
        "function toString() pure returns (string)",
    });
    defer input.deinit();
    for ([_][]const u8{ "__proto__", "toString" }) |name| {
        var result = try select(a, .workspace_2_0_0, input.value, .read, name);
        defer result.deinit();
        try t.expectEqualStrings(name, result.value.functionName.?);
    }
}

fn exercise(allocator: std.mem.Allocator, items: []const abi.Item, ref: contract.Reference, kind: contract.Kind) !void {
    var result = try select(allocator, ref, items, kind, "quote");
    defer result.deinit();
    const json = try result.toJson(allocator);
    defer allocator.free(json);
    try t.expectEqual(kind != .event, std.mem.find(u8, json, "Expired") != null);
    try t.expectEqual(kind == .event, std.mem.find(u8, json, "eventName") != null);
}

test "selection and serialization release partial results at every allocation failure" {
    var input = try abi.parseAbi(a, sample);
    defer input.deinit();
    for (std.enums.values(contract.Reference)) |ref| {
        for (std.enums.values(contract.Kind)) |kind| {
            try t.checkAllAllocationFailures(a, exercise, .{ input.value, ref, kind });
        }
    }
}

test "structured events keep the anonymous flag even though signatures omit it" {
    const events = [_]abi.Item{
        .{ .name = "Mint", .type = "event", .anonymous = true, .inputs = &.{} },
    };
    var selection = try select(a, .workspace_2_0_0, &events, .event, "Mint");
    defer selection.deinit();
    try t.expectEqual(true, selection.value.abi[0].anonymous);
    try t.expectEqualStrings("event Mint()", selection.value.humanReadableAbi[0]);
    try t.expectEqual(true, events[0].anonymous);
}
