package fund

import (
	"testing"

	"gno.land/r/cbtest/charterbook/tusd"
)

// The live demo's first two periods, end to end.
func TestTwoPeriodsLikeTheLiveDemo(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "inv-a")
	b := newInvestor(cur, "inv-b")
	esc0 := tusd.BalanceOf(escrowAddr())
	subscribeApproved(cur, a, 2)
	subscribeApproved(cur, b, 1)
	eq(t, "escrow", tusd.BalanceOf(escrowAddr())-esc0, 30_000*u)

	runPeriod(cur, t, marks(0, 0))
	eq(t, "shares in issue", sharesInIssue, 300*u)
	eq(t, "a shares", shares(a), 200*u)
	eq(t, "b shares", shares(b), 100*u)
	eq(t, "cash book", bookCash, 30_000*u)
	eq(t, "escrow back to where it was", tusd.BalanceOf(escrowAddr()), esc0)
	n, open := CurrentPeriod()
	eq(t, "period", n, 2)
	isTrue(t, "open", open)

	// Period 2: invest 15,000 with two keys, b redeems one lot.
	testing.SetRealm(testing.NewUserRealm(tManager))
	id := ProposeOutflow(cross(cur), "NOTE-X", 15_000*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveOutflow(cross(cur), id)
	eq(t, "note paid", tusd.BalanceOf(tNoteX), 15_000*u)
	testing.SetRealm(testing.NewUserRealm(b))
	RequestRedemption(cross(cur), 1)
	skipDays(30)
	before := tusd.BalanceOf(b)
	runPeriod(cur, t, marks(15_600*u, 0))
	if shares(b) != 0 {
		t.Errorf("b still holds %d shares", shares(b))
	}
	if tusd.BalanceOf(b) <= before+10_000*u-1 {
		t.Errorf("b was paid %d, want above one lot (gain less fee)", tusd.BalanceOf(b)-before)
	}
	eq(t, "a keeps", shares(a), 200*u)
	contains(t, "factsheet", Render(""), "Dealing period: **3**, Open")
}
