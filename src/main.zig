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

const Error = error{FileSystem} || std.fs.Dir.OpenError || std.process.GetCwdAllocError || std.Io.Writer.Error;

const CommandArgIterator = std.mem.SplitIterator(u8, .scalar);
const CommandExecutor = fn (args: *CommandArgIterator) Error!ControlFlow;
const BuiltinCommand = struct { []const u8, *const CommandExecutor };
const BuiltinCommandMap = std.StringHashMap(*const CommandExecutor);

var builtin_commands: BuiltinCommandMap = undefined;
var global_allocator: std.mem.Allocator = undefined;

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
        const maybe_file_path = findExecutable(global_allocator, query) catch null;

        if (maybe_file_path) |file_path| {
            defer global_allocator.free(file_path);
            try stdout.print("{s} is {s}\n", .{ query, file_path });
        } else {
            try stdout.print("{s}: not found\n", .{query});
        }
    }
    return .cont;
}

fn executePwd(args: *CommandArgIterator) Error!ControlFlow {
    _ = args;
    const cwd =
        try std.process.getCwdAlloc(global_allocator);
    try stdout.print("{s}\n", .{cwd});
    return .cont;
}

fn executeCd(args: *CommandArgIterator) Error!ControlFlow {
    const destination, const allocated = dest: {
        const dest_arg = args.next() orelse return .cont;
        if (!std.mem.eql(u8, dest_arg, "~")) {
            break :dest .{ dest_arg, false };
        }

        const home = std.process.getEnvVarOwned(global_allocator, "HOME") catch unreachable;
        break :dest .{ home, true };
    };
    defer if (allocated) global_allocator.free(destination);

    const dir = std.fs.cwd().openDir(destination, .{}) catch |err| switch (err) {
        error.FileNotFound => {
            try stdout.print("cd: {s}: No such file or directory\n", .{destination});
            return .cont;
        },
        else => {
            try stdout.print("cd: {s}: Unexpected error: {s}\n", .{ destination, @errorName(err) });
            return .cont;
        },
    };
    try dir.setAsCwd();
    return .cont;
}

fn findExecutable(allocator: std.mem.Allocator, name: []const u8) !?[]u8 {
    const path_var = try std.process.getEnvVarOwned(allocator, "PATH");
    defer allocator.free(path_var);
    var path_iter = std.mem.splitScalar(u8, path_var, ':');
    while (path_iter.next()) |path| {
        const file_path = try std.fs.path.join(allocator, &[_][]const u8{ path, name });
        errdefer allocator.free(file_path);
        std.posix.access(file_path, std.posix.X_OK) catch continue;
        return file_path;
    }

    return null;
}

pub fn main() !void {
    var global_arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer global_arena.deinit();

    global_allocator = global_arena.allocator();

    builtin_commands = BuiltinCommandMap.init(global_allocator);

    try builtin_commands.put("cd", &executeCd);
    try builtin_commands.put("echo", &executeEcho);
    try builtin_commands.put("exit", &executeExit);
    try builtin_commands.put("pwd", &executePwd);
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
            const maybe_file_path = findExecutable(global_allocator, command) catch continue;

            if (maybe_file_path) |file_path| {
                defer global_allocator.free(file_path);
                var list = std.ArrayList([]const u8).empty;
                defer list.deinit(global_allocator);

                try list.append(global_allocator, command);
                while (args.next()) |slice| {
                    try list.append(global_allocator, slice);
                }
                var child = std.process.Child.init(list.items, global_allocator);
                child.stdin_behavior = .Inherit;
                child.stdout_behavior = .Inherit;
                child.stderr_behavior = .Inherit;
                _ = try child.spawnAndWait();
            } else {
                try stdout.print("{s}: command not found\n", .{command});
                continue;
            }
        }
    }
}
