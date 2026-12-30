const std = @import("std");
const contract = @import("tevm_contract");

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    var token = try contract.abitype.parseAbi(allocator, &.{
        "function balanceOf(address owner) view returns (uint256)",
        "function transfer(address to, uint256 amount) returns (bool)",
        "error Frozen(address owner)",
    });
    defer token.deinit();
    var read = try contract.select(allocator, .workspace_2_0_0, token.value, .read, "balanceOf");
    defer read.deinit();
    const json = try read.toJson(allocator);
    defer allocator.free(json);
    try std.Io.File.stdout().writeStreamingAll(init.io, json);
    try std.Io.File.stdout().writeStreamingAll(init.io, "\n");
}
