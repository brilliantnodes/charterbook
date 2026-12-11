# Finding: two whole-holding exits can wait indefinitely (fund v11)

Found while rewriting the tests, 4 Dec 2026. **Fixed in v12** (deployed the same day, `history/src_v12/`) and in every version since; v11 stays live on Onyx, unchanged, as a record. The test `gate_v12_test.gno` covers the case.

## What happens

`fundmath.AllocateGate` pays nothing when two or more whole-holding (full)
exits are open, and each is worth more than the period's gate but less than
one lot plus the minimum holding (20,000 tUSD).

- Round 1: no pro-rata share reaches a whole lot.
- Round 2: the whole rest of an exit does not fit the gate, and no lot can be
  paid without leaving less than the minimum invested.
- Last exit: it applies only when exactly one request is left unfilled.

So no request is paid, and the same happens every period while the NAV holds.

Example: a fund of 180,000 tUSD (gate 18,000) with two exits of 19,990 each.
With a gate of 19,990 or more, one is paid by the gate and the other by the
last-exit rule. A single such exit is always paid by the last-exit rule.

Reproduce: `AllocateGate` with two `Classify(0, 19_990*u, lot, minH)` requests
and a capacity of 18,000 tUSD returns two empty fills.

## A possible fix (v12, needs a new deploy and memorandum section 5)

Pay the first unfilled whole-holding exit whose rest is below one lot plus the
minimum from cash above the gate, one per period, whatever the number of
requests left open. The cash paid above the gate stays below 20,000 tUSD a
period, and every such exit is served in turn.
