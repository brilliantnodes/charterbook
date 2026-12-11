package fund

import (
	"testing"

	"gno.land/p/cbtest/charterbook/fundmath"
)

// fundedTo3 runs period 1 with 300 shares (a: 2 lots, b: 1 lot) and
// returns the investors. Period 2 is open.
func fundedTo3(cur realm, t *testing.T) (address, address) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	b := newInvestor(cur, "b")
	subscribeApproved(cur, a, 2)
	subscribeApproved(cur, b, 1)
	runPeriod(cur, t, marks(0, 0))
	return a, b
}

func TestCutOffAdministratorOrAnyoneLate(cur realm, t *testing.T) {
	freshFund(cur)
	anyone := newAddr("anyone")
	testing.SetRealm(testing.NewUserRealm(anyone))
	mustPanicWith(t, "administrator only until", func() { CutOff(cross(cur)) })
	skipDays(30)
	testing.SetRealm(testing.NewUserRealm(anyone))
	CutOff(cross(cur))
	contains(t, "trail", Render("trail"), "anyone (period ran its full length)")
}

func TestOnlyTheAdministratorProposesTheNAV(cur realm, t *testing.T) {
	freshFund(cur)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "not allowed in state Open", func() { ProposeNAV(cross(cur), marks(0, 0), commit) })
	CutOff(cross(cur))
	for _, r := range []address{tManager, tReviewer, tOfficer} {
		testing.SetRealm(testing.NewUserRealm(r))
		mustPanicWith(t, "administrator only", func() { ProposeNAV(cross(cur), marks(0, 0), commit) })
	}
}

func TestOnlyTheReviewerApprovesTheNAV(cur realm, t *testing.T) {
	freshFund(cur)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	no := ProposeNAV(cross(cur), marks(0, 0), commit)
	for _, r := range []address{tManager, tAdmin, tOfficer} {
		testing.SetRealm(testing.NewUserRealm(r))
		mustPanicWith(t, "valuation reviewer only", func() { ApproveNAV(cross(cur), no, false) })
	}
}

func TestMarksMustListEveryInstrumentOnce(cur realm, t *testing.T) {
	freshFund(cur)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	mustPanicWith(t, "every listed instrument", func() { ProposeNAV(cross(cur), "NOTE-X=0", commit) })
	mustPanicWith(t, "listed twice", func() { ProposeNAV(cross(cur), "NOTE-X=0;NOTE-X=0", commit) })
	mustPanicWith(t, "unknown instrument", func() { ProposeNAV(cross(cur), "NOTE-X=0;ZZZ=0", commit) })
	mustPanicWith(t, "expected NAME=value", func() { ProposeNAV(cross(cur), "NOTE-X", commit) })
	mustPanicWith(t, "integer from 0", func() { ProposeNAV(cross(cur), "NOTE-X=-5;BILL-Y=0", commit) })
	mustPanicWith(t, "integer from 0", func() { ProposeNAV(cross(cur), "NOTE-X=1.5;BILL-Y=0", commit) })
}

func TestProposalNumberMustMatch(cur realm, t *testing.T) {
	freshFund(cur)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	first := ProposeNAV(cross(cur), marks(0, 0), commit)
	second := ProposeNAV(cross(cur), marks(0, 0), commit)
	eq(t, "replaced", second, first+1)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "does not match", func() { ApproveNAV(cross(cur), first, false) })
	ApproveNAV(cross(cur), second, false)
}

func TestRejectSendsBackToCutOff(cur realm, t *testing.T) {
	freshFund(cur)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	no := ProposeNAV(cross(cur), marks(0, 0), commit)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	RejectNAV(cross(cur), no, "stale-price")
	eq(t, "state", int64(cur0.state), stateCutOff)
	contains(t, "trail", Render("trail"), "rejected: stale-price")
}

func TestLargeMoveNeedsAcknowledgement(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	skipDays(30)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	// Only a month of fees moves the NAV per share: within tolerance.
	no := ProposeNAV(cross(cur), marks(0, 0), commit)
	isTrue(t, "fees only: within tolerance", !cur0.needsAck)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	RejectNAV(cross(cur), no, "retry")
	// A NOTE-X mark the fund does not hold moves NAV per share by 20%.
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	no = ProposeNAV(cross(cur), marks(6_000*u, 0), commit)
	isTrue(t, "needs ack", cur0.needsAck)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "acknowledgeMove must be true", func() { ApproveNAV(cross(cur), no, false) })
	ApproveNAV(cross(cur), no, true)
}

func TestFeesAccrueOnTimeAndCapAtOnePeriod(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	skipDays(30)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	ProposeNAV(cross(cur), marks(0, 0), commit)
	f30 := cur0.mgmtFee
	elapsed := cur0.valuedAt - lastStrikeTime
	eq(t, "management fee", f30, annual(30_000*u, FeeBps, elapsed))
	eq(t, "admin fee", cur0.adminFee, annual(30_000*u, AdminFeeBps, elapsed))
	eq(t, "bank fee", cur0.bankFee, annual(30_000*u, BankFeeBps, elapsed))
	skipDays(60) // far past one period: capped
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	ProposeNAV(cross(cur), marks(0, 0), commit)
	eq(t, "capped at 30 days", cur0.mgmtFee, annual(30_000*u, FeeBps, PeriodSeconds))
	eq(t, "set-up cost per period", cur0.orgFee, OrgCostTotal/OrgCostPeriods)
}

func TestFirstPeriodHasNoFeesAndParPrice(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	subscribeApproved(cur, a, 1)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	ProposeNAV(cross(cur), marks(0, 0), commit)
	eq(t, "no fee before shares", cur0.fee, 0)
	eq(t, "par", cur0.navps, Par)
}

func annual(base, bps, secs int64) int64 {
	if secs > PeriodSeconds {
		secs = PeriodSeconds
	}
	return fundmath.AnnualCharge(base, bps, secs)
}
