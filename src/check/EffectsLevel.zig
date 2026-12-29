//! The ladder the effect solve runs on (`Effects.zig`): `Rung` with one
//! more point, `debug`, between `pure` and `impure`
//! (transparent-effects-proposal.md §15.1, amended 2026-12-29). A class's
//! two bits `impure` and `effectful` and its rung `suspends` are one point
//! of it: `debug` is `impure` and not `effectful` — impure only through a
//! value core's `Debug` exports — and `impure` is both. The joins of the
//! bits are the ladder's maxima, and no reader asks whether a class that
//! suspends is effectful, since a `pure` demand refuses it either way.
//! Everything but a `pure` demand reads the ladder as a `Rung` (`rung`),
//! where `debug` is `impure`.

const Bir = @import("../bir/Bir.zig");
const Rung = Bir.Rung;

pub const Level = enum(u8) {
    pure,
    debug,
    impure,
    suspends,

    pub fn of(r: Rung) Level {
        return switch (r) {
            .pure => .pure,
            .impure => .impure,
            .suspends => .suspends,
        };
    }

    pub fn rung(l: Level) Rung {
        return switch (l) {
            .pure => .pure,
            .debug, .impure => .impure,
            .suspends => .suspends,
        };
    }

    /// Whether a `pure` demand refuses the class: impure by something other
    /// than `Debug`, or it suspends.
    pub fn effectful(l: Level) bool {
        return l == .impure or l == .suspends;
    }

    /// A class word's rung and `effectful` bit (`Interface.EffectBlock`),
    /// read by a use; `debug_module` when the use is of a value core's
    /// `Debug` exports, whose impurity is `debug` whatever its word says.
    pub fn ofWord(word_rung: u32, effectful_bit: bool, debug_module: bool) Level {
        return switch (@min(word_rung, 2)) {
            0 => .pure,
            1 => if (effectful_bit and !debug_module) .impure else .debug,
            else => .suspends,
        };
    }
};
