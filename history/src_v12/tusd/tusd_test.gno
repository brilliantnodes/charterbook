package tusd

import (
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
)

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

func TestTokenIdentity(t *testing.T) {
	if token.GetName() != "Test Dollar" || token.GetSymbol() != "tUSD" || token.GetDecimals() != 6 {
		t.Errorf("token: %s %s %d", token.GetName(), token.GetSymbol(), token.GetDecimals())
	}
	if TokenKey() == "" {
		t.Errorf("registered in grc20reg")
	}
}

func TestFaucetGivesTenLotsWithCooldown(cur realm, t *testing.T) {
	a := testutils.TestAddress("tusd-faucet-a")
	testing.SetRealm(testing.NewUserRealm(a))
	supply := TotalSupply()
	Faucet(cross(cur))
	if BalanceOf(a) != FaucetAmount || FaucetAmount != 100_000*1_000_000 {
		t.Errorf("faucet balance %d", BalanceOf(a))
	}
	if TotalSupply() != supply+FaucetAmount {
		t.Errorf("supply")
	}
	wantAbort(t, "faucet: next claim at block", func() { Faucet(cross(cur)) })
	testing.SkipHeights(FaucetCooldown)
	testing.SetRealm(testing.NewUserRealm(a))
	Faucet(cross(cur))
	if BalanceOf(a) != 2*FaucetAmount {
		t.Errorf("second claim after the cooldown")
	}
}

func TestApproveAndTransfer(cur realm, t *testing.T) {
	a := testutils.TestAddress("tusd-xfer-a")
	b := testutils.TestAddress("tusd-xfer-b")
	testing.SetRealm(testing.NewUserRealm(a))
	Faucet(cross(cur))
	Transfer(cross(cur), b, 1_500_000)
	if BalanceOf(b) != 1_500_000 || BalanceOf(a) != FaucetAmount-1_500_000 {
		t.Errorf("transfer")
	}
	Approve(cross(cur), b, 42)
	if Allowance(a, b) != 42 {
		t.Errorf("allowance")
	}
	wantAbort(t, "insufficient", func() { Transfer(cross(cur), b, FaucetAmount) })
}

func TestIssuerDesk(cur realm, t *testing.T) {
	stranger := testutils.TestAddress("tusd-stranger")
	desk := testutils.TestAddress("tusd-desk")
	to := testutils.TestAddress("tusd-client")
	// In tests the realm's owner is the empty address; hand the desk over.
	issuer = desk
	testing.SetRealm(testing.NewUserRealm(stranger))
	wantAbort(t, "issuer only", func() { IssuerMint(cross(cur), to, 5, "dep-1") })
	testing.SetRealm(testing.NewUserRealm(desk))
	wantAbort(t, "ref must be 1 to 64", func() { IssuerMint(cross(cur), to, 5, "") })
	wantAbort(t, "ref must be 1 to 64", func() { IssuerMint(cross(cur), to, 5, strings.Repeat("x", 65)) })
	wantAbort(t, "amount must be positive", func() { IssuerMint(cross(cur), to, 0, "dep-1") })
	IssuerMint(cross(cur), to, 7_000_000, "dep-1")
	if BalanceOf(to) != 7_000_000 {
		t.Errorf("minted")
	}
}

func TestRedeemBurns(cur realm, t *testing.T) {
	a := testutils.TestAddress("tusd-redeem-a")
	testing.SetRealm(testing.NewUserRealm(a))
	Faucet(cross(cur))
	supply := TotalSupply()
	wantAbort(t, "ref must be 1 to 64", func() { Redeem(cross(cur), 1, "") })
	wantAbort(t, "amount must be positive", func() { Redeem(cross(cur), -1, "w-1") })
	Redeem(cross(cur), 2_000_000, "w-1")
	if BalanceOf(a) != FaucetAmount-2_000_000 || TotalSupply() != supply-2_000_000 {
		t.Errorf("burn")
	}
}

func TestSetIssuerOwnerOnly(cur realm, t *testing.T) {
	stranger := testutils.TestAddress("tusd-stranger-2")
	testing.SetRealm(testing.NewUserRealm(stranger))
	wantAbort(t, "owner only", func() { SetIssuer(cross(cur), stranger) })
	owner = testutils.TestAddress("tusd-owner")
	testing.SetRealm(testing.NewUserRealm(owner))
	wantAbort(t, "invalid address", func() { SetIssuer(cross(cur), address("bad")) })
	SetIssuer(cross(cur), stranger)
	if Issuer() != stranger {
		t.Errorf("issuer handed over")
	}
}

func TestRenderPages(t *testing.T) {
	home := Render("")
	for _, want := range []string{"Test Dollar (tUSD)", "No value. Not a stablecoin.", "100000.000000 tUSD per claim", "Claim from the faucet"} {
		if !strings.Contains(home, want) {
			t.Errorf("home page lacks %q", want)
		}
	}
	a := testutils.TestAddress("tusd-faucet-a")
	if !strings.HasSuffix(Render("balance/"+a.String()), " tUSD") {
		t.Errorf("balance page")
	}
	if Render("balance/nope") != "invalid address" || Render("x") != "404" {
		t.Errorf("bad paths")
	}
}

func TestFmtAmount(t *testing.T) {
	cases := map[int64]string{0: "0.000000", 1: "0.000001", 1_000_000: "1.000000", 123_456_789: "123.456789"}
	for v, want := range cases {
		if got := fmtAmount(v); got != want {
			t.Errorf("fmtAmount(%d) = %s, want %s", v, got, want)
		}
	}
}
