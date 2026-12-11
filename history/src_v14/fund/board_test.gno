package fund

import (
	"testing"

	"gno.land/r/cbtest/charterbook/tusd"
)

// --- suspension ---

func TestSuspensionNeedsTwoKeysAndANumber(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "reason code not allowed", func() { ProposeSuspension(cross(cur), "bored", 5) })
	mustPanicWith(t, "days must be 1 to 30", func() { ProposeSuspension(cross(cur), "market-closed", 31) })
	first := ProposeSuspension(cross(cur), "market-closed", 5)
	second := ProposeSuspension(cross(cur), "assets-illiquid", 10)
	until, _, _, _ := Status()
	eq(t, "not suspended on one key", until, 0)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "the pending proposal is", func() { ApproveSuspension(cross(cur), first) })
	ApproveSuspension(cross(cur), second)
	until, _, _, _ = Status()
	eq(t, "suspended for 10 days", until, now()+10*86400)
}

func TestSuspensionEndsByItself(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	no := ProposeSuspension(cross(cur), "market-closed", 3)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveSuspension(cross(cur), no)
	isTrue(t, "suspended", isSuspended())
	skipDays(4)
	isTrue(t, "over", !isSuspended())
}

func TestSuspendedPeriodDealsNothing(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	w := newInvestor(cur, "w")
	subscribeApproved(cur, w, 1)
	testing.SetRealm(testing.NewUserRealm(a))
	RequestRedemption(cross(cur), 1)
	testing.SetRealm(testing.NewUserRealm(tManager))
	no := ProposeSuspension(cross(cur), "valuation-unavailable", 30)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveSuspension(cross(cur), no)
	skipDays(1)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "no shares issued", shares(w), 0)
	eq(t, "no shares cancelled", shares(a), 200*u)
	eq(t, "orders wait", int64(openReds.Size()), 1)
	eq(t, "subscription still in escrow", escrowBook, Lot)
}

func TestLiftSuspensionWithTwoKeys(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "not suspended", func() { ProposeLiftSuspension(cross(cur)) })
	no := ProposeSuspension(cross(cur), "market-closed", 20)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveSuspension(cross(cur), no)
	testing.SetRealm(testing.NewUserRealm(tManager))
	lift := ProposeLiftSuspension(cross(cur))
	isTrue(t, "still suspended on one key", isSuspended())
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveSuspension(cross(cur), lift)
	isTrue(t, "lifted", !isSuspended())
}

func TestSuspensionProposalExpiresWithItsPeriod(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	no := ProposeSuspension(cross(cur), "market-closed", 5)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "earlier period", func() { ApproveSuspension(cross(cur), no) })
}

func TestDeclineSuspensionEitherKey(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	ProposeSuspension(cross(cur), "market-closed", 5)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	DeclineSuspension(cross(cur))
	mustPanicWith(t, "nothing to approve", func() { ApproveSuspension(cross(cur), 1) })
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "manager or valuation reviewer only", func() { DeclineSuspension(cross(cur)) })
}

// --- compulsory redemption ---

func TestCompelRedemptionOfficerOnly(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "compliance officer only", func() { CompelRedemption(cross(cur), a, commit) })
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	id := CompelRedemption(cross(cur), a, commit)
	r := getRed(id)
	isTrue(t, "full and compulsory", r.full && r.compulsory)
	testing.SetRealm(testing.NewUserRealm(a))
	mustPanicWith(t, "cannot be withdrawn", func() { AskToWithdraw(cross(cur)) })
	notContains(t, "reason stays off-chain", Render("trail"), "not eligible because")
}

func TestCompulsoryRedemptionIsPaidInFull(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	before := tusd.BalanceOf(a)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	CompelRedemption(cross(cur), a, commit)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "no shares left", shares(a), 0)
	if tusd.BalanceOf(a) <= before {
		t.Errorf("the holder was not paid")
	}
	isTrue(t, "a compulsory exit does not wind the fund down", !windingDown)
}

func TestCompelTurnsAnOpenRequestCompulsory(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(a))
	id := RequestRedemption(cross(cur), 1)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	got := CompelRedemption(cross(cur), a, commit)
	eq(t, "same request", got, id)
	isTrue(t, "now full", getRed(id).full && getRed(id).compulsory)
}

func TestMinimumHoldingNeedsNoticeAndTwoKeys(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "not below the minimum", func() { NoticeBelowMinimum(cross(cur), a) })
	mustPanicWith(t, "no notice given", func() { ProposeMinimumRedemption(cross(cur), a) })
}

// --- wind-down and closure ---

func TestWindDownNeedsTwoKeysInTheSamePeriod(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "reason code not allowed", func() { ProposeWindDown(cross(cur), "whim") })
	no := ProposeWindDown(cross(cur), "manager-decision")
	_, _, wd, _ := Status()
	isTrue(t, "not on one key", !wd)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "the pending proposal is", func() { ApproveWindDown(cross(cur), no+1) })
	ApproveWindDown(cross(cur), no)
	_, _, wd, _ = Status()
	isTrue(t, "approved", wd)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "being wound down", func() { Subscribe(cross(cur), Lot) })
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "being wound down", func() { ProposeOutflow(cross(cur), "NOTE-X", u) })
}

func TestWindDownProposalExpiresWithItsPeriod(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	no := ProposeWindDown(cross(cur), "too-small")
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "earlier period", func() { ApproveWindDown(cross(cur), no) })
}

func TestWithdrawAndDeclineWindDown(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	ProposeWindDown(cross(cur), "too-small")
	WithdrawWindDown(cross(cur))
	mustPanicWith(t, "no wind-down proposal pending", func() { WithdrawWindDown(cross(cur)) })
	ProposeWindDown(cross(cur), "too-small")
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	DeclineWindDown(cross(cur))
	mustPanicWith(t, "no wind-down proposed", func() { ApproveWindDown(cross(cur), 2) })
}

func TestClosureOnlyAfterAWindDown(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "not being wound down", func() { ProposeClosure(cross(cur)) })
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "no closure proposed", func() { ApproveClosure(cross(cur)) })
}

// --- stray Test Dollar ---

func TestStraySweptThenRefundedWithTwoKeys(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	sender := newAddr("sender")
	testing.SetRealm(testing.NewUserRealm(sender))
	tusd.Faucet(cross(cur))
	tusd.Transfer(cross(cur), fundAddr(), 777*u) // a mistake: Transfer instead of Approve
	cash0 := bookCash
	testing.SetRealm(testing.NewUserRealm(newAddr("outsider")))
	mustPanicWith(t, "valuation reviewer only", func() { SweepStray(cross(cur)) })
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	moved := SweepStray(cross(cur))
	isTrue(t, "moved at least the mistake", moved >= 777*u)
	eq(t, "the books do not change", bookCash, cash0)
	before := tusd.BalanceOf(sender)
	testing.SetRealm(testing.NewUserRealm(tManager))
	id := ProposeStrayRefund(cross(cur), sender, 777*u)
	mustPanicWith(t, "valuation reviewer only", func() { ApproveStrayRefund(cross(cur), id) })
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveStrayRefund(cross(cur), id)
	eq(t, "returned", tusd.BalanceOf(sender), before+777*u)
	eq(t, "the books still do not change", bookCash, cash0)
}

func TestStrayRefundCannotTouchBookedCash(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "within the stray Test Dollar", func() {
		ProposeStrayRefund(cross(cur), tNoteX, strayInCash()+1)
	})
	mustPanicWith(t, "invalid address", func() { ProposeStrayRefund(cross(cur), escrowAddr(), u) })
}

// --- audit ---

func TestAuditorRecordsEachEndedYearOnce(cur realm, t *testing.T) {
	freshFund(cur)
	launchYr := launchYear()
	testing.SetRealm(testing.NewUserRealm(tAuditor))
	mustPanicWith(t, "the year must have ended", func() { AttestAnnualReport(cross(cur), launchYr, commit) })
	skipDays(366)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "auditor only", func() { AttestAnnualReport(cross(cur), launchYr, commit) })
	testing.SetRealm(testing.NewUserRealm(tAuditor))
	mustPanicWith(t, "fund must have existed", func() { AttestAnnualReport(cross(cur), launchYr-1, commit) })
	AttestAnnualReport(cross(cur), launchYr, commit)
	mustPanicWith(t, "already recorded", func() { AttestAnnualReport(cross(cur), launchYr, commit) })
	contains(t, "audit status", Render("terms")+Render(""), "recorded at height")
}
