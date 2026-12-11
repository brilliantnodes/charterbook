package fund

import "testing"

func TestSubscribeWholeLotsOnly(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "multiple of one lot", func() { Subscribe(cross(cur), Lot-1) })
	mustPanicWith(t, "multiple of one lot", func() { Subscribe(cross(cur), Lot+u) })
	mustPanicWith(t, "multiple of one lot", func() { Subscribe(cross(cur), 0) })
	id := Subscribe(cross(cur), 3*Lot)
	eq(t, "id", id, 1)
	eq(t, "escrow book", escrowBook, 3*Lot)
	eq(t, "not yet approved", approvedEscrow, 0)
}

func TestSubscribeRefusesRolesAndFundAccounts(cur realm, t *testing.T) {
	freshFund(cur)
	for _, r := range []address{tManager, tAdmin, tReviewer, tOfficer, tAuditor} {
		testing.SetRealm(testing.NewUserRealm(r))
		mustPanicWith(t, "role holders cannot invest", func() { Subscribe(cross(cur), Lot) })
	}
}

func TestSubscribeNeedsAllowance(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("w")
	eligible(cur, w)
	testing.SetRealm(testing.NewUserRealm(w))
	// On chain the failed transaction reverts everything; the test VM's
	// revive does not roll state back, so only the refusal is checked.
	mustPanic(t, "no tUSD approved", func() { Subscribe(cross(cur), Lot) })
}

func TestOneSubscriptionInEscrowAtATime(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	Subscribe(cross(cur), Lot)
	mustPanicWith(t, "already has a subscription in escrow", func() { Subscribe(cross(cur), Lot) })
}

func TestCancelPendingSubscription(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	before := tusdBalance(w)
	testing.SetRealm(testing.NewUserRealm(w))
	id := Subscribe(cross(cur), Lot)
	CancelSubscription(cross(cur), id)
	eq(t, "refunded", tusdBalance(w), before)
	eq(t, "escrow book", escrowBook, 0)
}

func TestCancelOnlyYourOwn(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	other := newInvestor(cur, "other")
	testing.SetRealm(testing.NewUserRealm(w))
	id := Subscribe(cross(cur), Lot)
	testing.SetRealm(testing.NewUserRealm(other))
	mustPanicWith(t, "not your subscription", func() { CancelSubscription(cross(cur), id) })
}

func TestAcceptedSubscriptionIsIrrevocable(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	id := subscribeApproved(cur, w, 1)
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "irrevocable", func() { CancelSubscription(cross(cur), id) })
	eq(t, "approved escrow", approvedEscrow, Lot)
}

func TestAcceptedSubscriptionComesBackIfNoLongerEligible(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	before := tusdBalance(w)
	id := subscribeApproved(cur, w, 1)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	screened(w)
	DecideWallet(cross(cur), w, false, 30, commit)
	testing.SetRealm(testing.NewUserRealm(w))
	CancelSubscription(cross(cur), id)
	eq(t, "refunded", tusdBalance(w), before)
	eq(t, "approved escrow", approvedEscrow, 0)
}

func TestRefundExpiredAfterTwoPeriods(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	subscribeApproved(cur, a, 1) // so periods have shares
	w := newInvestor(cur, "w")
	before := tusdBalance(w)
	testing.SetRealm(testing.NewUserRealm(w))
	id := Subscribe(cross(cur), Lot) // never decided
	anyone := newAddr("anyone")
	testing.SetRealm(testing.NewUserRealm(anyone))
	mustPanicWith(t, "refundable from period 3", func() { RefundExpired(cross(cur), id) })
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(anyone))
	mustPanicWith(t, "refundable from period 3", func() { RefundExpired(cross(cur), id) })
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(anyone))
	RefundExpired(cross(cur), id)
	eq(t, "refunded to the subscriber", tusdBalance(w), before)
}

func TestPendingSubscriptionIsNotDealt(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	w := newInvestor(cur, "w")
	subscribeApproved(cur, a, 1)
	testing.SetRealm(testing.NewUserRealm(w))
	Subscribe(cross(cur), Lot)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "pending gets no shares", shares(w), 0)
	eq(t, "still in escrow", escrowBook, Lot)
}

func TestRedemptionRequestRules(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "no shares to redeem", func() { RequestRedemption(cross(cur), 1) })
	subscribeApproved(cur, w, 3)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "0 (whole holding) to 100,000", func() { RequestRedemption(cross(cur), -1) })
	mustPanicWith(t, "0 (whole holding) to 100,000", func() { RequestRedemption(cross(cur), MaxLotsPerRequest+1) })
	id := RequestRedemption(cross(cur), 1)
	eq(t, "id", id, 1)
	mustPanicWith(t, "already has an open redemption request", func() { RequestRedemption(cross(cur), 1) })
	mustPanicWith(t, "has an open redemption request", func() { Subscribe(cross(cur), Lot) })
	contains(t, "trail", Render("trail"), "Redemption request #1: 1 lot(s)")
}

func TestNoRedemptionWhileSubscriptionInEscrow(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	subscribeApproved(cur, w, 2)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(w))
	Subscribe(cross(cur), Lot)
	mustPanicWith(t, "has a subscription in escrow", func() { RequestRedemption(cross(cur), 1) })
}

func TestWithdrawSubscriptionOnlyAfterTheInvestorAsks(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	before := tusdBalance(w)
	id := subscribeApproved(cur, w, 1)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "has not asked", func() { WithdrawSubscription(cross(cur), id, "investor-request") })
	testing.SetRealm(testing.NewUserRealm(w))
	AskToWithdraw(cross(cur))
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "administrator only", func() { WithdrawSubscription(cross(cur), id, "investor-request") })
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	WithdrawSubscription(cross(cur), id, "investor-request")
	eq(t, "refunded", tusdBalance(w), before)
	contains(t, "trail", Render("trail"), "withdrawn at the investor")
}

func TestWithdrawRedemptionOnlyAfterTheInvestorAsks(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	subscribeApproved(cur, w, 2)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(w))
	id := RequestRedemption(cross(cur), 1)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "has not asked", func() { WithdrawRedemption(cross(cur), id, "investor-request") })
	testing.SetRealm(testing.NewUserRealm(w))
	AskToWithdraw(cross(cur))
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	WithdrawRedemption(cross(cur), id, "investor-request")
	eq(t, "no open request", int64(openReds.Size()), 0)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "shares kept", shares(w), 200*u)
}

func TestAskInAnEarlierPeriodDoesNotCount(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	subscribeApproved(cur, a, 1)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	id := Subscribe(cross(cur), Lot)
	AskToWithdraw(cross(cur))
	runPeriod(cur, t, marks(0, 0)) // pending: stays in escrow
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "has not asked to withdraw it in this period", func() { WithdrawSubscription(cross(cur), id, "investor-request") })
}

func TestAskToWithdrawNeedsAnOrder(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "no open order", func() { AskToWithdraw(cross(cur)) })
}

func TestOrdersOnlyWhileOpen(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	w := newInvestor(cur, "w")
	subscribeApproved(cur, a, 1)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "not allowed in state Cut-off", func() { Subscribe(cross(cur), Lot) })
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "not allowed in state Cut-off", func() { DecideSubscription(cross(cur), 1, true, commit) })
}

func TestClosedToSubscriptions(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "manager only", func() { CloseSubscriptions(cross(cur)) })
	testing.SetRealm(testing.NewUserRealm(tManager))
	CloseSubscriptions(cross(cur))
	mustPanicWith(t, "already closed", func() { CloseSubscriptions(cross(cur)) })
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "closed to new subscriptions", func() { Subscribe(cross(cur), Lot) })
	testing.SetRealm(testing.NewUserRealm(tManager))
	ReopenSubscriptions(cross(cur))
	mustPanicWith(t, "open to subscriptions", func() { ReopenSubscriptions(cross(cur)) })
	testing.SetRealm(testing.NewUserRealm(w))
	Subscribe(cross(cur), Lot)
	_, closedNow, _, _ := Status()
	isTrue(t, "status open", !closedNow)
}

func TestStalledPeriodLetsSubscribersOut(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	w := newInvestor(cur, "w")
	subscribeApproved(cur, a, 1)
	runPeriod(cur, t, marks(0, 0))
	before := tusdBalance(w)
	id := subscribeApproved(cur, w, 1)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "not allowed in state Cut-off", func() { CancelSubscription(cross(cur), id) })
	skipDays(8) // no NAV for more than 7 days
	testing.SetRealm(testing.NewUserRealm(w))
	CancelSubscription(cross(cur), id)
	eq(t, "refunded from a stalled period", tusdBalance(w), before)
}
