package fundmath

import "testing"

// Regression tests for the v12 last-exit rule (notes/finding_gate_near_minimum_exits_v1.md).

func TestFindingTwoNearMinimumExitsArePaid(t *testing.T) {
	// The v11 finding: gate 18,000, two whole-holding exits of 19,990 each.
	// v11 paid nothing, every period. v12 pays one per period.
	v := int64(19_990 * u)
	reqs := []Request{Classify(0, v, lot, minH), Classify(0, v, lot, minH)}
	f := AllocateGate(reqs, 18_000*u, 1_000_000*u, lot, minH)
	if !f[0].Done || f[0].Paid != v {
		t.Errorf("first exit paid in full from cash: %+v", f[0])
	}
	if f[1].Paid != 0 {
		t.Errorf("second waits a period: %+v", f[1])
	}
	// Next period the second is carried (deferred) and is paid.
	next := []Request{{Full: true, Value: v, Deferred: true}}
	g := AllocateGate(next, 18_000*u, 1_000_000*u, lot, minH)
	if !g[0].Done || g[0].Paid != v {
		t.Errorf("carried exit paid: %+v", g[0])
	}
}

func TestLastExitPrefersCarriedRequests(t *testing.T) {
	v := int64(19_990 * u)
	fresh := Classify(0, v, lot, minH)
	old := Classify(0, v, lot, minH)
	old.Deferred = true
	f := AllocateGate([]Request{fresh, old}, 18_000*u, 1_000_000*u, lot, minH)
	if !f[1].Done || f[0].Paid != 0 {
		t.Errorf("the carried request goes first: fresh %+v, carried %+v", f[0], f[1])
	}
}

func TestLastExitSkipsWhatCashCannotCover(t *testing.T) {
	// Gate 0 (no gate room), cash 16,000: a rest of 19,000 does not fit,
	// the one of 15,000 behind it does.
	a := Classify(0, 19_000*u, lot, minH)
	b := Classify(0, 15_000*u, lot, minH)
	f := AllocateGate([]Request{a, b}, 0, 16_000*u, lot, minH)
	if f[0].Paid != 0 || !f[1].Done || f[1].Paid != 15_000*u {
		t.Errorf("skip the one cash cannot cover: %+v %+v", f[0], f[1])
	}
}

func TestLastExitOnlyForRestsBelowLotPlusMinimum(t *testing.T) {
	// A rest of 20,000 or more can still be paid in lots: no last exit.
	a := Classify(0, 20_000*u, lot, minH)
	b := Classify(0, 20_000*u, lot, minH)
	f := AllocateGate([]Request{a, b}, 0, 1_000_000*u, lot, minH)
	if f[0].Paid != 0 || f[1].Paid != 0 {
		t.Errorf("no last exit at or above lot+minimum: %+v %+v", f[0], f[1])
	}
}

func TestLastExitNeverPaysPartialRequests(t *testing.T) {
	p := Classify(1, 50_000*u, lot, minH)
	f := AllocateGate([]Request{p}, 0, 1_000_000*u, lot, minH)
	if f[0].Paid != 0 {
		t.Errorf("a partial request is never paid above the gate: %+v", f[0])
	}
}

func TestEveryNearMinimumExitIsPaidInTurn(t *testing.T) {
	// Eight exits just under lot+minimum, a gate of one lot each period:
	// each period pays at least one, so all are paid within eight periods.
	var open []Request
	for i := 0; i < 8; i++ {
		open = append(open, Classify(0, 19_999*u, lot, minH))
	}
	for period := 1; period <= 8 && len(open) > 0; period++ {
		f := AllocateGate(open, lot, 10_000_000*u, lot, minH)
		var next []Request
		paidThisPeriod := 0
		for i, r := range open {
			if f[i].Done {
				paidThisPeriod++
				continue
			}
			r.Value -= f[i].Paid
			r.Deferred = true
			next = append(next, r)
		}
		if paidThisPeriod == 0 {
			t.Fatalf("period %d: nobody paid", period)
		}
		open = next
	}
	if len(open) != 0 {
		t.Errorf("%d exits still waiting after eight periods", len(open))
	}
}

func TestLastExitAboveTheGateIsBounded(t *testing.T) {
	// Whatever is open, cash paid beyond the gate stays below one lot plus
	// the minimum (one last-exit payment per period).
	var reqs []Request
	for i := 0; i < 20; i++ {
		reqs = append(reqs, Classify(0, (11_000+int64(i)*400)*u, lot, minH))
	}
	capacity := int64(30_000 * u)
	f := AllocateGate(reqs, capacity, 10_000_000*u, lot, minH)
	var paid int64
	for _, x := range f {
		paid += x.Paid
	}
	if paid >= capacity+lot+minH {
		t.Errorf("paid %d: more than one last exit above the gate", paid)
	}
}
