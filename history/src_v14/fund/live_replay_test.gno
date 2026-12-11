package fund

import (
	"testing"
	"time"

	"gno.land/r/cbtest/charterbook/tusd"
)

// advance moves the clock on by secs seconds, without a new block.
func advance(secs int64) {
	ctx := testing.GetContext()
	ctx.Time = ctx.Time.Add(time.Duration(secs) * time.Second)
	testing.SetContext(ctx)
}

// TestReplaysTheLiveChain runs the live Onyx demo's two periods (29 Nov
// 2026) and checks every figure the chain shows, to the micro-unit. The live
// third subscriber was a nominee sub-account; here it is a direct wallet,
// which the fund treats the same way. The live valuations were 69 seconds
// apart, which is what the scheduled fees work back to.
func TestReplaysTheLiveChain(cur realm, t *testing.T) {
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
	advance(lastStrikeTime + 69 - now())
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	no = ProposeNAV(cross(cur), marks(15_600*u, 0), commit)

	// The figures on the live factsheet and trail.
	eq(t, "gross", cur0.gross, 40_600*u)
	eq(t, "fees and expenses", cur0.fee, 4_126)
	eq(t, "manager (management and set-up)", cur0.mgmtFee+cur0.orgFee, 3_994)
	eq(t, "administration", cur0.adminFee, 88)
	eq(t, "deposit bank", cur0.bankFee, 44)
	eq(t, "NAV", cur0.nav, 40_599_995_874)
	eq(t, "NAV per share", cur0.navps, 101_499_989)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveNAV(cross(cur), no, false)
	settleAll(cur, t)

	eq(t, "redemption paid", tusd.BalanceOf(b)-paidBefore, 10_119_999_268)
	eq(t, "performance fee to the manager", tusd.BalanceOf(tManager)-mgrBefore, 29_999_700+3_994)
	eq(t, "shares after", sharesInIssue, 300*u)
	eq(t, "NAV after settlement", lastNAV, 30_449_996_906)
	eq(t, "cash", bookCash, 14_849_996_906)
	eq(t, "b has left", shares(b), 0)

	// The live pages.
	f := Render("")
	contains(t, "period", f, "Dealing period: **3**, Open")
	contains(t, "navps", f, "101.499989 tUSD")
	contains(t, "nav after", f, "30,449.996906 tUSD")
	contains(t, "cash line", f, "Cash (recorded): 14,849.996906 tUSD")
	contains(t, "note book", f, "15,600.000000")
	st := Render("statement/" + b.String() + "/" + yearOf(now()))
	contains(t, "statement fee", st, "Performance fees charged in the year: 29.999700 tUSD")
	contains(t, "statement gain", st, "Realised gain or loss in the year: 119.999268 tUSD")
	contains(t, "statement received", st, "Received in the year (paid or set aside): 10,119.999268 tUSD")
	tr := Render("trail")
	contains(t, "trail redemption", tr, "Redemption #1: 10,119.999268 tUSD paid, performance fee 29.999700, 100.000000 shares cancelled.")
	contains(t, "trail fees", tr, "Fees paid: manager 0.003994 (management and set-up costs), administration 0.000088, deposit bank 0.000044.")
}

func yearOf(unix int64) string { return time.Unix(unix, 0).Format("2006") }
