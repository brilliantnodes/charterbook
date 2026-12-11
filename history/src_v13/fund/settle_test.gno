package fund

import (
	"testing"

	"gno.land/r/cbtest/charterbook/tusd"
)

// bigFund: eleven investors with 2 lots each (220,000 tUSD, 2,200 shares),
// so the gate (10% of NAV after fees) is just over two lots. Period 2 is open.
func bigFund(cur realm, t *testing.T) []address {
	freshFund(cur)
	var ws []address
	for i := 0; i < 11; i++ {
		w := newInvestor(cur, "big")
		subscribeApproved(cur, w, 2)
		ws = append(ws, w)
	}
	runPeriod(cur, t, marks(0, 0))
	return ws
}

func TestSettleRefusesBadBatchSizes(cur realm, t *testing.T) {
	freshFund(cur)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "not allowed in state Open", func() { Settle(cross(cur), 10) })
	CutOff(cross(cur))
	no := ProposeNAV(cross(cur), marks(0, 0), commit)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveNAV(cross(cur), no, false)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "max must be 1 to 100", func() { Settle(cross(cur), 0) })
	mustPanicWith(t, "max must be 1 to 100", func() { Settle(cross(cur), 101) })
}

func TestSettleInSmallBatchesGivesTheSameResult(cur realm, t *testing.T) {
	freshFund(cur)
	var ws []address
	for i := 0; i < 7; i++ {
		w := newInvestor(cur, "batch")
		subscribeApproved(cur, w, 1)
		ws = append(ws, w)
	}
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	no := ProposeNAV(cross(cur), marks(0, 0), commit)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveNAV(cross(cur), no, false)
	calls := 0
	anyone := newAddr("anyone")
	for {
		testing.SetRealm(testing.NewUserRealm(anyone)) // anyone may settle
		calls++
		if Settle(cross(cur), 1) == "period settled" {
			break
		}
		if calls > 200 {
			t.Fatalf("did not finish")
		}
	}
	isTrue(t, "took several calls", calls > 7)
	for _, w := range ws {
		eq(t, "shares", shares(w), 100*u)
	}
	eq(t, "shares in issue", sharesInIssue, 700*u)
}

func TestGateLimitsRedemptionsToTenPercent(cur realm, t *testing.T) {
	ws := bigFund(cur, t)
	// Three investors ask for everything: 60,000 against a gate of about 22,000.
	for _, w := range ws[:3] {
		testing.SetRealm(testing.NewUserRealm(w))
		RequestRedemption(cross(cur), 0)
	}
	skipDays(30)
	cash0 := bookCash
	runPeriod(cur, t, marks(0, 0))
	paid := cash0 - bookCash
	// No pro-rata share reaches a whole lot, so round 2 pays the first
	// request whose rest fits the gate; the last-exit rule then pays the
	// second from cash (its rest is below 20,000); the third is carried.
	eq(t, "first exit paid in full", shares(ws[0]), 0)
	eq(t, "second paid above the gate", shares(ws[1]), 0)
	eq(t, "requests carried", int64(openReds.Size()), 1)
	eq(t, "third still invested", shares(ws[2]), 200*u)
	if paid > cash0/10+Lot+MinHolding {
		t.Errorf("above the gate by more than one last exit: paid %d", paid)
	}
}

func TestCarriedRequestsAreServedFirst(cur realm, t *testing.T) {
	// Eight holders of 3 lots (240,000; gate about 24,000). One lot of a
	// 3-lot holding is a partial request (two lots stay, above the minimum).
	freshFund(cur)
	var ws []address
	for i := 0; i < 8; i++ {
		w := newInvestor(cur, "three")
		subscribeApproved(cur, w, 3)
		ws = append(ws, w)
	}
	runPeriod(cur, t, marks(0, 0))
	// Three one-lot requests against a gate of about 24,000: two paid, one carried.
	for _, w := range ws[:3] {
		testing.SetRealm(testing.NewUserRealm(w))
		RequestRedemption(cross(cur), 1)
	}
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "one carried", int64(openReds.Size()), 1)
	// Next period a new request competes, but the carried one is served first.
	testing.SetRealm(testing.NewUserRealm(ws[5]))
	RequestRedemption(cross(cur), 1)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "both served", int64(openReds.Size()), 0)
	for _, w := range ws[:3] {
		if shares(w) >= 300*u || shares(w) < 190*u {
			t.Errorf("each of the first three had one lot paid, got %d shares", shares(w))
		}
	}
}

func TestPartialRedemptionInWholeLots(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	subscribeApproved(cur, w, 5)
	for i := 0; i < 2; i++ { // 160,000 more, so the gate is about 21,000
		o := newInvestor(cur, "other")
		subscribeApproved(cur, o, 8)
	}
	o := newInvestor(cur, "other")
	subscribeApproved(cur, o, 1)
	runPeriod(cur, t, marks(0, 0))
	before := tusd.BalanceOf(w)
	testing.SetRealm(testing.NewUserRealm(w))
	RequestRedemption(cross(cur), 2)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "two lots paid exactly", tusd.BalanceOf(w)-before, 2*Lot)
	if shares(w) <= 290*u || shares(w) >= 310*u {
		t.Errorf("about 300 shares should remain, got %d", shares(w))
	}
}

func TestRedemptionBelowMinimumBecomesFullExit(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	other := newInvestor(cur, "other")
	subscribeApproved(cur, w, 1)
	subscribeApproved(cur, other, 5)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(w))
	RequestRedemption(cross(cur), 1) // 1 lot of a 1-lot holding: all of it
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "full exit", shares(w), 0)
}

func TestRedemptionDealtNextPeriodOnly(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	other := newInvestor(cur, "other")
	subscribeApproved(cur, other, 3)
	subscribeApproved(cur, w, 2)
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "no shares to redeem", func() { RequestRedemption(cross(cur), 1) })
}

func TestManagerFeesPaidAtSettlement(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	adm := tusd.BalanceOf(tAdminPay)
	bank := tusd.BalanceOf(tBankPay)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	if tusd.BalanceOf(tAdminPay) <= adm || tusd.BalanceOf(tBankPay) <= bank {
		t.Errorf("administration and bank fees should be paid")
	}
	h := history.Get(pad(2))
	isTrue(t, "period 2 recorded", h != nil)
	eq(t, "set-up costs written off", orgLeft, OrgCostTotal-OrgCostTotal/OrgCostPeriods)
}

func TestPerformanceFeeOnlyAboveTheMark(cur realm, t *testing.T) {
	a, b := fundedTo3(cur, t)
	mgr := tusd.BalanceOf(tManager)
	testing.SetRealm(testing.NewUserRealm(b))
	RequestRedemption(cross(cur), 0)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0)) // NAV per share falls by the fees: no gain
	rec := history.Get(pad(2)).(*record)
	eq(t, "no performance fee at a loss", rec.perfFee, 0)
	// The manager got its scheduled fees only.
	isTrue(t, "manager paid scheduled fees", tusd.BalanceOf(tManager)-mgr <= rec.fee)
	eq(t, "mark kept", HighWaterMark(a), Par)
}

func TestCrystallisationAfterSixPeriods(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	// Mark a gain on an instrument the fund holds.
	testing.SetRealm(testing.NewUserRealm(tManager))
	out := ProposeOutflow(cross(cur), "NOTE-X", 15_000*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveOutflow(cross(cur), out)
	mark := int64(15_000 * u)
	for p := int64(0); p < CrystalliseEvery; p++ {
		skipDays(30)
		mark += 600 * u
		runPeriod(cur, t, marks(mark, 0))
	}
	if HighWaterMark(a) <= Par {
		t.Errorf("the mark should move up at crystallisation, got %d", HighWaterMark(a))
	}
	if shares(a) >= 200*u {
		t.Errorf("shares worth the fee are cancelled: still %d", shares(a))
	}
	contains(t, "note kind", Render("notes/"+a.String()), "Performance fee crystallised")
}

func TestLastInvestorExitWindsTheFundDown(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	subscribeApproved(cur, w, 1)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(w))
	RequestRedemption(cross(cur), 0)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	isTrue(t, "winding down", windingDown)
	contains(t, "trail", Render("trail"), "The last investor asked to redeem everything")
}

func TestWindDownPaysOutAndCloses(cur realm, t *testing.T) {
	a, b := fundedTo3(cur, t)
	ba, bb := tusd.BalanceOf(a), tusd.BalanceOf(b)
	testing.SetRealm(testing.NewUserRealm(tManager))
	no := ProposeWindDown(cross(cur), "manager-decision")
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveWindDown(cross(cur), no)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	isTrue(t, "wound down", windingDown)
	eq(t, "final distribution cancels every share", sharesInIssue, 0)
	ga, gb := tusd.BalanceOf(a)-ba, tusd.BalanceOf(b)-bb
	if ga < 2*gb-2 || ga > 2*gb+2 {
		t.Errorf("pro rata: a got %d, b got %d", ga, gb)
	}
	testing.SetRealm(testing.NewUserRealm(tManager))
	ProposeClosure(cross(cur))
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveClosure(cross(cur))
	_, _, _, closed := Status()
	isTrue(t, "closed", closed)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "the fund is closed", func() { ProposeSuspension(cross(cur), "market-closed", 1) })
}

func TestRestrictedHolderPaymentIsSetAsideInAWindDown(cur realm, t *testing.T) {
	a, b := fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	Restrict(cross(cur), b, commit)
	testing.SetRealm(testing.NewUserRealm(tManager))
	no := ProposeWindDown(cross(cur), "manager-decision")
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveWindDown(cross(cur), no)
	bb := tusd.BalanceOf(b)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "nothing paid to the restricted holder", tusd.BalanceOf(b), bb)
	isTrue(t, "set aside", totalHeld > 0)
	_ = a
	anyone := newAddr("anyone")
	testing.SetRealm(testing.NewUserRealm(anyone))
	mustPanic(t, "not while restricted", func() { ReleaseHeldPayment(cross(cur), b) })
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	Lift(cross(cur), b, commit)
	testing.SetRealm(testing.NewUserRealm(anyone))
	ReleaseHeldPayment(cross(cur), b)
	isTrue(t, "paid once lifted", tusd.BalanceOf(b) > bb)
	eq(t, "nothing held", totalHeld, 0)
}

func TestOrphanMoneyStopsNewSubscriptions(cur realm, t *testing.T) {
	freshFund(cur)
	orphanAt := func() bool { return orphanMoney() }
	isTrue(t, "empty new fund takes subscriptions", !orphanAt())
	sharesInIssue, bookCash = 0, 5*u
	isTrue(t, "money with no shares stops dealing", orphanAt())
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "no subscription is taken", func() { Subscribe(cross(cur), Lot) })
	bookCash = 0
}

// lastNAVBefore is the NAV the gate is measured on (cash only here).
func lastNAVBefore(cash int64) int64 { return cash }
