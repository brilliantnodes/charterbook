package nominee

// The nominee's own checks. Its orders and the fund's side of the route are
// tested in the fund package (nominee_route_test.gno), acting as this realm;
// the whole route also ran on the Onyx testnet (the live demo, 29 Nov 2026).

import (
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"

	"gno.land/r/cbtest/charterbook/tusd"
)

const sub = "d992940011883f7cfa9415c314b581a8db05c34849056c4c9f09b69734de464c"

func abortMsg(f func()) (msg string) {
	defer func() {
		if r := recover(); r != nil {
			msg = r.(string)
		}
	}()
	if r := revive(f); r != nil {
		return r.(string)
	}
	return ""
}

func wantAbort(t *testing.T, want string, f func()) {
	t.Helper()
	got := abortMsg(f)
	if got == "" {
		t.Errorf("expected a panic containing %q", want)
	} else if !strings.Contains(got, want) {
		t.Errorf("panic %q does not contain %q", got, want)
	}
}

func TestDeployerOnlySetUp(cur realm, t *testing.T) {
	stranger := testutils.TestAddress("nom-stranger")
	testing.SetRealm(testing.NewUserRealm(stranger))
	wantAbort(t, "deployer only", func() { ConfirmWithFund(cross(cur)) })
	wantAbort(t, "deployer only", func() { SetOperator(cross(cur), stranger) })
}

func TestOperatorOnlyAfterLaunch(cur realm, t *testing.T) {
	d := testutils.TestAddress("nom-deployer")
	deployer = d
	testing.SetRealm(testing.NewUserRealm(d))
	wantAbort(t, "after the fund has launched", func() { SetOperator(cross(cur), testutils.TestAddress("nom-op")) })
}

func TestOperatorActionsRefusedWithoutOperator(cur realm, t *testing.T) {
	operator = ""
	w := testutils.TestAddress("nom-w")
	testing.SetRealm(testing.NewUserRealm(w))
	wantAbort(t, "nominee operator only", func() { PlaceSubscription(cross(cur), sub, lot) })
	wantAbort(t, "nominee operator only", func() { PlaceRedemption(cross(cur), sub, 1) })
	wantAbort(t, "nominee operator only", func() { RegisterSubAccount(cross(cur), sub) })
	wantAbort(t, "nominee operator only", func() { ProposePayment(cross(cur), w, 1) })
	wantAbort(t, "nominee operator only", func() { AskToWithdraw(cross(cur), sub) })
	wantAbort(t, "nominee operator only", func() { CancelOrder(cross(cur), sub) })
}

func TestOnlyTheOfficerAttests(cur realm, t *testing.T) {
	w := testutils.TestAddress("nom-w2")
	testing.SetRealm(testing.NewUserRealm(w))
	wantAbort(t, "compliance officer only", func() { AttestBatch(cross(cur), 1, sub) })
}

func TestAgentBatchNeedsASessionKey(cur realm, t *testing.T) {
	w := testutils.TestAddress("nom-w3")
	testing.SetRealm(testing.NewUserRealm(w))
	wantAbort(t, "session key required", func() { RecommendBatch(cross(cur), 1, sub) })
}

func TestOrdersNeedTheOfficersAttestation(cur realm, t *testing.T) {
	op := testutils.TestAddress("nom-op2")
	operator = op
	testing.SetRealm(testing.NewUserRealm(op))
	wantAbort(t, "no compliance attestation", func() { PlaceSubscription(cross(cur), sub, lot) })
	wantAbort(t, "no compliance attestation", func() { PlaceRedemption(cross(cur), sub, 0) })
	operator = ""
}

func TestDepositWholeLotsIntoThePool(cur realm, t *testing.T) {
	w := testutils.TestAddress("nom-depositor")
	testing.SetRealm(testing.NewUserRealm(w))
	tusd.Faucet(cross(cur))
	tusd.Approve(cross(cur), Address(), tusd.FaucetAmount)
	wantAbort(t, "lots must be 1 to 1,000", func() { Deposit(cross(cur), 0) })
	wantAbort(t, "lots must be 1 to 1,000", func() { Deposit(cross(cur), 1_001) })
	pool := Balance()
	Deposit(cross(cur), 2)
	if Balance() != pool+2*lot {
		t.Errorf("pool %d, want %d", Balance(), pool+2*lot)
	}
	if deposits != 1 || depositLots != 2 {
		t.Errorf("deposit counters %d / %d", deposits, depositLots)
	}
}

func TestPaymentProposalRules(cur realm, t *testing.T) {
	op := testutils.TestAddress("nom-op3")
	operator = op
	to := testutils.TestAddress("nom-payee")
	testing.SetRealm(testing.NewUserRealm(op))
	wantAbort(t, "invalid recipient", func() { ProposePayment(cross(cur), Address(), 1) })
	wantAbort(t, "amount must be positive", func() { ProposePayment(cross(cur), to, 0) })
	id := ProposePayment(cross(cur), to, 5*unit)
	// The operator cannot pay alone: only the fund's reviewer countersigns.
	wantAbort(t, "valuation reviewer only", func() { ApprovePayment(cross(cur), id) })
	CancelPayment(cross(cur), id)
	wantAbort(t, "payment is closed", func() { CancelPayment(cross(cur), id) })
	stranger := testutils.TestAddress("nom-stranger-2")
	testing.SetRealm(testing.NewUserRealm(stranger))
	wantAbort(t, "operator or valuation reviewer only", func() { CancelPayment(cross(cur), id) })
	operator = ""
}

func TestPageShowsTotalsOnly(cur realm, t *testing.T) {
	out := Render("")
	for _, want := range []string{"Charterbook nominee", "Test deployment on the Onyx testnet", "No investor wallet appears", "Pool:", "Compliance attestations"} {
		if !strings.Contains(out, want) {
			t.Errorf("page lacks %q", want)
		}
	}
	if strings.Contains(out, testutils.TestAddress("nom-depositor").String()) {
		t.Errorf("a depositor's wallet must not appear")
	}
	if Render("trail/0") != "invalid page" || Render("nowhere") != "404" {
		t.Errorf("bad paths")
	}
	if !strings.Contains(Render("trail"), "Deposit received") {
		t.Errorf("trail lists the deposit")
	}
}

func TestHelpers(t *testing.T) {
	if pad(42) != "000000000042" {
		t.Errorf("pad")
	}
	if fmtAmt(1_234_567) != "1.234567" {
		t.Errorf("fmtAmt %s", fmtAmt(1_234_567))
	}
	if abortMsg(func() { checkHex(sub) }) != "" {
		t.Errorf("valid id refused")
	}
	if abortMsg(func() { checkHex(strings.ToUpper(sub)) }) == "" || abortMsg(func() { checkHex("ab") }) == "" {
		t.Errorf("bad ids accepted")
	}
}
