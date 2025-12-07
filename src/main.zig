const std = @import("std");

var stdin_buffer: [1024]u8 = undefined;
var stdin_reader = std.fs.File.stdin().readerStreaming(&stdin_buffer);
const stdin = &stdin_reader.interface;
var stdout_writer = std.fs.File.stdout().writerStreaming(&.{});
const stdout = &stdout_writer.interface;

const ControlFlow = enum {
    cont,
    brk,
};

const Error = error{} || std.Io.Writer.Error;

const CommandArgIterator = std.mem.SplitIterator(u8, .scalar);
const CommandExecutor = fn (args: *CommandArgIterator) Error!ControlFlow;
const BuiltinCommand = struct { []const u8, *const CommandExecutor };
const BuiltinCommandMap = std.StringHashMap(*const CommandExecutor);

var builtin_commands: BuiltinCommandMap = undefined;

fn executeEcho(args: *CommandArgIterator) Error!ControlFlow {
    try stdout.print("{s}\n", .{args.rest()});
    return .cont;
}

fn executeExit(args: *CommandArgIterator) Error!ControlFlow {
    _ = args;
    return .brk;
}

fn executeType(args: *CommandArgIterator) Error!ControlFlow {
    const query = args.next() orelse return .cont;
    if (builtin_commands.contains(query)) {
        try stdout.print("{s} is a shell builtin\n", .{query});
    } else {
        try stdout.print("{s}: not found\n", .{query});
    }
    return .cont;
}

pub fn main() !void {
    var global_arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer global_arena.deinit();

    const global_allocator = global_arena.allocator();

    builtin_commands = BuiltinCommandMap.init(global_allocator);

    try builtin_commands.put("echo", &executeEcho);
    try builtin_commands.put("exit", &executeExit);
    try builtin_commands.put("type", &executeType);

    while (true) {
        try stdout.print("$ ", .{});
        const input = try stdin.takeSentinel('\n');

        var args = std.mem.splitScalar(u8, input, ' ');
        const command = args.next() orelse continue;

        if (builtin_commands.get(command)) |builtin_command| {
            switch (try builtin_command(&args)) {
                .brk => break,
                .cont => continue,
            }
        } else {
            try stdout.print("{s}: command not found\n", .{input});
        }
    }
}
