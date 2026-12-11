package fund

import (
	"testing"
	"time"

	"gno.land/r/cbtest/charterbook/tusd"
)

// TestReplaysTheLiveChainV13 runs the v13 demo on Onyx (4 Dec 2026, fund at
// .../charterbook13/, heights 1,615,418 to 1,615,475) and checks every
// figure the chain shows, to the micro-unit, including the new monthly
// statement. The two valuations were 43 seconds apart, which is what the
// scheduled fees work back to.
func TestReplaysTheLiveChainV13(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "live-a")
	b := newInvestor(cur, "live-b")
	c := newInvestor(cur, "live-c")
	subscribeApproved(cur, a, 2)
	subscribeApproved(cur, b, 1)
	subscribeApproved(cur, c, 1)

	// Period 1: NAV at par, 400 shares for 40,000 tUSD.
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	no := ProposeNAV(cross(cur), marks(0, 0), commit)
	eq(t, "p1 navps", cur0.navps, 100*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveNAV(cross(cur), no, false)
	settleAll(cur, t)
	eq(t, "p1 shares", sharesInIssue, 400*u)
	eq(t, "p1 NAV after settlement", lastNAV, 40_000*u)

	// Period 2: 15,000 into NOTE-X with two keys; b redeems one lot.
	testing.SetRealm(testing.NewUserRealm(tManager))
	out := ProposeOutflow(cross(cur), "NOTE-X", 15_000*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveOutflow(cross(cur), out)
	testing.SetRealm(testing.NewUserRealm(b))
	RequestRedemption(cross(cur), 1)
	paidBefore := tusd.BalanceOf(b)
	mgrBefore := tusd.BalanceOf(tManager)
	advance(lastStrikeTime + 43 - now())
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	no = ProposeNAV(cross(cur), marks(15_600*u, 0), commit)

	// The figures on the live factsheet and trail.
	eq(t, "gross", cur0.gross, 40_600*u)
	eq(t, "fees and expenses", cur0.fee, 2_570)
	eq(t, "manager (management and set-up)", cur0.mgmtFee+cur0.orgFee, 2_488)
	eq(t, "administration", cur0.adminFee, 55)
	eq(t, "deposit bank", cur0.bankFee, 27)
	eq(t, "NAV", cur0.nav, 40_599_997_430)
	eq(t, "NAV per share", cur0.navps, 101_499_993)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveNAV(cross(cur), no, false)
	settleAll(cur, t)

	eq(t, "redemption paid", tusd.BalanceOf(b)-paidBefore, 10_119_999_557)
	eq(t, "performance fee to the manager", tusd.BalanceOf(tManager)-mgrBefore, 29_999_800+2_488)
	eq(t, "shares after", sharesInIssue, 300*u)
	eq(t, "NAV after settlement", lastNAV, 30_449_998_073)
	eq(t, "cash", bookCash, 14_849_998_073)
	eq(t, "b has left", shares(b), 0)

	// The live pages.
	f := Render("")
	contains(t, "period", f, "Dealing period: **3**, Open")
	contains(t, "navps", f, "101.499993 tUSD")
	contains(t, "nav after", f, "30,449.998073 tUSD")
	contains(t, "cash line", f, "Cash (recorded): 14,849.998073 tUSD")
	contains(t, "note book", f, "15,600.000000")
	st := Render("statement/" + b.String() + "/" + yearOf(now()))
	contains(t, "statement fee", st, "Performance fees charged in the year: 29.999800 tUSD")
	contains(t, "statement gain", st, "Realised gain or loss in the year: 119.999557 tUSD")
	contains(t, "statement received", st, "Received in the year (paid or set aside): 10,119.999557 tUSD")
	ms := Render("statement/" + b.String() + "/" + yearOf(now()) + "/" + monthOf2(now()))
	contains(t, "monthly statement fee", ms, "Performance fees charged in the month: 29.999800 tUSD")
	contains(t, "monthly statement received", ms, "Received in the month (paid or set aside): 10,119.999557 tUSD")
	contains(t, "monthly statement holding", ms, "0.000000 shares")
	tr := Render("trail")
	contains(t, "trail redemption", tr, "Redemption #1: 10,119.999557 tUSD paid, performance fee 29.999800, 100.000000 shares cancelled.")
	contains(t, "trail fees", tr, "Fees paid: manager 0.002488 (management and set-up costs), administration 0.000055, deposit bank 0.000027.")
}


func monthOf2(unix int64) string { return time.Unix(unix, 0).UTC().Format("01") }
