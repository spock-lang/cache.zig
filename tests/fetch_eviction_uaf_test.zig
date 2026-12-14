const std = @import("std");
const cache = @import("cache");

const Allocator = std.mem.Allocator;

const FetchReproValue = struct {
    id: u32,
    s: u32,
    removed: *bool,
    data: []const u8,

    pub fn size(self: FetchReproValue) u32 {
        return self.s;
    }

    pub fn removedFromCache(self: FetchReproValue, allocator: Allocator) void {
        self.removed.* = true;
        allocator.free(self.data);
    }
};

const FetchReproCtx = struct {
    id: u32,
    s: u32,
    removed: *bool,
};

fn loadFetchReproValue(ctx: FetchReproCtx, _: []const u8) !?FetchReproValue {
    return .{
        .id = ctx.id,
        .s = ctx.s,
        .removed = ctx.removed,
        .data = try std.testing.allocator.dupe(u8, "payload"),
    };
}

test "cache: fetch entry remains valid when put evicts it" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    // max_size = 5, shrink_ratio = 0.2 => target_size = 4.
    var c = try cache.StringCache(FetchReproValue).init(io, allocator, .{
        .max_size = 5,
        .segment_count = 1,
        .shrink_ratio = 0.2,
    });
    defer c.deinit();

    // Case 1: valid entry with size == max_size (5 > target_size 4) fetched into non-empty cache.
    var k1_removed = false;
    try c.put("k1", .{
        .id = 1,
        .s = 1,
        .removed = &k1_removed,
        .data = try allocator.dupe(u8, "first"),
    }, .{});

    var k2_removed = false;
    const e2 = (try c.fetch(FetchReproCtx, "k2", loadFetchReproValue, .{
        .id = 2,
        .s = 5,
        .removed = &k2_removed,
    }, .{})).?;
    // Entry returned by fetch() must still be alive until caller calls release().
    try std.testing.expectEqual(false, k2_removed);
    try std.testing.expectEqual(@as(u32, 2), e2.value.id);
    try std.testing.expectEqualStrings("payload", e2.value.data);
    e2.release();
    try std.testing.expectEqual(true, k2_removed);

    // Case 2: fetched value whose dynamic V.size() exceeds max_size (empty cache).
    var k3_removed = false;
    const e3 = (try c.fetch(FetchReproCtx, "k3", loadFetchReproValue, .{
        .id = 3,
        .s = 6,
        .removed = &k3_removed,
    }, .{})).?;
    try std.testing.expectEqual(false, k3_removed);
    try std.testing.expectEqual(@as(u32, 3), e3.value.id);
    try std.testing.expectEqualStrings("payload", e3.value.data);
    e3.release();
    try std.testing.expectEqual(true, k3_removed);
}
