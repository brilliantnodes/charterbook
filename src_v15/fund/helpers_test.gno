package fund

// Test harness for the fund realm. State lives for the whole test run, so
// every scenario starts with freshFund, which puts every package variable
// back to its value after init and launches a fund with fixed role holders.
// Test Dollar balances live in the tusd realm and are not reset: each
// scenario uses new investor addresses, and checks balances as differences.

import (
	"strings"
	"testing"

	"gno.land/p/nt/avl/v0"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/ufmt/v0"

	"gno.land/r/cbtest/charterbook/tusd"
)

var (
	tDeployer = testutils.TestAddress("cb-deployer")
	tManager  = testutils.TestAddress("cb-manager")
	tAdmin    = testutils.TestAddress("cb-admin")
	tReviewer = testutils.TestAddress("cb-reviewer")
	tOfficer  = testutils.TestAddress("cb-officer")
	tAuditor  = testutils.TestAddress("cb-auditor")
	tAdminPay = testutils.TestAddress("cb-admin-pay")
	tBankPay  = testutils.TestAddress("cb-bank-pay")
	tAuditPay = testutils.TestAddress("cb-audit-pay")
	tNoteX    = testutils.TestAddress("cb-note-x")
	tBillY    = testutils.TestAddress("cb-bill-y")

	addrSeq int
)

const commit = "028fb95efff7af820c0962838dbb8a6cf6ed709dda93d2b026be061ca7b2115a"

// newAddr gives a fresh address, so the faucet's cooldown never bites.
func newAddr(name string) address {
	addrSeq++
	return testutils.TestAddress(ufmt.Sprintf("%s-%d", name, addrSeq))
}


// skip moves the chain on by n blocks (5 seconds each).
func skip(n int64) { testing.SkipHeights(n) }

// skipDays moves the clock on by d days.
func skipDays(d int64) { testing.SkipHeights(d * 86400 / 5) }

func resetFund() {
	deployer = tDeployer
	manager, administrator, reviewer, officer, auditor = "", "", "", "", ""
	agentSession, agentExpiry, launched = "", 0, false
	nomineePath, nomineeAddr, nomineeShares, nomineeAccounts = "", "", 0, 0
	nomineeConfirmed = false
	instruments, instrOrder = avl.NewTree(), nil
	providers, providerOrd = avl.NewTree(), nil
	owed, expenses, audits, notices = avl.NewTree(), avl.NewTree(), avl.NewTree(), avl.NewTree()
	pendingMin, heldCash, subAccounts = avl.NewTree(), avl.NewTree(), avl.NewTree()
	totalHeld, closedAt = 0, 0
	crystalliseMinDays = DefaultCrystalliseMinDays
	finalShares, finalHolders = 0, 0
	exitAddrs = nil
	registerPeriod, exitPeriodN, exitSharesN, exitHoldersN = 0, 0, 0, 0
	subscriptionsClosed, suspendedUntil, pendingSusp = false, 0, nil
	windDownProposed, windDownPeriod, windDownSeq, boardSeq = false, 0, 0, 0
	closureProposed, closureApproved, windDownApproved, windingDown = 0, false, false, false
	windDownReason, orgLeft, launchTime = "", OrgCostTotal, 0
	holders, pastTotals, eligibility = avl.NewTree(), avl.NewTree(), avl.NewTree()
	subs, activeSubs, reds, openReds = avl.NewTree(), avl.NewTree(), avl.NewTree(), avl.NewTree()
	outflows, receipts, strayRefunds = avl.NewTree(), avl.NewTree(), avl.NewTree()
	history, trail, lists, listLog = avl.NewTree(), avl.NewTree(), avl.NewTree(), avl.NewTree()
	nextSub, nextRed, nextOut, nextRcpt, nextExp, trailSeq, listSeq, nextStray = 0, 0, 0, 0, 0, 0, 0, 0
	bookCash, escrowBook, approvedEscrow, sharesInIssue = 0, 0, 0, 0
	cur0 = period{state: stateSetup}
	lastNAV, lastNAVps, refNAVps, lastStrikeTime, totalOwed = 0, 0, 0, 0, 0
	decisionsScreened, decisionsUnscreened = 0, 0
	walletsScreened, walletsUnscreened = 0, 0
	requests, requestSeq = avl.NewTree(), 0
	roleChangeNoticeDays, roleSeq, pendingRole, deskNote = DefaultRoleChangeNoticeDays, 0, nil, ""
	notes, notesByKey, noteSeq = avl.NewTree(), avl.NewTree(), 0
	crystDue, lastCrystPeriod, lastCrystTime = false, 0, 0
}

// configureFund resets the fund and runs the deployer's set-up, without
// launching.
func configureFund(cur realm) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	Configure(cross(cur), tManager, tAdmin, tReviewer, tOfficer, tAuditor)
	AddProvider(cross(cur), "ADMIN", tAdminPay)
	AddProvider(cross(cur), "BANK", tBankPay)
	AddProvider(cross(cur), "AUDIT", tAuditPay)
	AddInstrument(cross(cur), "NOTE-X", "Note X, fictional 6-month note", tNoteX)
	AddInstrument(cross(cur), "BILL-Y", "Bill Y, fictional bill", tBillY)
}

// freshFund resets and launches a fund (no nominee). Period 1 is open.
func freshFund(cur realm) {
	configureFund(cur)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	SetCrystalliseMinDays(cross(cur), 0)
	Launch(cross(cur))
}

// fundWallet gives w enough tUSD (one faucet claim: 100,000) and approves
// the fund for all of it.
func fundWallet(cur realm, w address) {
	testing.SetRealm(testing.NewUserRealm(w))
	tusd.Faucet(cross(cur))
	tusd.Approve(cross(cur), fundAddr(), tusd.FaucetAmount)
}

// screened marks w as screened by the agent. The agent signs with a session
// key, which gno test cannot make, so the tests set the record directly
// (the session checks are tested in compliance_test.gno).
func screened(w address) {
	st := getStatus(w)
	if st == nil {
		st = &status{}
		eligibility.Set(w.String(), st)
	}
	st.screened = true
}

// eligible makes the officer find w eligible for a year, after a screening.
func eligible(cur realm, w address) {
	screened(w)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	DecideWallet(cross(cur), w, true, 365, commit)
}

// newInvestor: a funded, eligible wallet.
func newInvestor(cur realm, name string) address {
	w := newAddr(name)
	fundWallet(cur, w)
	eligible(cur, w)
	return w
}

// subscribeApproved places and approves a subscription of lots lots.
func subscribeApproved(cur realm, w address, lots int64) int64 {
	testing.SetRealm(testing.NewUserRealm(w))
	id := Subscribe(cross(cur), lots*Lot)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	DecideSubscription(cross(cur), id, true, commit)
	return id
}

// marks prices NOTE-X and BILL-Y.
func marks(noteX, billY int64) string {
	return ufmt.Sprintf("NOTE-X=%d;BILL-Y=%d", noteX, billY)
}

// runPeriod cuts off, proposes the NAV with these marks, approves it
// (acknowledging any move) and settles to the end. Period n+1 opens.
func runPeriod(cur realm, t *testing.T, mk string) {
	t.Helper()
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	skip(1)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	no := ProposeNAV(cross(cur), mk, commit)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveNAV(cross(cur), no, true)
	settleAll(cur, t)
}

func settleAll(cur realm, t *testing.T) {
	t.Helper()
	for i := 0; i < 1000; i++ {
		testing.SetRealm(testing.NewUserRealm(tAdmin))
		if Settle(cross(cur), 100) == "period settled" {
			return
		}
	}
	t.Fatalf("settlement did not finish")
}

// --- assertions ---

// panicValue runs f and returns what it panicked with (nil if it did not).
// A panic inside a crossing call aborts the realm call; revive catches it.
func panicValue(f func()) (r any) {
	defer func() {
		if p := recover(); p != nil {
			r = p
		}
	}()
	return revive(f)
}

func mustPanic(t *testing.T, name string, f func()) {
	t.Helper()
	if panicValue(f) == nil {
		t.Errorf("%s: expected a panic", name)
	}
}

// mustPanicWith checks the panic message contains want.
func mustPanicWith(t *testing.T, want string, f func()) {
	t.Helper()
	r := panicValue(f)
	if r == nil {
		t.Errorf("expected a panic containing %q", want)
		return
	}
	msg := ufmt.Sprintf("%v", r)
	if !strings.Contains(msg, want) {
		t.Errorf("panic %q does not contain %q", msg, want)
	}
}

func eq(t *testing.T, name string, got, want int64) {
	t.Helper()
	if got != want {
		t.Errorf("%s: got %d, want %d", name, got, want)
	}
}

func isTrue(t *testing.T, name string, b bool) {
	t.Helper()
	if !b {
		t.Errorf("%s: want true", name)
	}
}

// plain removes Markdown escapes, so tests can match the wording as written.
func plain(s string) string { return strings.ReplaceAll(s, "\\", "") }

func contains(t *testing.T, name, s, want string) {
	t.Helper()
	if !strings.Contains(plain(s), want) {
		t.Errorf("%s: %q not found", name, want)
	}
}

func notContains(t *testing.T, name, s, bad string) {
	t.Helper()
	if strings.Contains(plain(s), bad) {
		t.Errorf("%s: %q should not appear", name, bad)
	}
}

func shares(w address) int64 {
	s, _ := Holding(w)
	return s
}

func tusdBalance(a address) int64 { return tusd.BalanceOf(a) }
