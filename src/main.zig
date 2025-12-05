const std = @import("std");

var stdin_buffer: [1024]u8 = undefined;
var stdin_reader = std.fs.File.stdin().readerStreaming(&stdin_buffer);
const stdin = &stdin_reader.interface;
var stdout_writer = std.fs.File.stdout().writerStreaming(&.{});
const stdout = &stdout_writer.interface;

pub fn main() !void {
    while (true) {
        try stdout.print("$ ", .{});
        const input = try stdin.takeSentinel('\n');

        var args = std.mem.splitScalar(u8, input, ' ');
        const command = args.next() orelse continue;

        if (std.mem.eql(u8, command, "exit")) {
            break;
        } else if (std.mem.eql(u8, command, "echo")) {
            try stdout.print("{s}\n", .{args.rest()});
        } else {
            try stdout.print("{s}: command not found\n", .{input});
        }
    }
}
