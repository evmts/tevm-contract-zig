//! Test-only driver for trusted, generated comparison cases.
const std = @import("std");
const contract = @import("tevm_contract");
const Case = struct {
    reference: contract.Reference,
    signatures: ?[]const []const u8 = null,
    abi: ?[]const contract.abitype.Item = null,
    kind: contract.Kind,
    name: []const u8,
};

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    var buf: [4096]u8 = undefined;
    var stream = std.Io.File.stdin().readerStreaming(init.io, &buf);
    const data = try stream.interface.allocRemaining(a, .limited(8 * 1024 * 1024));
    const cases = try std.json.parseFromSliceLeaky([]const Case, a, data, .{});
    const out = std.Io.File.stdout();
    for (cases) |case| {
        var parsed = if (case.signatures) |s| try contract.abitype.parseAbi(init.gpa, s) else null;
        defer if (parsed) |*p| p.deinit();
        const items = if (parsed) |p| p.value else case.abi orelse return error.MissingAbi;
        var result = contract.select(init.gpa, case.reference, items, case.kind, case.name) catch |err| switch (err) {
            error.UnknownAction => {
                try out.writeStreamingAll(init.io, "null\n");
                continue;
            },
            else => return err,
        };
        defer result.deinit();
        const json = try result.toJson(init.gpa);
        defer init.gpa.free(json);
        try out.writeStreamingAll(init.io, json);
        try out.writeStreamingAll(init.io, "\n");
    }
}
