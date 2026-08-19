//
//  SeededRandomGenerator.swift
//  KellyCalculator
//
//  What: A deterministic, seedable `RandomNumberGenerator` implementing the
//  SplitMix64 algorithm.
//  Why: Bankroll Monte Carlo simulations must be reproducible — the same
//  seed must always produce the same trajectory, both across app runs and
//  in tests. Swift stdlib only; this file must never import Domain or
//  Models so it stays a leaf utility other layers can depend on downward.
//

/// A deterministic pseudo-random number generator seeded with a `UInt64`.
///
/// Implements SplitMix64 (Sebastiano Vigna / Guy Steele, 2015 — the
/// generator used to seed the SplitMix/xoshiro family). Chosen for
/// simulation determinism because it is a small, well-known, fast
/// generator with no problematic seed values: seed `0` is safe because the
/// internal state is advanced by a fixed odd increment before use, so the
/// first output is never derived from an all-zero state.
struct SeededRandomGenerator: RandomNumberGenerator {
    /// Internal generator state, advanced on every call to `next()`.
    private var state: UInt64

    /// Creates a generator seeded with `seed`. Any `UInt64` value, including
    /// `0`, is a valid seed.
    ///
    /// - Parameter seed: The initial state for the generator.
    init(seed: UInt64) {
        self.state = seed
    }

    /// Produces the next pseudo-random `UInt64` in the sequence and
    /// advances internal state.
    ///
    /// - Returns: A pseudo-random, uniformly distributed `UInt64`.
    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
