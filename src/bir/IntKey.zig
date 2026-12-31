//! What two integer spellings are compared by: the JavaScript number they
//! write (docs/design/backend.md §7, *Integer literals are compared by
//! value*). The decision tree (`js/Decision.zig`), the checker's
//! exhaustiveness (`check/PatternStore.zig`) and the write-set pass
//! (`writes/Writes.zig`) all ask this one question here, so that no two of
//! them can answer it differently (#2752, #2763).
//!
//! A pattern's test is `===` against its spelling printed as a JavaScript
//! literal: two patterns are one exactly when no value can tell their tests
//! apart. So the key is the DOUBLE, not the integer. `9007199254740992` and
//! `9007199254740993` are two integers and one double (`language.md` §13,
//! *Literals*: such a literal is the nearest double). And `-0` is `0`:
//! `===` cannot tell the two zeros apart, and `language.md` §13 says `-0`
//! matches the pattern `0`.

const std = @import("std");
const Bir = @import("Bir.zig");

pub const IntKey = union(enum) {
    /// The double's bits, with `-0` stored as `0`.
    number: u64,
    /// A spelling that is no integer, as itself. Nothing the lexer accepts
    /// is one; a poisoned pattern is then compared as it is written.
    spelling: []const u8,

    pub fn of(text: []const u8) IntKey {
        const x = numberOf(text) orelse return .{ .spelling = text };
        return .{ .number = @bitCast(if (x == 0) @as(f64, 0) else x) };
    }

    pub fn eql(a: IntKey, b: IntKey) bool {
        return switch (a) {
            .number => |bits| b == .number and b.number == bits,
            .spelling => |text| b == .spelling and std.mem.eql(u8, text, b.spelling),
        };
    }
};

/// The JavaScript number an integer spelling is: the nearest double, ties to
/// even, and infinity past the largest one — what a JavaScript engine makes
/// of the same digits. Null when the text is no integer spelling: decimal or
/// `0x`, optionally negated (`Bir`'s `int` and `pat_int`).
///
/// Wherever `Bir.intValue` has a value this is that integer as a double, and
/// the test below holds the two together. It does not go through it, for two
/// reasons. A spelling too long for an `i128` is still a number to
/// JavaScript. And the decision tree asks this several times for a row
/// (`chooseColumn`, `group`, `subCells`): on a `case` of 20 000 literal
/// rows, the `i128` parse added 2.6 times the instructions that
/// `nearestDouble` adds.
pub fn numberOf(text: []const u8) ?f64 {
    var digits = text;
    const negative = digits.len != 0 and digits[0] == '-';
    if (negative) digits = digits[1..];
    const hex = digits.len > 2 and digits[0] == '0' and (digits[1] == 'x' or digits[1] == 'X');
    if (hex) digits = digits[2..];
    if (digits.len == 0) return null;
    const magnitude = nearestDouble(digits, if (hex) 16 else 10) orelse return null;
    return if (negative) -magnitude else magnitude;
}

/// The nearest double to the unsigned integer `digits` write in `radix`,
/// ties to even, and infinity past the largest double. Null when a byte is
/// no digit of the radix.
///
/// In integers from the first digit to the last, so the answer is exact.
/// `std.fmt.parseFloat` is NOT the tool: for a hex integer of more than 16
/// digits Zig 0.17's rounds wrong — `0x` and 34 `f` is 2^136 to JavaScript,
/// and `parseFloat` answers the double two below it — and a key that is not
/// the engine's number is #2752 again.
fn nearestDouble(digits: []const u8, radix: u8) ?f64 {
    // The first 15 digits fit one `u64` in either radix (16^15 is 2^60), so
    // they need no carry. That is the whole of every literal a program is
    // likely to hold, and `@floatFromInt` rounds it.
    const short = @min(digits.len, 15);
    var first: u64 = 0;
    for (digits[0..short]) |c| first = first * radix + (std.fmt.charToDigit(c, radix) catch return null);
    if (short == digits.len) return @floatFromInt(first);

    // 1088 bits, least significant limb first. The largest double is below
    // 2^1024, so an integer that does not fit is infinity whatever its
    // other digits are.
    var limbs: [17]u64 = @splat(0);
    limbs[0] = first;
    var used: usize = @intFromBool(first != 0);
    var infinite = false;
    for (digits[short..]) |c| {
        var carry: u64 = std.fmt.charToDigit(c, radix) catch return null;
        if (infinite) continue;
        for (limbs[0..used]) |*limb| {
            const wide = @as(u128, limb.*) * radix + carry;
            limb.* = @truncate(wide);
            carry = @intCast(wide >> 64);
        }
        if (carry == 0) continue;
        if (used == limbs.len) {
            infinite = true;
            continue;
        }
        limbs[used] = carry;
        used += 1;
    }
    if (infinite) return std.math.inf(f64);
    if (used == 0) return 0;
    if (used == 1) return @floatFromInt(limbs[0]);

    // The integer's top 64 bits, with its lowest bit set when any bit below
    // them is: `@floatFromInt` rounds those 64 to the 53 a double keeps, and
    // that lowest bit is far below the rounding position, so it only tells
    // a tie from a value past the tie. The scale by a power of two is exact.
    const lead: u32 = @clz(limbs[used - 1]);
    var top = limbs[used - 1];
    var below = limbs[used - 2];
    if (lead != 0) {
        top = (top << @intCast(lead)) | (below >> @intCast(64 - lead));
        below <<= @intCast(lead);
    }
    var sticky = below != 0;
    for (limbs[0 .. used - 2]) |limb| sticky = sticky or limb != 0;
    if (sticky) top |= 1;
    const shift: i32 = @intCast((used - 1) * 64 - lead);
    return std.math.ldexp(@as(f64, @floatFromInt(top)), shift);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;

/// `n` copies of `c`: a spelling too long to write out.
fn run(comptime c: u8, comptime n: usize) *const [n]u8 {
    const bytes: [n]u8 = @splat(c);
    return &bytes;
}

test "an integer pattern's key is the JavaScript number its spelling writes" {
    // Each group is spellings of ONE number, with the bits of the double
    // Node v24 makes of every one of them (`Buffer.writeDoubleBE`).
    const Group = struct { bits: u64, spellings: []const []const u8 };
    const groups = [_]Group{
        .{ .bits = 0x3ff0000000000000, .spellings = &.{ "1", "0x1", "0x01", "0x" ++ run('0', 40) ++ "1" } },
        .{ .bits = 0x4024000000000000, .spellings = &.{ "10", "0x0A", "0xa", "0x00A" } },
        .{ .bits = 0x406fe00000000000, .spellings = &.{ "255", "0xff", "0xFF" } },
        .{ .bits = 0xbff0000000000000, .spellings = &.{ "-1", "-0x1" } },
        // `===` cannot tell the two zeros apart, so they are one key.
        .{ .bits = 0x0000000000000000, .spellings = &.{ "0", "-0", "0x0", "-0x0" } },
        // Past 2^53 two integers can be one double: the nearest, ties to even.
        .{ .bits = 0x4340000000000000, .spellings = &.{ "9007199254740992", "9007199254740993", "0x20000000000000", "0x20000000000001" } },
        .{ .bits = 0x4340000000000002, .spellings = &.{ "9007199254740995", "9007199254740996", "0x20000000000003" } },
        // Around the end of `Bir.intValue`'s `i128`: the last integer it
        // has a value for, and the first it has none for.
        .{ .bits = 0x47e0000000000000, .spellings = &.{
            "170141183460469231731687303715884105727",
            "170141183460469231731687303715884105728",
            "0x7fffffffffffffffffffffffffffffff",
            "0x80000000000000000000000000000000",
        } },
        .{ .bits = 0xc7e0000000000000, .spellings = &.{ "-170141183460469231731687303715884105728", "-0x80000000000000000000000000000000" } },
        .{ .bits = 0x47f0000000000000, .spellings = &.{ "340282366920938463463374607431768211456", "0x100000000000000000000000000000000" } },
        .{ .bits = 0x4870000000000000, .spellings = &.{ "0x" ++ run('f', 34), "0x1" ++ run('0', 34) } },
        // 2^200 and its next double, 2^148 above it. Half-way between them
        // is a tie, which goes to the even one: down from 2^200 + 2^147, up
        // from 2^200 + 3 * 2^147. One more or one less is no tie.
        .{ .bits = 0x4c70000000000000, .spellings = &.{
            "1606938044258990453947923680586147734807949174969684883144704",
            "0x1" ++ run('0', 13) ++ "8" ++ run('0', 36),
        } },
        .{ .bits = 0x4c70000000000001, .spellings = &.{
            "1606938044258990453947923680586147734807949174969684883144705",
            "0x1" ++ run('0', 13) ++ "8" ++ run('0', 35) ++ "1",
            "1606938044258990810759846857076117999379441537343468978831359",
            "0x1" ++ run('0', 12) ++ "17" ++ run('f', 36),
        } },
        .{ .bits = 0x4c70000000000002, .spellings = &.{
            "1606938044258990810759846857076117999379441537343468978831360",
            "0x1" ++ run('0', 12) ++ "18" ++ run('0', 36),
        } },
        // 3^300, with no pattern in its digits.
        .{ .bits = 0x5da6739ffe90b4bb, .spellings = &.{
            "136891479058588375991326027382088315966463695625337436471480190078368997177499076593800206155688941388250484440597994042813512732765695774566001",
            "0xb39cfff485a5dbf4d6aae030b91bfb0ec6bba389cd8d7f85bba3985c19c5e24e40c543a123c6e028a873e9e3874e1b4623a44be39b34e67dc5c2671",
        } },
        .{ .bits = 0x7fe1ccf385ebc8a0, .spellings = &.{"1" ++ run('0', 308)} },
        // The largest double, and the last integer below the tie that
        // rounds up from it.
        .{ .bits = 0x7fefffffffffffff, .spellings = &.{
            "0x" ++ run('f', 13) ++ "8" ++ run('0', 242),
            "0x" ++ run('f', 13) ++ "b" ++ run('f', 242),
        } },
        // Past the largest double every spelling is `Infinity`, and
        // `Infinity === Infinity`: from that tie up, 2^1024, 2^1087 (the
        // last power that fits `nearestDouble`'s limbs), and what does not.
        .{ .bits = 0x7ff0000000000000, .spellings = &.{
            "0x" ++ run('f', 13) ++ "c" ++ run('0', 242),
            "0x1" ++ run('0', 256),
            "0x8" ++ run('0', 271),
            "1" ++ run('0', 309),
            "1" ++ run('0', 400),
            "0x1" ++ run('0', 300),
            "0x" ++ run('f', 300),
        } },
        .{ .bits = 0xfff0000000000000, .spellings = &.{ "-1" ++ run('0', 400), "-0x1" ++ run('0', 300) } },
    };
    for (groups) |group| {
        for (group.spellings) |spelling| {
            const key: IntKey = .of(spelling);
            try testing.expect(key == .number);
            try testing.expectEqual(group.bits, key.number);
            try testing.expect(key.eql(.of(group.spellings[0])));
            // `Bir.intValue`, where it has a value, says the same integer.
            if (Bir.intValue(spelling)) |value| {
                try testing.expect(numberOf(spelling).? == @as(f64, @floatFromInt(value)));
            }
        }
    }
    // The groups are different numbers, so no two share a key.
    for (groups, 0..) |a, i| {
        for (groups[i + 1 ..]) |b| try testing.expect(!IntKey.of(a.spellings[0]).eql(.of(b.spellings[0])));
    }

    // Nothing the lexer accepts as an integer looks like these. Each is its
    // own key, by its text, and is never a number's.
    const poisoned = [_][]const u8{ "", "-", "nope", "0x", "1.5", "1e5", "0x1p3", "inf", "nan", run('9', 40) ++ "a", "0x" ++ run('f', 40) ++ "g" };
    for (poisoned, 0..) |a, i| {
        const key: IntKey = .of(a);
        try testing.expect(key == .spelling);
        try testing.expect(key.eql(.of(a)));
        try testing.expect(!key.eql(.of("1")));
        for (poisoned[i + 1 ..]) |b| try testing.expect(!key.eql(.of(b)));
    }
}
