package fund

import (
	"testing"

	"gno.land/p/nt/testutils/v0"
)

func TestSetupDeployerOnly(cur realm, t *testing.T) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "deployer only", func() {
		Configure(cross(cur), tManager, tAdmin, tReviewer, tOfficer, tAuditor)
	})
	mustPanicWith(t, "deployer only", func() { AddInstrument(cross(cur), "NOTE-X", "Note", tNoteX) })
	mustPanicWith(t, "deployer only", func() { Launch(cross(cur)) })
}

func TestConfigureRejectsBadRoles(cur realm, t *testing.T) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "each role needs its own address", func() {
		Configure(cross(cur), tManager, tManager, tReviewer, tOfficer, tAuditor)
	})
	mustPanicWith(t, "cannot be the deployer", func() {
		Configure(cross(cur), tDeployer, tAdmin, tReviewer, tOfficer, tAuditor)
	})
	mustPanicWith(t, "fund's own accounts", func() {
		Configure(cross(cur), tManager, tAdmin, cashAddr(), tOfficer, tAuditor)
	})
	mustPanicWith(t, "invalid address", func() {
		Configure(cross(cur), tManager, tAdmin, tReviewer, address("bad"), tAuditor)
	})
}

func TestInstrumentRules(cur realm, t *testing.T) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "OTHER is reserved", func() { AddInstrument(cross(cur), "OTHER", "x", tNoteX) })
	mustPanicWith(t, "A-Z, 0-9 and - only", func() { AddInstrument(cross(cur), "note", "x", tNoteX) })
	mustPanicWith(t, "one line", func() { AddInstrument(cross(cur), "N1", "a|b", tNoteX) })
	mustPanicWith(t, "1-16", func() { AddInstrument(cross(cur), "", "x", tNoteX) })
	AddInstrument(cross(cur), "N1", "Note one", tNoteX)
	mustPanicWith(t, "already listed", func() { AddInstrument(cross(cur), "N1", "again", tNoteX) })
	for i := 2; i <= MaxInstruments; i++ {
		AddInstrument(cross(cur), "N"+string(rune('0'+i%10))+string(rune('A'+i)), "x", tNoteX)
	}
	mustPanicWith(t, "at most 10 instruments", func() { AddInstrument(cross(cur), "LAST", "x", tNoteX) })
}

func TestProviderRules(cur realm, t *testing.T) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "A-Z, 0-9 and - only", func() { AddProvider(cross(cur), "admin", tAdminPay) })
	AddProvider(cross(cur), "ADMIN", tAdminPay)
	mustPanicWith(t, "already listed", func() { AddProvider(cross(cur), "ADMIN", tBankPay) })
}

func TestLaunchChecks(cur realm, t *testing.T) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "roles not configured", func() { Launch(cross(cur)) })
	Configure(cross(cur), tManager, tAdmin, tReviewer, tOfficer, tAuditor)
	mustPanicWith(t, "no instruments", func() { Launch(cross(cur)) })
	AddInstrument(cross(cur), "NOTE-X", "Note X", tNoteX)
	mustPanicWith(t, "ADMIN and BANK must be listed", func() { Launch(cross(cur)) })
	AddProvider(cross(cur), "ADMIN", tAdminPay)
	AddProvider(cross(cur), "BANK", tAdminPay)
	mustPanicWith(t, "different addresses", func() { Launch(cross(cur)) })
}

func TestLaunchRefusesRolePaidAsProvider(cur realm, t *testing.T) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	Configure(cross(cur), tManager, tAdmin, tReviewer, tOfficer, tAuditor)
	AddInstrument(cross(cur), "NOTE-X", "Note X", tNoteX)
	AddProvider(cross(cur), "ADMIN", tAdminPay)
	AddProvider(cross(cur), "BANK", tManager)
	mustPanicWith(t, "cannot be a fund account, the manager", func() { Launch(cross(cur)) })
}

func TestLaunchRefusesOfficerPaid(cur realm, t *testing.T) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	Configure(cross(cur), tManager, tAdmin, tReviewer, tOfficer, tAuditor)
	AddInstrument(cross(cur), "NOTE-X", "Note X", tNoteX)
	AddProvider(cross(cur), "ADMIN", tAdminPay)
	AddProvider(cross(cur), "BANK", tBankPay)
	AddProvider(cross(cur), "LEGAL", tOfficer)
	mustPanicWith(t, "only its own fee", func() { Launch(cross(cur)) })
}

func TestLaunchRefusesInstrumentPaidToRole(cur realm, t *testing.T) {
	resetFund()
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	Configure(cross(cur), tManager, tAdmin, tReviewer, tOfficer, tAuditor)
	AddInstrument(cross(cur), "NOTE-X", "Note X", tManager)
	AddProvider(cross(cur), "ADMIN", tAdminPay)
	AddProvider(cross(cur), "BANK", tBankPay)
	mustPanicWith(t, "cannot be a fund account or a role holder", func() { Launch(cross(cur)) })
}

func TestLaunchOpensPeriodOneAndLocksSetup(cur realm, t *testing.T) {
	freshFund(cur)
	isTrue(t, "launched", Launched())
	n, open := CurrentPeriod()
	eq(t, "period", n, 1)
	isTrue(t, "open", open)
	mgr, admin, rev, off := Roles()
	isTrue(t, "roles", mgr == tManager && admin == tAdmin && rev == tReviewer && off == tOfficer)
	isTrue(t, "auditor", Auditor() == tAuditor)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "not allowed in state Open", func() { AddInstrument(cross(cur), "LATE", "x", tNoteX) })
	mustPanicWith(t, "not allowed in state Open", func() { Launch(cross(cur)) })
	contains(t, "trail", Render("trail"), "Fund launched")
}

func TestCrystalliseMinDaysRange(cur realm, t *testing.T) {
	configureFund(cur)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "0 to 366", func() { SetCrystalliseMinDays(cross(cur), 367) })
	mustPanicWith(t, "0 to 366", func() { SetCrystalliseMinDays(cross(cur), -1) })
	SetCrystalliseMinDays(cross(cur), 30)
	eq(t, "set", crystalliseMinDays, 30)
}

func TestNomineeMustBeSubRealm(cur realm, t *testing.T) {
	configureFund(cur)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "sub-realm of this fund", func() { RegisterNominee(cross(cur), "gno.land/r/elsewhere/nominee") })
	RegisterNominee(cross(cur), selfPath+"/nominee")
	mustPanicWith(t, "has not confirmed itself", func() { Launch(cross(cur)) })
}

func TestConfirmNomineeOnlyFromItsRealm(cur realm, t *testing.T) {
	configureFund(cur)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	RegisterNominee(cross(cur), selfPath+"/nominee")
	stranger := testutils.TestAddress("cb-stranger")
	testing.SetRealm(testing.NewUserRealm(stranger))
	mustPanicWith(t, "registered nominee realm only", func() { ConfirmNominee(cross(cur)) })
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/other/realm"))
	mustPanicWith(t, "registered nominee realm only", func() { ConfirmNominee(cross(cur)) })
}

func TestRegisterAgentSessionRules(cur realm, t *testing.T) {
	freshFund(cur)
	session := testutils.TestAddress("cb-agent-session")
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "compliance officer only", func() { RegisterAgentSession(cross(cur), session, now()+86400) })
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "within 60 days", func() { RegisterAgentSession(cross(cur), session, now()) })
	mustPanicWith(t, "within 60 days", func() { RegisterAgentSession(cross(cur), session, now()+61*86400) })
	RegisterAgentSession(cross(cur), session, now()+30*86400)
	isTrue(t, "registered", agentSession == session)
	contains(t, "trail", Render("trail"), "Screening agent session key registered")
}

func TestIsRoleOrFundAccount(cur realm, t *testing.T) {
	freshFund(cur)
	for _, a := range []address{tManager, tAdmin, tReviewer, tOfficer, tAuditor, tDeployer, fundAddr(), cashAddr(), escrowAddr()} {
		isTrue(t, "role or fund account "+a.String(), IsRoleOrFundAccount(a))
	}
	if IsRoleOrFundAccount(testutils.TestAddress("cb-outsider")) {
		t.Errorf("an outsider is not a role")
	}
}
