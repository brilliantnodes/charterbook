package fundmath

import "testing"

const u = Unit

func mustPanic(t *testing.T, name string, f func()) {
	t.Helper()
	defer func() {
		if recover() == nil {
			t.Errorf("%s: expected a panic", name)
		}
	}()
	f()
}

func eq(t *testing.T, name string, got, want int64) {
	t.Helper()
	if got != want {
		t.Errorf("%s: got %d, want %d", name, got, want)
	}
}

// --- MulDiv ---

func TestMulDivRounding(t *testing.T) {
	eq(t, "down exact", MulDivDown(6, 4, 3), 8)
	eq(t, "up exact", MulDivUp(6, 4, 3), 8)
	eq(t, "down inexact", MulDivDown(10, 1, 3), 3)
	eq(t, "up inexact", MulDivUp(10, 1, 3), 4)
	eq(t, "zero", MulDivUp(0, 5, 7), 0)
}

func TestMulDivWide(t *testing.T) {
	// a*b overflows int64, the quotient does not.
	big := int64(4_000_000_000_000_000_000)
	eq(t, "128-bit intermediate", MulDivDown(big, big, big), big)
	eq(t, "max fits", MulDivDown(maxInt64, 1, 1), maxInt64)
}

func TestMulDivPanics(t *testing.T) {
	mustPanic(t, "negative a", func() { MulDivDown(-1, 1, 1) })
	mustPanic(t, "negative b", func() { MulDivDown(1, -1, 1) })
	mustPanic(t, "zero divisor", func() { MulDivDown(1, 1, 0) })
	mustPanic(t, "negative divisor", func() { MulDivUp(1, 1, -2) })
	mustPanic(t, "overflow", func() { MulDivDown(maxInt64, 2, 1) })
	mustPanic(t, "quotient above int64", func() { MulDivUp(maxInt64, maxInt64, maxInt64-1) })
	eq(t, "max exact rounds nothing", MulDivUp(maxInt64, 3, 3), maxInt64)
}

// --- annual charges ---

func TestManagementFeeOneYear(t *testing.T) {
	// 1% a year on 1,000,000 tUSD for a full year is 10,000 tUSD exactly.
	eq(t, "1 year", ManagementFee(1_000_000*u, 100, SecondsPerYear), 10_000*u)
	eq(t, "same as AnnualCharge", ManagementFee(123*u, 150, 86_400), AnnualCharge(123*u, 150, 86_400))
}

func TestAnnualChargeRoundsDown(t *testing.T) {
	// 1 micro-unit at 1% for one day rounds to zero.
	eq(t, "tiny", AnnualCharge(1, 100, 86_400), 0)
	// 40,600 tUSD at 1% for one second: floor(40,600e6 * 100 / (1e4 * 31,536,000)).
	eq(t, "one second", AnnualCharge(40_600*u, 100, 1), 12)
}

func TestAnnualChargeZeroCases(t *testing.T) {
	eq(t, "no assets", AnnualCharge(0, 100, 100), 0)
	eq(t, "negative assets", AnnualCharge(-5, 100, 100), 0)
	eq(t, "no rate", AnnualCharge(100*u, 0, 100), 0)
	eq(t, "no time", AnnualCharge(100*u, 100, 0), 0)
}

func TestAnnualChargeRange(t *testing.T) {
	mustPanic(t, "rate above 100%", func() { AnnualCharge(1, BpsDenominator+1, 1) })
	mustPanic(t, "negative rate", func() { AnnualCharge(1, -1, 1) })
	mustPanic(t, "negative time", func() { AnnualCharge(1, 1, -1) })
	mustPanic(t, "over ten years", func() { AnnualCharge(1, 1, 10*SecondsPerYear+1) })
	eq(t, "ten years allowed", AnnualCharge(SecondsPerYear, BpsDenominator, 10*SecondsPerYear), 10*SecondsPerYear)
}

// --- shares ---

func TestSharesForSubscriptionAtPar(t *testing.T) {
	// No shares in issue: par 100 tUSD per share, 10,000 tUSD buys 100 shares.
	eq(t, "par", SharesForSubscription(10_000*u, 0, 0, 100*u), 100*u)
	eq(t, "par rounds down", SharesForSubscription(1, 0, 0, 3), 333_333)
}

func TestSharesForSubscriptionAtNAV(t *testing.T) {
	// 300 shares, NAV 30,449.996906: 10,000 tUSD buys floor(10,000e6*300e6/30,449.996906e6).
	got := SharesForSubscription(10_000*u, 300*u, 30_449_996_906, 100*u)
	eq(t, "at NAV", got, MulDivDown(10_000*u, 300*u, 30_449_996_906))
	// Never more value than paid.
	if ValueOf(got, 300*u+got, 30_449_996_906+10_000*u) > 10_000*u {
		t.Errorf("subscriber received more than paid")
	}
}

func TestSharesForSubscriptionPanics(t *testing.T) {
	mustPanic(t, "zero amount", func() { SharesForSubscription(0, 0, 0, u) })
	mustPanic(t, "zero par", func() { SharesForSubscription(u, 0, 0, 0) })
	mustPanic(t, "negative shares", func() { SharesForSubscription(u, -1, u, u) })
	mustPanic(t, "NAV zero with shares", func() { SharesForSubscription(u, u, 0, u) })
}

func TestSharesToCancelRoundsUp(t *testing.T) {
	// 400 shares, NAV 40,599.995874: one lot of 10,000 tUSD.
	got := SharesToCancel(10_000*u, 400*u, 40_599_995_874)
	eq(t, "rounded up", got, MulDivUp(10_000*u, 400*u, 40_599_995_874))
	if ValueOf(got, 400*u, 40_599_995_874) < 10_000*u-1 {
		t.Errorf("cancelled shares worth less than the lot")
	}
	mustPanic(t, "zero amount", func() { SharesToCancel(0, u, u) })
	mustPanic(t, "no shares", func() { SharesToCancel(u, 0, u) })
	mustPanic(t, "no NAV", func() { SharesToCancel(u, u, 0) })
}

func TestValueOf(t *testing.T) {
	eq(t, "zero shares", ValueOf(0, 0, 0), 0)
	eq(t, "all shares", ValueOf(300*u, 300*u, 30_449_996_906), 30_449_996_906)
	eq(t, "a third rounds down", ValueOf(100*u, 300*u, 30_449_996_906), 10_149_998_968)
	mustPanic(t, "no shares in issue", func() { ValueOf(1, 0, 1) })
	mustPanic(t, "no NAV", func() { ValueOf(1, 1, 0) })
}

func TestRoundTripNeverGainsValue(t *testing.T) {
	// Subscribing then fully exiting at the same NAV never returns more than paid.
	navs := []int64{u, 99_999_999, 40_599_995_874, 7_777_777_777_777}
	for _, nav := range navs {
		issued := int64(1000 * u)
		s := SharesForSubscription(12_345*u, issued, nav, 100*u)
		v := ValueOf(s, issued+s, nav+12_345*u)
		if v > 12_345*u {
			t.Errorf("nav %d: got back %d for %d", nav, v, 12_345*u)
		}
	}
}

// --- Classify ---

const lot = 10_000 * u
const minH = 10_000 * u

func TestClassifyPartial(t *testing.T) {
	r := Classify(1, 30_000*u, lot, minH)
	if r.Full || r.Lots != 1 || r.Value != 30_000*u {
		t.Errorf("1 lot of 30k: got %+v", r)
	}
	r = Classify(2, 30_000*u, lot, minH)
	if r.Full || r.Lots != 2 {
		t.Errorf("2 lots of 30k leaves exactly the minimum: got %+v", r)
	}
}

func TestClassifyFull(t *testing.T) {
	if !Classify(0, 30_000*u, lot, minH).Full {
		t.Errorf("0 lots means all")
	}
	if !Classify(4, 30_000*u, lot, minH).Full {
		t.Errorf("more lots than value is a full exit")
	}
	if !Classify(1, 15_000*u, lot, minH).Full {
		t.Errorf("leaving less than the minimum is a full exit")
	}
	if !Classify(1, 10_000*u, lot, minH).Full {
		t.Errorf("exactly one lot held is a full exit")
	}
}

func TestClassifyHugeLotsNoOverflow(t *testing.T) {
	if !Classify(maxInt64, 30_000*u, lot, minH).Full {
		t.Errorf("huge lot count must be a full exit, not overflow")
	}
}

func TestClassifyPanics(t *testing.T) {
	mustPanic(t, "negative lots", func() { Classify(-1, u, lot, minH) })
	mustPanic(t, "negative value", func() { Classify(1, -1, lot, minH) })
	mustPanic(t, "zero lot", func() { Classify(1, u, 0, minH) })
	mustPanic(t, "negative minimum", func() { Classify(1, u, lot, -1) })
}

// --- AllocateGate ---

func TestGateAllFit(t *testing.T) {
	reqs := []Request{Classify(1, 30_000*u, lot, minH), Classify(0, 12_000*u, lot, minH)}
	f := AllocateGate(reqs, 50_000*u, 50_000*u, lot, minH)
	if !f[0].Done || f[0].Lots != 1 || f[0].Paid != lot {
		t.Errorf("partial: %+v", f[0])
	}
	if !f[1].Done || f[1].Paid != 12_000*u {
		t.Errorf("full exit: %+v", f[1])
	}
}

func TestGateProRataWholeLots(t *testing.T) {
	// Two requests of 3 lots each, room for 4 lots: 2 each.
	a := Classify(3, 100_000*u, lot, minH)
	b := Classify(3, 100_000*u, lot, minH)
	f := AllocateGate([]Request{a, b}, 40_000*u, 100_000*u, lot, minH)
	eq(t, "a lots", f[0].Lots, 2)
	eq(t, "b lots", f[1].Lots, 2)
	if f[0].Done || f[1].Done {
		t.Errorf("neither is complete")
	}
}

func TestGateRound2FavoursEmptyHanded(t *testing.T) {
	// Big asks 9 lots, small asks 1; room 5 lots. Round 1: big gets 4, small 0.
	// Round 2 gives the last lot to the request that got nothing.
	big := Classify(9, 200_000*u, lot, minH)
	small := Classify(1, 200_000*u, lot, minH)
	f := AllocateGate([]Request{big, small}, 50_000*u, 200_000*u, lot, minH)
	eq(t, "big", f[0].Lots, 4)
	eq(t, "small", f[1].Lots, 1)
	if !f[1].Done {
		t.Errorf("small request should be complete")
	}
}

func TestGateDeferredServedFirst(t *testing.T) {
	old := Classify(2, 100_000*u, lot, minH)
	old.Deferred = true
	fresh := Classify(2, 100_000*u, lot, minH)
	f := AllocateGate([]Request{fresh, old}, 20_000*u, 100_000*u, lot, minH)
	eq(t, "deferred filled", f[1].Lots, 2)
	eq(t, "fresh waits", f[0].Lots, 0)
}

func TestGateFullExitKeepsMinimumUntilItFits(t *testing.T) {
	// Full exit worth 35k with room for 20k: paid in lots, keeping 10k invested.
	full := Classify(0, 35_000*u, lot, minH)
	other := Classify(1, 100_000*u, lot, minH)
	f := AllocateGate([]Request{full, other}, 20_000*u, 20_000*u, lot, minH)
	if f[0].Done {
		t.Errorf("full exit cannot complete")
	}
	if 35_000*u-f[0].Paid < minH {
		t.Errorf("full exit left below the minimum: paid %d", f[0].Paid)
	}
	if f[0].Paid+f[1].Paid > 20_000*u {
		t.Errorf("gate exceeded")
	}
}

func TestGateLastExitPaidFromCash(t *testing.T) {
	// One full exit of 15k, gate 10k, cash 20k: the rest (5k) is below
	// lot+minimum, so it is paid from cash above the gate.
	full := Classify(0, 15_000*u, lot, minH)
	f := AllocateGate([]Request{full}, 10_000*u, 20_000*u, lot, minH)
	if !f[0].Done || f[0].Paid != 15_000*u {
		t.Errorf("last exit: %+v", f[0])
	}
}

func TestGateLastExitNeedsCash(t *testing.T) {
	full := Classify(0, 15_000*u, lot, minH)
	f := AllocateGate([]Request{full}, 10_000*u, 10_000*u, lot, minH)
	if f[0].Done {
		t.Errorf("not enough cash for the last exit: %+v", f[0])
	}
}

func TestGateLastExitOnePerPeriod(t *testing.T) {
	// v12: with two eligible rests open, the first is paid from cash above
	// the gate; the second waits for the next period.
	a := Classify(0, 15_000*u, lot, minH)
	b := Classify(0, 15_000*u, lot, minH)
	f := AllocateGate([]Request{a, b}, 0, 100_000*u, lot, minH)
	if !f[0].Done || f[0].Paid != 15_000*u {
		t.Errorf("first rest paid from cash: %+v", f[0])
	}
	if f[1].Done || f[1].Paid != 0 {
		t.Errorf("one last-exit payment per period: %+v", f[1])
	}
}

func TestGateNeverExceedsCapacityOrAsk(t *testing.T) {
	values := []int64{10_000, 25_000, 41_000, 99_999, 250_000}
	for capK := int64(0); capK <= 120; capK += 7 {
		var reqs []Request
		for i, v := range values {
			reqs = append(reqs, Classify(int64(i%3), v*u, lot, minH))
		}
		capacity := capK * 1_000 * u
		f := AllocateGate(reqs, capacity, capacity, lot, minH)
		var paid int64
		for i := range f {
			paid += f[i].Paid
			ask := reqs[i].Value
			if !reqs[i].Full {
				ask = reqs[i].Lots * lot
			}
			if f[i].Paid > ask {
				t.Errorf("cap %d req %d: paid %d above ask %d", capK, i, f[i].Paid, ask)
			}
			if f[i].Done != (f[i].Paid == ask) {
				t.Errorf("cap %d req %d: Done %v but paid %d of %d", capK, i, f[i].Done, f[i].Paid, ask)
			}
		}
		if paid > capacity {
			t.Errorf("cap %d: paid %d above capacity", capK, paid)
		}
	}
}

func TestGatePanics(t *testing.T) {
	ok := []Request{Classify(1, 30_000*u, lot, minH)}
	mustPanic(t, "cash below capacity", func() { AllocateGate(ok, 2, 1, lot, minH) })
	mustPanic(t, "negative capacity", func() { AllocateGate(ok, -1, 1, lot, minH) })
	mustPanic(t, "bad partial", func() { AllocateGate([]Request{{Lots: 3, Value: 30_000 * u}}, 0, 0, lot, minH) })
	mustPanic(t, "zero lots partial", func() { AllocateGate([]Request{{Value: 30_000 * u}}, 0, 0, lot, minH) })
	mustPanic(t, "negative value", func() { AllocateGate([]Request{{Full: true, Value: -1}}, 0, 0, lot, minH) })
}

// --- performance fee and high-water mark ---

func TestPerformanceFeePerShare(t *testing.T) {
	// The live period 2: NAV per share 101.499989 over a mark of 100, at 20%.
	eq(t, "live fee", PerformanceFeePerShare(101_499_989, 100*u, 2_000), 299_997)
	eq(t, "at the mark", PerformanceFeePerShare(100*u, 100*u, 2_000), 0)
	eq(t, "below the mark", PerformanceFeePerShare(90*u, 100*u, 2_000), 0)
	mustPanic(t, "rate too high", func() { PerformanceFeePerShare(1, 0, BpsDenominator+1) })
	mustPanic(t, "negative navps", func() { PerformanceFeePerShare(-1, 0, 1) })
	mustPanic(t, "negative hwm", func() { PerformanceFeePerShare(1, -1, 1) })
}

func TestBlendHWM(t *testing.T) {
	eq(t, "new holder takes the price", BlendHWM(0, 0, 5*u, 101*u), 101*u)
	eq(t, "equal weights up", BlendHWM(100*u, 100*u, 100*u, 102*u), 101*u)
	eq(t, "equal weights down", BlendHWM(100*u, 100*u, 100*u, 98*u), 99*u)
	// Rounding favours the investor: a higher mark means less performance fee,
	// so the blended mark is rounded up whichever way it moves.
	eq(t, "blend up rounds up", BlendHWM(2, 100, 1, 101), 101)
	eq(t, "blend down rounds up", BlendHWM(2, 100, 1, 99), 100)
	mustPanic(t, "no new shares", func() { BlendHWM(1, 1, 0, 1) })
	mustPanic(t, "zero price", func() { BlendHWM(1, 1, 1, 0) })
	mustPanic(t, "negative old", func() { BlendHWM(-1, 1, 1, 1) })
}
