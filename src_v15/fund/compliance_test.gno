package fund

import "testing"

// The agent's calls need a session key. A master key (any normal signer,
// the officer included) is refused: the agent can only recommend, through
// its session, and never decides.
func TestAgentCallsNeedASessionKey(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("w")
	for _, signer := range []address{tOfficer, tManager, w} {
		testing.SetRealm(testing.NewUserRealm(signer))
		mustPanicWith(t, "session key required", func() { RecommendWallet(cross(cur), w, commit) })
		mustPanicWith(t, "session key required", func() { RecommendSubscription(cross(cur), 1, commit) })
		mustPanicWith(t, "session key required", func() { PostListSnapshot(cross(cur), "UN", "2026-11-29", commit) })
	}
	mustPanicWith(t, "session key required", func() { CheckAgent(tOfficer) })
}

func TestOnlyTheOfficerDecides(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("w")
	for _, signer := range []address{tManager, tAdmin, tReviewer, tAuditor, w} {
		testing.SetRealm(testing.NewUserRealm(signer))
		mustPanicWith(t, "compliance officer only", func() { DecideWallet(cross(cur), w, true, 365, commit) })
		mustPanicWith(t, "compliance officer only", func() { Restrict(cross(cur), w, commit) })
		mustPanicWith(t, "compliance officer only", func() { DecideSubscription(cross(cur), 1, true, commit) })
	}
}

func TestDecideWalletEligibleWithExpiry(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("w")
	ok, _, restricted := WalletStatus(w)
	isTrue(t, "unknown wallet not eligible", !ok && !restricted)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	screened(w)
	DecideWallet(cross(cur), w, true, 10, commit)
	ok, exp, _ := WalletStatus(w)
	isTrue(t, "eligible", ok)
	eq(t, "expiry", exp, now()+10*86400)
	skipDays(11)
	ok, _, _ = WalletStatus(w)
	isTrue(t, "expired", !ok)
	contains(t, "trail", Render("trail"), "A wallet was found eligible, for 10 days")
	notContains(t, "trail names no wallet", Render("trail"), w.String())
}

func TestDecideWalletNotEligible(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("w")
	fundWallet(cur, w)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	screened(w)
	DecideWallet(cross(cur), w, false, 365, commit)
	ok, _, _ := WalletStatus(w)
	isTrue(t, "not eligible", !ok)
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "not eligible", func() { Subscribe(cross(cur), Lot) })
}

func TestDecideWalletRefusals(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("w")
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "validDays must be 1 to 365", func() { DecideWallet(cross(cur), w, true, 0, commit) })
	mustPanicWith(t, "validDays must be 1 to 365", func() { DecideWallet(cross(cur), w, true, 366, commit) })
	mustPanicWith(t, "role holders cannot invest", func() { DecideWallet(cross(cur), tManager, true, 30, commit) })
	mustPanicWith(t, "not an investor address", func() { DecideWallet(cross(cur), escrowAddr(), true, 30, commit) })
	mustPanic(t, "bad commitment", func() { DecideWallet(cross(cur), w, true, 30, "not-hex") })
}

func TestRestrictAndLift(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	Restrict(cross(cur), w, commit)
	_, _, restricted := WalletStatus(w)
	isTrue(t, "restricted", restricted)
	mustPanicWith(t, "already restricted", func() { Restrict(cross(cur), w, commit) })
	Lift(cross(cur), w, commit)
	_, _, restricted = WalletStatus(w)
	isTrue(t, "lifted", !restricted)
	mustPanicWith(t, "not restricted", func() { Lift(cross(cur), w, commit) })
	tr := Render("trail")
	contains(t, "trail restrict", tr, "A wallet was restricted")
	contains(t, "trail lift", tr, "A restriction was lifted")
}

func TestApproveNeedsEligibility(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("w")
	fundWallet(cur, w)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	screened(w)
	DecideWallet(cross(cur), w, true, 1, commit)
	testing.SetRealm(testing.NewUserRealm(w))
	id := Subscribe(cross(cur), Lot)
	skipDays(2)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "eligibility has expired", func() { DecideSubscription(cross(cur), id, true, commit) })
}

func TestRejectRefundsAtOnce(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	before := tusdBalance(w)
	testing.SetRealm(testing.NewUserRealm(w))
	id := Subscribe(cross(cur), 2*Lot)
	eq(t, "paid in", tusdBalance(w), before-2*Lot)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	DecideSubscription(cross(cur), id, false, commit)
	eq(t, "refunded", tusdBalance(w), before)
	eq(t, "escrow book", escrowBook, 0)
	mustPanicWith(t, "unknown or closed subscription", func() { DecideSubscription(cross(cur), id, true, commit) })
}

func TestRestrictedSubscriptionIsHeldNotRefunded(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	id := Subscribe(cross(cur), Lot)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	Restrict(cross(cur), w, commit)
	mustPanicWith(t, "the subscription is held", func() { DecideSubscription(cross(cur), id, false, commit) })
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "the subscription is held", func() { CancelSubscription(cross(cur), id) })
	eq(t, "still in escrow", escrowBook, Lot)
}

func TestRestrictedOrdersAreNotDealt(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	w := newInvestor(cur, "w")
	subscribeApproved(cur, a, 1)
	subscribeApproved(cur, w, 1)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	Restrict(cross(cur), w, commit)
	runPeriod(cur, t, marks(0, 0))
	eq(t, "a issued", shares(a), 100*u)
	eq(t, "w held, no shares", shares(w), 0)
	eq(t, "w's money still in escrow", escrowBook, Lot)
	// Once lifted, the held subscription is dealt at the next NAV.
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	Lift(cross(cur), w, commit)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	if shares(w) == 0 {
		t.Errorf("w's subscription should be dealt after the lift")
	}
}

func TestScreeningTotalsCounted(cur realm, t *testing.T) {
	freshFund(cur)
	a := newInvestor(cur, "a")
	newInvestor(cur, "b")
	// v14: wallet decisions need a screening; both were screened
	eq(t, "screened wallet decisions", walletsScreened, 2)
	eq(t, "unscreened wallet decisions", walletsUnscreened, 0)
	// a subscription approved without a screening is counted apart
	subscribeApproved(cur, a, 1)
	eq(t, "unscreened subscription decisions", decisionsUnscreened, 1)
	eq(t, "screened subscription decisions", decisionsScreened, 0)
	contains(t, "factsheet wallets", Render(""), "Wallet decisions after an agent screening: 2 · without one")
	contains(t, "factsheet subscriptions", Render(""), "Subscription decisions after an agent screening: 0 · without one: 1")
}

func TestNoComplianceDecisionOnASubAccount(cur realm, t *testing.T) {
	freshFund(cur)
	nomineePath = selfPath + "/nominee"
	a := subAccountAddr(commit)
	subAccounts.Set(a.String(), true)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "handled by the nominee", func() { DecideWallet(cross(cur), a, true, 30, commit) })
	mustPanicWith(t, "handled by the nominee", func() { Restrict(cross(cur), a, commit) })
	mustPanicWith(t, "handled by the nominee", func() { CompelRedemption(cross(cur), a, commit) })
}
