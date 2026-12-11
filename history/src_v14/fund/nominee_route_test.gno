package fund

import (
	"testing"

	"gno.land/r/cbtest/charterbook/tusd"
)

const subA = "d992940011883f7cfa9415c314b581a8db05c34849056c4c9f09b69734de464c"
const subB = "1111111111111111111111111111111111111111111111111111111111111111"

// nomineeFund launches a fund with a nominee registered at its sub-realm
// path; the nominee confirms itself, is found eligible, holds tUSD and has
// approved the fund. Tests then act as the nominee's code realm.
func nomineeFund(cur realm) string {
	configureFund(cur)
	path := selfPath + "/nominee"
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	RegisterNominee(cross(cur), path)
	testing.SetRealm(testing.NewCodeRealm(path))
	ConfirmNominee(cross(cur))
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	SetCrystalliseMinDays(cross(cur), 0)
	Launch(cross(cur))
	eligible(cur, nomineeAddr)
	donor := newAddr("nominee-donor")
	testing.SetRealm(testing.NewUserRealm(donor))
	tusd.Faucet(cross(cur))
	tusd.Transfer(cross(cur), nomineeAddr, tusd.FaucetAmount)
	testing.SetRealm(testing.NewCodeRealm(path))
	tusd.Approve(cross(cur), fundAddr(), tusd.FaucetAmount)
	return path
}

func TestNomineeConfirmsItselfBeforeLaunch(cur realm, t *testing.T) {
	nomineeFund(cur)
	isTrue(t, "confirmed", nomineeConfirmed)
	isTrue(t, "launched", Launched())
	isTrue(t, "the nominee is a fund account", isFundAccount(nomineeAddr))
}

func TestOnlyTheNomineeRealmPlacesSubAccountOrders(cur realm, t *testing.T) {
	nomineeFund(cur)
	w := newInvestor(cur, "w")
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "nominee realm only", func() { SubscribeFor(cross(cur), subA, Lot) })
	mustPanicWith(t, "nominee realm only", func() { RegisterSubAccountFor(cross(cur), subA) })
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/other/realm"))
	mustPanicWith(t, "nominee realm only", func() { RequestRedemptionFor(cross(cur), subA, 1) })
}

func TestSubAccountSubscriptionIsPreApprovedAndDealt(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	testing.SetRealm(testing.NewCodeRealm(path))
	RegisterSubAccountFor(cross(cur), subA)
	id := SubscribeFor(cross(cur), subA, Lot)
	isTrue(t, "approved by the officer's batch attestation", getSub(id).status == subApproved)
	runPeriod(cur, t, marks(0, 0))
	s, _ := HoldingOf(subA)
	eq(t, "sub-account shares", s, 100*u)
	accounts, nsh := NomineeTotals()
	eq(t, "nominee accounts", accounts, 1)
	eq(t, "nominee shares", nsh, 100*u)
	contains(t, "factsheet", Render(""), "nominee: 1 sub-accounts, 100.000000 shares")
}

func TestNoInvestorWalletInTheNomineeRegister(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	testing.SetRealm(testing.NewCodeRealm(path))
	SubscribeFor(cross(cur), subA, Lot)
	runPeriod(cur, t, marks(0, 0))
	reg := subAccountAddr(subA)
	isTrue(t, "register entry is the derived address", shares(reg) == 100*u)
	isTrue(t, "it is a sub-account", isSubAccount(reg))
	contains(t, "notes page by sub-account", Render("notes/sub/"+subA), "Subscription")
}

func TestRegisteredSubAccountRefusesComplianceDecisions(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	testing.SetRealm(testing.NewCodeRealm(path))
	RegisterSubAccountFor(cross(cur), subB)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "handled by the nominee", func() { DecideWallet(cross(cur), subAccountAddr(subB), true, 30, commit) })
}

func TestAddressWithAStatusCannotBecomeASubAccount(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	screened(subAccountAddr(subB))
	DecideWallet(cross(cur), subAccountAddr(subB), true, 30, commit)
	testing.SetRealm(testing.NewCodeRealm(path))
	mustPanicWith(t, "already has a compliance status", func() { RegisterSubAccountFor(cross(cur), subB) })
	mustPanicWith(t, "already has a compliance status", func() { SubscribeFor(cross(cur), subB, Lot) })
}

func TestRestrictedNomineeHoldsAllItsOrders(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	testing.SetRealm(testing.NewCodeRealm(path))
	SubscribeFor(cross(cur), subA, Lot)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	Restrict(cross(cur), nomineeAddr, commit)
	runPeriod(cur, t, marks(0, 0))
	s, _ := HoldingOf(subA)
	eq(t, "held, not dealt", s, 0)
	eq(t, "still in escrow", escrowBook, Lot)
	testing.SetRealm(testing.NewCodeRealm(path))
	mustPanicWith(t, "not eligible, or is restricted", func() { SubscribeFor(cross(cur), subB, Lot) })
}

func TestSubAccountRedemptionPaysTheNominee(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	w := newInvestor(cur, "w")
	subscribeApproved(cur, w, 3)
	testing.SetRealm(testing.NewCodeRealm(path))
	SubscribeFor(cross(cur), subA, Lot)
	runPeriod(cur, t, marks(0, 0))
	pool := tusd.BalanceOf(nomineeAddr)
	testing.SetRealm(testing.NewCodeRealm(path))
	RequestRedemptionFor(cross(cur), subA, 0)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	s, _ := HoldingOf(subA)
	eq(t, "sub-account left", s, 0)
	isTrue(t, "proceeds went to the nominee", tusd.BalanceOf(nomineeAddr) > pool)
}

func TestNomineeCancelOnlyInAStalledPeriod(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	w := newInvestor(cur, "w")
	subscribeApproved(cur, w, 1)
	testing.SetRealm(testing.NewCodeRealm(path))
	SubscribeFor(cross(cur), subA, Lot)
	mustPanicWith(t, "only a stalled period", func() { CancelFor(cross(cur), subA) })
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	skipDays(8)
	pool := tusd.BalanceOf(nomineeAddr)
	testing.SetRealm(testing.NewCodeRealm(path))
	CancelFor(cross(cur), subA)
	eq(t, "refunded to the nominee", tusd.BalanceOf(nomineeAddr), pool+Lot)
}

func TestSubAccountIdMustBe64Hex(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	testing.SetRealm(testing.NewCodeRealm(path))
	mustPanic(t, "short id", func() { RegisterSubAccountFor(cross(cur), "abc") })
	mustPanic(t, "not hex", func() { SubscribeFor(cross(cur), "zz"+subA[2:], Lot) })
}
