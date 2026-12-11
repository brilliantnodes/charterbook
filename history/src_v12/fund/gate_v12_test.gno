package fund

import (
	"testing"

	"gno.land/r/cbtest/charterbook/tusd"
)

// The v11 finding, end to end: a fund of 180,000 (gate about 18,000) where
// two holders of 2 lots (each worth just under 20,000 after fees) ask to
// redeem everything. v11 paid neither, period after period. v12 pays one in
// the first period and the other in the next.
func TestNearMinimumExitsNeverWaitForGood(cur realm, t *testing.T) {
	freshFund(cur)
	var ws []address
	for i := 0; i < 9; i++ {
		w := newInvestor(cur, "nine")
		subscribeApproved(cur, w, 2)
		ws = append(ws, w)
	}
	runPeriod(cur, t, marks(0, 0))
	a, b := ws[0], ws[1]
	ba, bb := tusd.BalanceOf(a), tusd.BalanceOf(b)
	for _, w := range []address{a, b} {
		testing.SetRealm(testing.NewUserRealm(w))
		RequestRedemption(cross(cur), 0)
	}
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	isTrue(t, "the gate is below each exit", cur0Capacity() < 19_990*u)
	eq(t, "first exit paid in the first period", shares(a), 0)
	isTrue(t, "a received about 20,000", tusd.BalanceOf(a)-ba > 19_900*u)
	eq(t, "second carried", int64(openReds.Size()), 1)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "second exit paid in the next period", shares(b), 0)
	isTrue(t, "b received about 20,000", tusd.BalanceOf(b)-bb > 19_900*u)
	eq(t, "nothing waiting", int64(openReds.Size()), 0)
	isTrue(t, "the fund carries on", !windingDown && sharesInIssue == 1_400*u)
}

func TestTermsShowTheV12Rule(cur realm, t *testing.T) {
	freshFund(cur)
	contains(t, "terms", Render("terms"), "paid above the gate, one each period, carried requests first")
	contains(t, "memorandum", Render("memorandum"), "so it never waits for good")
}

// cur0Capacity is the last settled period's gate, from its record.
func cur0Capacity() int64 {
	return history.Get(pad(cur0.n - 1)).(*record).capacity
}
